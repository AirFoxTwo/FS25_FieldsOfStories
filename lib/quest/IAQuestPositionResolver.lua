--
-- FS25 - InteractiveNeighbours - Quest Position Resolver
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 02.10.2026
-- @Version: 1.0.0.0
-- Resolve a quest position selector to a concrete world pose.
-- Phase 2 only: no runtime lifecycle / step execution logic, only pose resolution.

IAQuestPositionResolver = {}
IAQuestPositionResolver._mt = Class(IAQuestPositionResolver)

local function normalizeYaw(yaw)
	local y = tonumber(yaw) or 0
	while y > math.pi do
		y = y - 2 * math.pi
	end
	while y < -math.pi do
		y = y + 2 * math.pi
	end
	return y
end

local function arrayContainsIgnoreCase(value, list)
	if value == nil or list == nil then
		return false
	end
	local needle = string.lower(tostring(value))
	for _, candidate in ipairs(list) do
		if candidate ~= nil and string.lower(tostring(candidate)) == needle then
			return true
		end
	end
	return false
end

--- True when both size lists hold the same entries (case- and order-insensitive).
local function sameSizeSet(first, second)
	if first == nil or second == nil or #first ~= #second then
		return false
	end
	for _, value in ipairs(first) do
		if not arrayContainsIgnoreCase(value, second) then
			return false
		end
	end
	return true
end

local function getContextPlaces(context)
	if context ~= nil and context.places ~= nil then
		return context.places
	end
	if IANeighbours ~= nil and IANeighbours.places ~= nil then
		return IANeighbours.places
	end
	return {}
end

local function getContextFarmlands(context)
	if context ~= nil and context.farmlands ~= nil then
		return context.farmlands
	end
	if g_farmlandManager ~= nil and type(g_farmlandManager.getFarmlands) == "function" then
		return g_farmlandManager:getFarmlands() or {}
	end
	return {}
end

local function getContextStepPositions(context)
	local positions = {}
	local contextPositions = context ~= nil and (context.stepPositions or context.positions) or nil
	if type(contextPositions) == "table" then
		for key, pose in pairs(contextPositions) do
			positions[key] = pose
		end
	end
	local runtime = context ~= nil and context.questRuntime or nil
	if runtime ~= nil and runtime.questStepPositions ~= nil then
		for key, pose in pairs(runtime.questStepPositions) do
			if positions[key] == nil then
				positions[key] = pose
			end
		end
	end
	return positions
end

local function asArray(value)
	return IAHelper_toArray(value)
end

local function getPlaceTypeMatches(place, placetypes)
	if place == nil or placetypes == nil or #placetypes == 0 then
		return false
	end
	for _, pt in ipairs(placetypes) do
		local wanted = string.lower(tostring(pt))
		local pType = place.type ~= nil and string.lower(tostring(place.type)) or ""
		if pType == wanted then
			return true
		end
		if type(place.getSemanticType) == "function" then
			local sem = place:getSemanticType()
			if sem ~= nil and string.lower(tostring(sem)) == wanted then
				return true
			end
		end
	end
	return false
end

local function placeMatchesPlacetypes(place, placetypes)
	if place == nil or placetypes == nil or #placetypes == 0 then
		return false
	end
	for _, wanted in ipairs(placetypes) do
		local needle = string.lower(tostring(wanted))
		if place ~= nil then
			if place.type ~= nil and string.lower(tostring(place.type)) == needle then
				return true
			end
			if type(place.getSemanticType) == "function" then
				local sem = place:getSemanticType()
				if sem ~= nil and string.lower(tostring(sem)) == needle then
					return true
				end
			end
		end
	end
	return false
end

local function placeMatchesRequestedSize(place, requestedSizes)
	if place == nil then
		return false
	end
	if requestedSizes == nil or #requestedSizes == 0 then
		return true
	end
	local st = place.sizeType ~= nil and string.lower(tostring(place.sizeType)) or ""
	for _, item in ipairs(requestedSizes) do
		if string.lower(tostring(item)) == st then
			return true
		end
	end
	return false
end

-- Ordered place sizes (see IAMapPlace); a "minPlaceSize" keeps character-sized slots
-- (e.g. a workshop defined for on-foot use) out of vehicle target selection. "silo" and
-- "large_area" are intentional opt-ins — they are not part of the ladder, use <placeSizes>.
local PLACE_SIZE_RANK = {
	character = 0,
	vehicle = 1,
	vehicle_attachment = 2,
	oversize_vehicle = 3,
}

-- Pose resolution runs every frame (map marker / world marker / provisioning), so a diagnostic
-- about a fixed configuration must be printed once per distinct key, not once per frame.
local warnedOnce = {}
local function warnOnce(source, key, message)
	if key == nil or warnedOnce[key] == true then
		return
	end
	warnedOnce[key] = true
	IAprintDebug(source, message, nil, nil, nil)
end

-- Spawn targets that resolve to nil keep a quest's items out of the world and no other log line
-- explains why (run #200). Those reasons must stay visible in release builds, but resolution runs
-- every frame — so print each distinct reason once instead of once per frame.
local consoleWarnedOnce = {}
local function consoleOnce(source, key, message)
	if key == nil or consoleWarnedOnce[key] == true then
		return
	end
	consoleWarnedOnce[key] = true
	IAprintConsole(source, message)
end

local function getContextQuestStep(context)
	local runtime = context ~= nil and context.questRuntime or nil
	local steps = runtime ~= nil and runtime.definition ~= nil and runtime.definition.steps or nil
	if type(steps) ~= "table" then
		return nil
	end
	local stepId = context.questStepId or context.currentStepId
	if stepId ~= nil then
		for _, step in ipairs(steps) do
			if step ~= nil and tostring(step.id) == tostring(stepId) then
				return step
			end
		end
	end
	local currentIndex = tonumber(runtime.currentStepIndex)
	return currentIndex ~= nil and steps[currentIndex] or nil
end

local function isSpawnPositionContext(context)
	local step = getContextQuestStep(context)
	if step == nil then
		return false
	end
	if step.type == "spawn_item" or step.type == "spawn_placeable" then
		return true
	end
	local runtime = context ~= nil and context.questRuntime or nil
	local steps = runtime ~= nil and runtime.definition ~= nil and runtime.definition.steps or nil
	-- A goto used as a relative spawn's base must apply the spawn's strict place-size filters too.
	for _, candidate in ipairs(type(steps) == "table" and steps or {}) do
		local position = candidate ~= nil and candidate.position or nil
		local selector = position ~= nil and string.lower(tostring(position.selector or "")) or ""
		local stepRef = position ~= nil and (position.stepRef or position.relativeTo) or nil
		if candidate ~= nil and (candidate.type == "spawn_item" or candidate.type == "spawn_placeable")
			and selector == "relative" and tostring(stepRef or "") == tostring(step.id) then
			return true
		end
	end
	return false
end

--- True when the place's size is at least `minSize`. Unknown size types never satisfy a minimum.
local function placeMeetsMinSize(place, minSize)
	if place == nil or minSize == nil or minSize == "" then
		return true
	end
	local want = PLACE_SIZE_RANK[string.lower(tostring(minSize))]
	if want == nil then
		warnOnce("IAQuestPositionResolver:placeMeetsMinSize()", "minSize:" .. tostring(minSize),
			"unknown minPlaceSize '" .. tostring(minSize) .. "'; ignoring it (rankable: character,"
			.. " vehicle, vehicle_attachment, oversize_vehicle — use <placeSizes> for silo/large_area)")
		return true
	end
	local have = PLACE_SIZE_RANK[string.lower(tostring(place.sizeType or ""))]
	return have ~= nil and have >= want
end

--- Neighbour instance for a neighbour id (nil when unknown / not loaded yet).
--- @param number|string character neighbour id
--- @return IANeighbour|nil
local function findNeighbourById(character)
	if character == nil or character == "" or IANeighbours == nil or IANeighbours.neighbours == nil then
		return nil
	end
	local targetId = tonumber(character)
	if targetId == nil then
		return nil
	end
	for _, candidate in pairs(IANeighbours.neighbours) do
		if candidate ~= nil and tonumber(candidate.id) == targetId then
			return candidate
		end
	end
	return nil
end

--- Neighbour instance whose `job` matches one of the given (case-insensitive) labels. Used to map
--- the author-facing silo roles to a concrete owner: `grainDealer` -> the grain trader (Susan),
--- `contractor` -> the agricultural contractor (Paul). Returns the first match in iteration order.
--- @param string[]|string jobs job label(s)
--- @return IANeighbour|nil
local function findNeighbourByJob(jobs)
	if IANeighbours == nil or IANeighbours.neighbours == nil then
		return nil
	end
	local list = type(jobs) == "table" and jobs or { jobs }
	local wanted = {}
	for _, job in ipairs(list) do
		if job ~= nil then
			wanted[string.lower(tostring(job))] = true
		end
	end
	if next(wanted) == nil then
		return nil
	end
	for _, candidate in pairs(IANeighbours.neighbours) do
		if candidate ~= nil and not candidate.isDeleted then
			local job = candidate.job ~= nil and string.lower(tostring(candidate.job)) or ""
			if job ~= "" and wanted[job] == true then
				return candidate
			end
		end
	end
	return nil
end

--- Resolve a silo owner scope to a concrete neighbour id.
--- Accepts a numeric character id ("15"), the special roles `grainDealer` and `contractor`, or a
--- job label for future reuse. Returns nil when the scope cannot be resolved (not loaded yet).
--- @param string|number scope position.siloOwner / position.character
--- @return number|nil character id
local function resolveSiloScopeCharacter(scope)
	if scope == nil or scope == "" then
		return nil
	end
	local numeric = tonumber(scope)
	if numeric ~= nil then
		return numeric
	end
	local key = string.lower(tostring(scope))
	if key == "graindealer" or key == "grain_dealer" then
		local neighbour = findNeighbourByJob({ "Grain Trader", "Grain Dealer", "Grain dealer" })
		return neighbour ~= nil and tonumber(neighbour.id) or nil
	elseif key == "contractor" then
		local neighbour = findNeighbourByJob({ "Agricultural Contractor", "Contractor" })
		return neighbour ~= nil and tonumber(neighbour.id) or nil
	else
		local neighbour = findNeighbourByJob(scope)
		return neighbour ~= nil and tonumber(neighbour.id) or nil
	end
end

--- Localized display name of a silo owned by `ownerCharacterId` (e.g. "Pauls Silo" / "Paul's silo").
--- Falls back to a deterministic English form when the neighbour is unknown.
--- @param number|string|nil ownerCharacterId
--- @return string displayName
local function buildSiloDisplayName(ownerCharacterId)
	local neighbour = findNeighbourById(ownerCharacterId)
	local name = neighbour ~= nil and neighbour.name or ("Character " .. tostring(ownerCharacterId))
	local german = false
	if getDisplayLanguageCode ~= nil then
		german = (getDisplayLanguageCode() == "de")
	elseif g_i18n ~= nil and type(g_i18n.getText) == "function" then
		german = false
	end
	if german then
		return tostring(name) .. "s Silo"
	end
	return tostring(name) .. "'s silo"
end

--- Farm id of the neighbour with the given id (nil when unknown). Declared before the silo-owner
--- helpers because they call it (local functions are lexically scoped in Lua 5.1).
local function getCharacterFarmId(character)
	if character == nil or IANeighbours == nil or IANeighbours.neighbours == nil then
		return nil
	end
	local targetId = tonumber(character)
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and (targetId == nil or tonumber(neighbour.id) == targetId) then
			local farmId = tonumber(neighbour.farmId)
			-- Farm 0 is the engine's unowned/NPC bucket, not a giver-owned farm.
			return farmId ~= nil and farmId > 0 and farmId or nil
		end
	end
	return nil
end

--- True when the given placeable belongs to the silo owner scope (neighbour id). The neighbour's
--- placeable registry (auto-spawned farm silos) is authoritative; the owner-farm fallback only
--- matches when BOTH the character's farm and the placeable's owner farm are known and equal.
--- Unknown owner on either side never matches — an owner scope is strict and must not silently
--- accept every silo on the map (the contractor fallback would otherwise grab a random farmer's
--- silo).
--- @param table placeable spec_silo placeable
--- @param number|nil ownerCharacterId
--- @return boolean
local function siloPlaceableBelongsToCharacter(placeable, ownerCharacterId)
	if ownerCharacterId == nil or placeable == nil then
		return true
	end
	local uid = tostring(placeable.uniqueId)
	if uid ~= nil and IANeighbours ~= nil and IANeighbours.neighbours ~= nil then
		for _, neighbour in pairs(IANeighbours.neighbours) do
			if neighbour ~= nil and not neighbour.isDeleted
				and tonumber(neighbour.id) == ownerCharacterId
				and neighbour.placeables ~= nil then
				for _, pl in pairs(neighbour.placeables) do
					if pl ~= nil and tostring(pl.uniqueId) == uid then
						return true
					end
				end
			end
		end
	end
	local targetFarmId = getCharacterFarmId(ownerCharacterId)
	local sentinel = IABorrowAccess ~= nil and tonumber(IABorrowAccess.NPC_FARM_ID) or 99
	if targetFarmId == nil or targetFarmId == sentinel then
		-- A non-farmer (e.g. the contractor, farm 99) has no meaningful owner-farm scope: its silo
		-- must be explicitly registered. The mod auto-spawns farm silos with the NPC sentinel farm,
		-- so a sentinel-farm match would otherwise accept EVERY farmer silo for a contractor scope.
		return false
	end
	local owner = tonumber(placeable.ownerFarmId)
	if owner == nil and type(placeable.getOwnerFarmId) == "function" then
		local ok, value = IAsafeCall("IAQuestPositionResolver.getPlaceableOwnerFarmId",
			placeable.getOwnerFarmId, placeable)
		if ok then
			owner = tonumber(value)
		end
	end
	if owner == nil then
		return false
	end
	return owner == targetFarmId
end

--- Place ids owned by a neighbour (keyed by tostring(place.id)): its assigned homebase/shed
--- slots plus the parking slots its own fleet vehicles currently reserve. The fleet slots matter
--- for return/park steps when the map config has no explicit assignment yet — the borrowed car
--- still knows where it was parked, and that slot belongs to its owner, never to another neighbour.
--- @param number|string character neighbour id
--- @return table|nil set of place ids
local function getNeighbourHomebasePlaceIdSet(character)
	local neighbour = findNeighbourById(character)
	if neighbour == nil then
		return nil
	end
	local set = {}
	for _, placeId in ipairs(neighbour.assignedHomebasePlaceIds or {}) do
		if placeId ~= nil then
			set[tostring(placeId)] = true
		end
	end
	for _, ia in pairs(neighbour.vehicles or {}) do
		if ia ~= nil then
			if ia.parkingPlaceId ~= nil then
				set[tostring(ia.parkingPlaceId)] = true
			end
			if ia.borrowReturnParkingPlaceId ~= nil then
				set[tostring(ia.borrowReturnParkingPlaceId)] = true
			end
		end
	end
	if next(set) == nil then
		return nil
	end
	return set
end

--- The quest giver's neighbour id: a homebase selector without an explicit <character> must be
--- scoped to the quest's owning character so a return/park step can never resolve to another
--- neighbour's yard.
--- @param table|nil context quest resolve context (expects context.questRuntime)
--- @return number|string|nil
local function getQuestOwningCharacter(context)
	local runtime = context ~= nil and context.questRuntime or nil
	local definition = runtime ~= nil and runtime.definition or nil
	if definition ~= nil and definition.character ~= nil and definition.character ~= "" then
		return definition.character
	end
	return runtime ~= nil and runtime.characterId or nil
end

--- True when the place belongs to the given neighbour assignment set (its homebase places).
local function placeIsAssignedToNeighbour(assignedIds, place)
	return assignedIds ~= nil and place ~= nil and place.id ~= nil and assignedIds[tostring(place.id)] == true
end

--- True when a place is already held by a character situation, a parked fleet vehicle, or a reservation.
-- The quest's own target hold is ignored (options.excludeQuestId); hidden-vehicle holds are not.
-- @param IAMapPlace place
-- @param IAQuestRuntime|nil runtime
-- @return boolean
local function isPlaceOccupiedForQuest(place, runtime)
	if place == nil then
		return false
	end
	if IANeighbours == nil or type(IANeighbours.isPlaceBlockedByOccupancy) ~= "function" then
		return false
	end
	local excludeQuestId = runtime ~= nil and runtime.id or nil
	local ok, blocked = IAsafeCall("IAQuestPositionResolver.isPlaceBlockedByOccupancy",
		IANeighbours.isPlaceBlockedByOccupancy, IANeighbours, place, {
		excludeQuestId = excludeQuestId,
	})
	return ok and blocked == true
end

local function isPlaceBlockedForQuestSpawn(place)
	if place == nil or IANeighbours == nil
		or type(IANeighbours.isPlaceBlockedByCollision) ~= "function" then
		return false
	end
	local ok, blocked = IAsafeCall("IAQuestPositionResolver.isPlaceBlockedByCollision",
		IANeighbours.isPlaceBlockedByCollision, IANeighbours, place)
	return ok and blocked == true
end

--- True when the quest has a spawn step whose own <position> selects one of these place types (for
--- the same neighbour, if one is scoped): that step will put its items at such a place, so a marker
--- step of the same quest must point at a place the spawns can actually use.
-- @param IAQuestRuntime|nil runtime
-- @param table placetypes lower/upper case place type strings
-- @param number|string|nil character neighbour scope of the resolving step
-- @return boolean
local function questHasSpawnAtPlaceType(runtime, placetypes, character)
	local steps = runtime ~= nil and runtime.definition ~= nil and runtime.definition.steps or nil
	if type(steps) ~= "table" or placetypes == nil then
		return false
	end
	for _, step in ipairs(steps) do
		local position = step ~= nil and step.position or nil
		local selector = position ~= nil and string.lower(tostring(position.selector or "")) or ""
		if position ~= nil and selector == "placetype"
			and (step.type == "spawn_item" or step.type == "spawn_placeable") then
			local spawnCharacter = position.character or position.characterNumber or position.neighbourId
			local sameCharacter = true
			if character ~= nil and character ~= "" and spawnCharacter ~= nil and spawnCharacter ~= "" then
				sameCharacter = tostring(spawnCharacter) == tostring(character)
			end
			if sameCharacter then
				local wanted = asArray(position.placeType or position.type or position.targetType or position.value)
				for _, spawnType in ipairs(wanted) do
					for _, wantedType in ipairs(placetypes) do
						if string.lower(tostring(spawnType)) == string.lower(tostring(wantedType)) then
							return true
						end
					end
				end
			end
		end
	end
	return false
end

--- Hold a quest's chosen place: remember it on the runtime and mark it occupied for others.
-- @param IAQuestRuntime runtime
-- @param string placeTypeKey
-- @param IAMapPlace place
function IAQuestPositionResolver.reserveQuestPlace(runtime, placeTypeKey, place)
	if runtime == nil or place == nil then
		return
	end
	if runtime.questReservedPlaces == nil then
		runtime.questReservedPlaces = {}
	end
	local previous = runtime.questReservedPlaces[placeTypeKey]
	if previous ~= nil and previous ~= place then
		IAQuestPositionResolver.releaseQuestPlace(runtime, previous)
	end
	runtime.questReservedPlaces[placeTypeKey] = place
	if IANeighbours ~= nil and type(IANeighbours.reservePlaceForQuest) == "function" then
		IANeighbours:reservePlaceForQuest(place, runtime.id)
	end
end

--- Release a single quest-held place (keeps other reservations of the same runtime).
-- @param IAQuestRuntime runtime
-- @param IAMapPlace place
function IAQuestPositionResolver.releaseQuestPlace(runtime, place)
	if runtime == nil or place == nil then
		return
	end
	if IANeighbours ~= nil and type(IANeighbours.releasePlaceForQuest) == "function" then
		IANeighbours:releasePlaceForQuest(place, runtime.id)
	end
	if runtime.questReservedPlaces ~= nil then
		for key, held in pairs(runtime.questReservedPlaces) do
			if held == place then
				runtime.questReservedPlaces[key] = nil
			end
		end
	end
end

--- Release every place this quest held (called on completion/failure/reset).
-- @param IAQuestRuntime runtime
function IAQuestPositionResolver.releaseQuestPlaces(runtime)
	if runtime == nil then
		return
	end
	runtime.questPrimaryPlaces = nil
	if runtime.questReservedPlaces == nil then
		return
	end
	for _, place in pairs(runtime.questReservedPlaces) do
		if place ~= nil and IANeighbours ~= nil and type(IANeighbours.releasePlaceForQuest) == "function" then
			IANeighbours:releasePlaceForQuest(place, runtime.id)
		end
	end
	runtime.questReservedPlaces = nil
end

--- Parse the place-cache key produced by resolvePlaceType() back into its selector filters.
-- Format: <placeType>[#strict:1][#char:<id>][#sizes:<a,b>][#min:<size>][#free]. Returns nil-safe defaults.
local function parsePlaceCacheKey(key)
	local raw = tostring(key or "")
	local placeType = raw
	local character = nil
	local sizes = nil
	local minSize = nil
	local strictStart = string.find(raw, "#strict:", 1, true)
	local charStart = string.find(raw, "#char:", 1, true)
	local sizesStart = string.find(raw, "#sizes:", 1, true)
	local minStart = string.find(raw, "#min:", 1, true)
	local freeStart = string.find(raw, "#free", 1, true)
	local first = #raw + 1
	if strictStart ~= nil then first = math.min(first, strictStart) end
	if charStart ~= nil then first = math.min(first, charStart) end
	if sizesStart ~= nil then first = math.min(first, sizesStart) end
	if minStart ~= nil then first = math.min(first, minStart) end
	if freeStart ~= nil then first = math.min(first, freeStart) end
	placeType = string.sub(raw, 1, first - 1)
	if charStart ~= nil then
		local charEnd = #raw + 1
		if strictStart ~= nil and strictStart > charStart then charEnd = math.min(charEnd, strictStart) end
		if sizesStart ~= nil and sizesStart > charStart then charEnd = math.min(charEnd, sizesStart) end
		if minStart ~= nil and minStart > charStart then charEnd = math.min(charEnd, minStart) end
		if freeStart ~= nil and freeStart > charStart then charEnd = math.min(charEnd, freeStart) end
		character = string.sub(raw, charStart + 6, charEnd - 1)
	end
	if sizesStart ~= nil then
		local sizesEnd = #raw + 1
		if strictStart ~= nil and strictStart > sizesStart then sizesEnd = math.min(sizesEnd, strictStart) end
		if minStart ~= nil and minStart > sizesStart then sizesEnd = math.min(sizesEnd, minStart) end
		if freeStart ~= nil and freeStart > sizesStart then sizesEnd = math.min(sizesEnd, freeStart) end
		local joined = string.sub(raw, sizesStart + 7, sizesEnd - 1)
		sizes = {}
		if joined ~= "" then
			for part in string.gmatch(joined, "[^,]+") do
				table.insert(sizes, part)
			end
		end
	end
	if minStart ~= nil then
		local minEnd = strictStart ~= nil and strictStart > minStart and strictStart or (#raw + 1)
		if freeStart ~= nil and freeStart > minStart then minEnd = math.min(minEnd, freeStart) end
		minSize = string.sub(raw, minStart + 5, minEnd - 1)
	end
	local strictPlaceSize = strictStart ~= nil and string.sub(raw, strictStart + 8, strictStart + 8) == "1"
	return placeType, character, sizes, minSize, strictPlaceSize
end

--- True when the live place still satisfies the selector encoded in the cache key (type, exact
-- sizes, minimum size, and the owner scope of a homebase selector). A homebase selector keeps its
-- owner scope even when the neighbour's assignment set is not loaded yet (the "never relax a
-- homebase selector to another neighbour's yard" rule lives in resolvePlaceType and stays there).
local function placeMatchesSavedCacheKey(place, key)
	if place == nil then
		return false, "place is nil"
	end
	local placeType, character, sizes, minSize = parsePlaceCacheKey(key)
	if placeType ~= nil and placeType ~= "" and string.sub(placeType, 1, 6) ~= "table:" then
		if not placeMatchesPlacetypes(place, { placeType }) then
			return false, "place no longer matches type '" .. placeType .. "'"
		end
	end
	if sizes ~= nil and #sizes > 0 then
		if not placeMatchesRequestedSize(place, sizes) then
			return false, "place no longer matches sizes [" .. table.concat(sizes, ",") .. "]"
		end
	end
	if minSize ~= nil and minSize ~= "" then
		if not placeMeetsMinSize(place, minSize) then
			return false, "place no longer meets minPlaceSize '" .. minSize .. "'"
		end
	end
	if character ~= nil and character ~= "" then
		local assignedIds = getNeighbourHomebasePlaceIdSet(character)
		if assignedIds ~= nil and not placeIsAssignedToNeighbour(assignedIds, place) then
			return false, "place no longer belongs to character " .. tostring(character)
		end
	end
	return true, nil
end

local function isReservationOwnedByRuntime(owner, runtimeId)
	if owner == nil or runtimeId == nil then
		return false
	end
	local ownerId = tostring(owner)
	if ownerId:sub(1, #"hiddenVehicle:") == "hiddenVehicle:" then
		return false
	end
	return ownerId == tostring(runtimeId)
end

--- True when the place is held by another quest or by any hidden vehicle.
-- The runtime's own target hold is exempt, but its hidden-vehicle holds are independent blockers.
local function isPlaceHeldByOtherQuest(place, runtimeId)
	if place == nil then
		return false
	end
	local owners = place.iaQuestReservationOwners
	if owners ~= nil then
		for owner, isReserved in pairs(owners) do
			if isReserved == true
				and not isReservationOwnedByRuntime(owner, runtimeId) then
				return true
			end
		end
		return false
	end
	if place.iaQuestReservedBy == nil then
		return false
	end
	return not isReservationOwnedByRuntime(place.iaQuestReservedBy, runtimeId)
end

--- The neighbour (or nil) whose active situation currently occupies `place`. `ownCharacterId`
--- is excluded so the quest giver's own situation on its own yard does not count as a foreign
--- owner. Any other character's situation is a foreign owner.
local function findForeignSituationBlockingPlace(place, ownCharacterId)
	if place == nil or IANeighbours == nil or IANeighbours.neighbours == nil then
		return nil
	end
	if type(placesMatchForSituationBlocking) ~= "function" then
		return nil
	end
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and neighbour.activeSituation ~= nil then
			local situation = neighbour.activeSituation
			if situation.place ~= nil and placesMatchForSituationBlocking(place, situation.place) then
				if ownCharacterId ~= nil and neighbour.id ~= nil and tostring(neighbour.id) == tostring(ownCharacterId) then
					-- same character's own situation: not a foreign owner
				else
					return neighbour
				end
			end
		end
	end
	return nil
end

--- Re-apply a quest's saved place holds after loading a savegame (called from IAQuestManager:syncFromSavegame).
-- `runtime.questSavedPlaceIds` is `{ { key = placeTypeKey, id = placeId }, ... }` filled by IAQuestSavegame:load.
-- Looks each id up in the live place list, rebuilds the runtime caches and reserves the place again, so the
-- quest keeps the same target and the slot is occupied from the first frame after loading.
--
-- A saved place is KEPT whenever it still exists, still matches its selector (scope/type/size) and
-- is not held by another quest, any hidden vehicle (including this runtime's), or a different
-- character's situation. A homebase place that is merely blocked by the giver's own parked fleet
-- vehicle or own situation is kept: dropping it here made the goto target re-roll onto another
-- (possibly occupied) hotspot after a reload.
function IAQuestPositionResolver.restoreQuestPlaces(runtime)
	if runtime == nil then
		return
	end
	local saved = runtime.questSavedPlaceIds
	runtime.questSavedPlaceIds = nil
	if saved == nil or #saved == 0 then
		return
	end

	local byId = {}
	for _, place in ipairs((IANeighbours ~= nil and IANeighbours.places) or {}) do
		if place ~= nil and place.id ~= nil then
			byId[tostring(place.id)] = place
		end
	end

	if runtime.questPlaceCache == nil then
		runtime.questPlaceCache = {}
	end
	if runtime.questReservedPlaces == nil then
		runtime.questReservedPlaces = {}
	end
	for _, entry in ipairs(saved) do
		local place = byId[tostring(entry.id)]
		local key = tostring(entry.key)
		if place == nil then
			IAprintDebug("IAQuestPositionResolver.restoreQuestPlaces", "quest " .. tostring(runtime.id)
				.. " dropped saved place (gone): key=" .. key .. " id=" .. tostring(entry.id))
		else
			local selectorOk, selectorReason = placeMatchesSavedCacheKey(place, key)
			if not selectorOk then
				IAprintDebug("IAQuestPositionResolver.restoreQuestPlaces", "quest " .. tostring(runtime.id)
					.. " dropped saved place (" .. tostring(selectorReason) .. "): key=" .. key
					.. " id=" .. tostring(place.id))
			elseif isPlaceHeldByOtherQuest(place, runtime.id) then
				IAprintDebug("IAQuestPositionResolver.restoreQuestPlaces", "quest " .. tostring(runtime.id)
					.. " dropped saved place (held by quest " .. tostring(place.iaQuestReservedBy)
					.. "): key=" .. key .. " id=" .. tostring(place.id))
			else
				local _, character = parsePlaceCacheKey(key)
				local foreign = findForeignSituationBlockingPlace(place, character)
				if foreign ~= nil then
					IAprintDebug("IAQuestPositionResolver.restoreQuestPlaces", "quest " .. tostring(runtime.id)
						.. " dropped saved place (occupied by another character's situation: "
						.. tostring(foreign.name or foreign.id or "?") .. "): key=" .. key
						.. " id=" .. tostring(place.id))
				else
					runtime.questPlaceCache[key] = place
					runtime.questReservedPlaces[key] = place
					if IANeighbours ~= nil and type(IANeighbours.reservePlaceForQuest) == "function" then
						IANeighbours:reservePlaceForQuest(place, runtime.id)
					end
					IAprintDebug("IAQuestPositionResolver.restoreQuestPlaces", "quest " .. tostring(runtime.id)
						.. " kept saved place: key=" .. key .. " id=" .. tostring(place.id))
				end
			end
		end
	end
end

function IAQuestPositionResolver.new()
	local self = setmetatable({}, IAQuestPositionResolver._mt)
	return self
end

--- True when a fleet vehicle is not borrowed by the player, not assigned to an active
--- situation, and not currently attached to another vehicle (i.e. free for a quest).
function IAQuestPositionResolver.isVehicleFreeForQuest(ia)
	if ia == nil then
		return false
	end
	if ia.isBorrowedByPlayer == true then
		return false
	end
	if ia.activeSituationId ~= nil then
		return false
	end
	local gv = ia.vehicle
	if gv ~= nil and type(gv.getAttacherVehicle) == "function" then
		local ok, att = IAsafeCall("IAQuestPositionResolver.getAttacherVehicle", gv.getAttacherVehicle, gv)
		if ok and att ~= nil then
			return false
		end
	end
	return true
end

--- True when the wrapper is actually usable for a quest hand-over: its engine vehicle exists and
--- it is free. A fleet wrapper whose engine vehicle is missing (deleted after a savegame reload,
--- failed async spawn, wrapper restored before the vehicle) must never satisfy an availability
--- gate or a provisioning lookup — otherwise a quest is offered for a machine nobody can hand over
--- and the spawn_vehicle step retries forever (R16: marcus_repair_marathon timed out on
--- `prepare_tractor`). Such a wrapper is re-materialized by IANeighbourVehicle:ensureSpawned().
function IAQuestPositionResolver.isVehicleUsableForQuest(ia)
	if ia == nil or ia.vehicle == nil then
		return false
	end
	return IAQuestPositionResolver.isVehicleFreeForQuest(ia)
end

--- Fleet type match. The scenario fleet uses both the family name ("tractor") and the size class
--- ("tractor large", "tractor medium"). A quest that asks for a "tractor" must be allowed to use the
--- giver's big tractor: exact equality made `prepare_tractor` skip Marcus's CHALLENGER MT600
--- ("tractor large") and stall on his only other tractor, which the player had borrowed
--- (marcus_repair_marathon, R16). Matching is whole-word: "tractor" matches "tractor large", but
--- "car" does not match "carrier".
--- @param string|nil actual fleet type
--- @param string|nil wanted quest type (nil = any)
--- @return boolean
local function vehicleTypeMatches(actual, wanted)
	if wanted == nil or wanted == "" then
		return true
	end
	local a = IAHelper_lowerString(actual or "")
	local w = IAHelper_lowerString(wanted)
	if a == w then
		return true
	end
	if #a > #w and string.sub(a, 1, #w + 1) == w .. " " then
		return true
	end
	if #w > #a and string.sub(w, 1, #a + 1) == a .. " " then
		return true
	end
	return false
end

--- Every fleet wrapper of the character matching the requested type/category, free or in use.
--- Stable order (neighbour id, fleet key) so the release attempts are deterministic across frames.
--- @return table list of { neighbour = IANeighbour, ia = IANeighbourVehicle }
function IAQuestPositionResolver.findNeighbourVehicleCandidates(character, vehicleType, attachmentCategory)
	local result = {}
	if IANeighbours == nil or IANeighbours.neighbours == nil then
		return result
	end
	local targetId = tonumber(character)
	local wantType = (vehicleType ~= nil and vehicleType ~= "") and IAHelper_lowerString(vehicleType) or nil
	local wantCategory = (attachmentCategory ~= nil and attachmentCategory ~= "") and IAHelper_lowerString(attachmentCategory) or nil
	if wantType == nil and wantCategory == nil then
		return result
	end
	local neighbourKeys = {}
	for key, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and (targetId == nil or tonumber(neighbour.id) == targetId) then
			table.insert(neighbourKeys, key)
		end
	end
	table.sort(neighbourKeys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	local seenUnits = {}
	for _, key in ipairs(neighbourKeys) do
		local neighbour = IANeighbours.neighbours[key]
		local unitKeys = {}
		for unitKey, ia in pairs(neighbour.vehicles or {}) do
			if ia ~= nil then
				table.insert(unitKeys, unitKey)
			end
		end
		table.sort(unitKeys, function(a, b)
			return tostring(a) < tostring(b)
		end)
		for _, unitKey in ipairs(unitKeys) do
			local ia = neighbour.vehicles[unitKey]
			-- A re-spawned unit can be reachable under its old and new fleet key; report it once.
			if ia ~= nil and not seenUnits[ia] then
				local vType = ia.type ~= nil and IAHelper_lowerString(ia.type) or ""
				local vCat = ia.category ~= nil and IAHelper_lowerString(ia.category) or ""
				local typeOk = vehicleTypeMatches(vType, wantType)
				local catOk = wantCategory == nil or vCat == wantCategory
				if typeOk and catOk then
					seenUnits[ia] = true
					table.insert(result, { neighbour = neighbour, ia = ia })
				end
			end
		end
	end
	return result
end

--- Release a fleet unit from whatever keeps it busy so a quest can hand it over:
---   * ends the situation that owns it (the NPC is released back to the situation system),
---   * stops a running engine AI job,
---   * detaches it from a parent vehicle and from implements it carries.
--- Idempotent and nil-safe. Returns true when the unit is free after the attempt.
--- @param ia IANeighbourVehicle
--- @param stopAiJobOnly boolean|nil when true, do not touch situations/attachments (used by diagnostics)
--- @return boolean free, boolean changed
function IAQuestPositionResolver.releaseNeighbourVehicleForQuest(ia, stopAiJobOnly)
	if ia == nil then
		return false, false
	end
	local changed = false
	if stopAiJobOnly ~= true then
		local sit = ia.situation
		if sit == nil then
			local neighbour = ia.neighbour
			sit = neighbour ~= nil and neighbour.activeSituation or nil
			if sit ~= nil and ia.activeSituationId ~= nil and tostring(sit.id) ~= tostring(ia.activeSituationId) then
				sit = nil
			end
		end
		if sit ~= nil and type(sit.forceExpireAndDelete) == "function" then
			IAsafeCall("IAQuestPositionResolver.deleteSituation", sit.forceExpireAndDelete, sit)
			ia.activeSituationId = nil
			ia.situation = nil
			changed = true
		elseif ia.activeSituationId ~= nil then
			-- No live situation object (e.g. after a reload): clear the stale attribute so the unit
			-- counts as free for the quest.
			ia.activeSituationId = nil
			ia.situation = nil
			changed = true
		end
	end

	local gv = ia.vehicle
	if gv ~= nil then
		local aiActive = type(gv.getIsAIActive) == "function" and gv:getIsAIActive()
		if aiActive then
			if type(ia.stopAIJob) == "function" then
				IAsafeCall("IAQuestPositionResolver.stopAIJob", ia.stopAIJob, ia)
				changed = true
			end
			aiActive = type(gv.getIsAIActive) == "function" and gv:getIsAIActive()
		end
		if not aiActive and stopAiJobOnly ~= true then
			if type(gv.getAttacherVehicle) == "function" then
				local okAtt, att = IAsafeCall("IAQuestPositionResolver.getAttacherVehicle",
					gv.getAttacherVehicle, gv)
				if okAtt and att ~= nil and type(ia.mech_detachFromAttacher) == "function" then
					IAsafeCall("IAQuestPositionResolver.detachFromAttacher",
						ia.mech_detachFromAttacher, ia)
					changed = true
				end
			end
			if type(gv.getAttachedImplements) == "function" and type(ia.mech_detachAllImplements) == "function" then
				local okImpl, implements = IAsafeCall("IAQuestPositionResolver.getAttachedImplements",
					gv.getAttachedImplements, gv)
				if okImpl and implements ~= nil and next(implements) ~= nil then
					IAsafeCall("IAQuestPositionResolver.detachAllImplements",
						ia.mech_detachAllImplements, ia)
					changed = true
				end
			end
		end
	end
	return IAQuestPositionResolver.isVehicleFreeForQuest(ia), changed
end

--- First fleet unit of the character that matches the request but is only blocked by something the
--- quest layer can release (situation ownership, an attachment/AI job, or a not-yet-linked engine
--- vehicle). Units borrowed by the player or reserved by another quest are not releasable.
--- Used by the availability gate so a giver's machine in an active situation does not suppress the
--- quest (the situation is ended at provisioning instead).
--- @return IANeighbour|nil neighbour, IANeighbourVehicle|nil ia
function IAQuestPositionResolver.findReleasableNeighbourVehicle(character, vehicleType, attachmentCategory)
	local candidates = IAQuestPositionResolver.findNeighbourVehicleCandidates(character, vehicleType, attachmentCategory)
	for _, candidate in ipairs(candidates) do
		local ia = candidate.ia
		if ia ~= nil and ia.isBorrowedByPlayer ~= true and ia.iaQuestReserved ~= true then
			if ia.vehicle == nil then
				return candidate.neighbour, ia
			end
			if not IAQuestPositionResolver.isVehicleFreeForQuest(ia) then
				return candidate.neighbour, ia
			end
		end
	end
	return nil, nil
end

--- Find a neighbour's fleet vehicle by character id and optional type/category match.
--- R18: the scan runs over the SORTED candidate list (findNeighbourVehicleCandidates) instead of
--- `pairs(neighbour.vehicles)`. `pairs` order is unspecified, so provisioning, the collect marker,
--- the attach/detach handler and the availability gate could each pick a DIFFERENT unit of the same
--- giver/type (Marcus has a "tractor" and a "tractor large"; Brian has two "tractor" entries). One
--- deterministic order makes "the marker points at the machine that is really handed over" true by
--- construction instead of by luck.
--- @param character number|string neighbour id
--- @param vehicleType string|nil vehicle type name (case-insensitive)
--- @param attachmentCategory string|nil attachment category name (case-insensitive)
--- @param mustBeFree boolean|nil only return vehicles not in use (default false)
--- @return neighbour, iaVehicle | nil, nil
function IAQuestPositionResolver.findNeighbourVehicle(character, vehicleType, attachmentCategory, mustBeFree)
	if IANeighbours == nil or IANeighbours.neighbours == nil then
		return nil, nil
	end
	local targetId = tonumber(character)
	local wantType = (vehicleType ~= nil and vehicleType ~= "") and IAHelper_lowerString(vehicleType) or nil
	local wantCategory = (attachmentCategory ~= nil and attachmentCategory ~= "") and IAHelper_lowerString(attachmentCategory) or nil
	if wantType == nil and wantCategory == nil then
		return nil, nil
	end
	if type(IAQuestPositionResolver.findNeighbourVehicleCandidates) ~= "function" then
		-- Load-order safety net: the candidate scan is defined in this file, but a partially loaded
		-- module must still resolve something. Deterministic fallback over the neighbour list.
		local keys = {}
		for key, neighbour in pairs(IANeighbours.neighbours) do
			if neighbour ~= nil and (targetId == nil or tonumber(neighbour.id) == targetId) then
				table.insert(keys, key)
			end
		end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		for _, key in ipairs(keys) do
			local neighbour = IANeighbours.neighbours[key]
			for _, ia in pairs(neighbour.vehicles or {}) do
				if ia ~= nil then
					local vType = ia.type ~= nil and IAHelper_lowerString(ia.type) or ""
					local vCat = ia.category ~= nil and IAHelper_lowerString(ia.category) or ""
					if vehicleTypeMatches(vType, wantType) and (wantCategory == nil or vCat == wantCategory)
						and (mustBeFree ~= true or IAQuestPositionResolver.isVehicleUsableForQuest(ia)) then
						return neighbour, ia
					end
				end
			end
		end
		return nil, nil
	end
	for _, candidate in ipairs(IAQuestPositionResolver.findNeighbourVehicleCandidates(character, vehicleType, attachmentCategory)) do
		local ia = candidate.ia
		-- `mustBeFree` means "usable for a quest hand-over": a wrapper without an engine vehicle is
		-- not free, it is broken (see isVehicleUsableForQuest).
		if ia ~= nil and (mustBeFree ~= true or IAQuestPositionResolver.isVehicleUsableForQuest(ia)) then
			return candidate.neighbour, ia
		end
	end
	return nil, nil
end

function IAQuestPositionResolver:resolvePosition(position, context)
	if position == nil then
		return nil, "position is nil"
	end
	return self:resolve(position, context)
end

function IAQuestPositionResolver:resolve(position, context)
	if position == nil then
		return nil, "position is nil"
	end
	local selector = position.selector or position.type
	if selector == "placeType" then
		return self:resolvePlaceType(position, context)
	elseif selector == "field" then
		return self:resolveField(position, context)
	elseif selector == "fieldSamplePoint" or selector == "fieldSurveyPoint" then
		return self:resolveFieldSamplePoint(position, context)
	elseif selector == "shopSpawn" then
		return self:resolveShopSpawn(position, context)
	elseif selector == "relative" then
		return self:resolveRelative(position, context)
	elseif selector == "neighbourVehicle" then
		return self:resolveNeighbourVehicle(position, context)
	elseif selector == "workshopTrigger" then
		return self:resolveWorkshopTrigger(position, context)
	elseif selector == "workshopIcon" then
		return self:resolveWorkshopTrigger(position, context)
	elseif selector == "vehicleDealer" then
		return self:resolveVehicleDealer(position, context)
	elseif selector == "manureBuyingStation" then
		return self:resolveManureBuyingStation(position, context)
	elseif selector == "characterFrontDoor" then
		return self:resolveCharacterFrontDoor(position, context)
	elseif selector == "officialUnloading" then
		return self:resolveOfficialUnloading(position, context)
	elseif selector == "siloSource" then
		return self:resolveSilo(position, context, true)
	elseif selector == "siloTarget" then
		return self:resolveSilo(position, context, false)
	elseif selector == "forest" then
		-- R24 M7: a real forest = a 50 m x 50 m cell with at least IAForestPlaces.MIN_TREES (30)
		-- trees, >= 150 m from the map border and not too steep (see IAForestPlaces, which owns the
		-- scan); F2: when no cell reaches that, the densest cells are used instead of failing.
		return self:resolveForest(position, context)
	end
	return nil, "unsupported selector: " .. tostring(selector)
end

function IAQuestPositionResolver:resolveFieldSamplePoint(position, context)
	local runtime = context ~= nil and context.questRuntime or nil
	local stepRef = position ~= nil and position.stepRef or nil
	local surveyStep = nil
	for _, step in ipairs(runtime ~= nil and runtime.definition ~= nil and runtime.definition.steps or {}) do
		if step ~= nil and tostring(step.id) == tostring(stepRef) then
			surveyStep = step
		end
	end
	if runtime == nil or surveyStep == nil or IAQuestFieldSurvey == nil then
		return nil, "field survey step or runtime unavailable"
	end
	local plan, reason = IAQuestFieldSurvey.ensurePlan(runtime, surveyStep, context)
	if plan == nil then
		return nil, reason or "field survey plan unavailable"
	end
	local field, point = IAQuestFieldSurvey.getCurrentPoint(plan)
	if field == nil or point == nil then
		return nil, "field survey has no pending sample point"
	end
	return {
		x = point.x,
		y = 0,
		z = point.z,
		rotationX = 0,
		rotationY = 0,
		rotationZ = 0,
		fieldId = field.farmlandId,
		sampleIndex = IAQuestFieldSurvey.getCompletedCount(plan) + 1,
	}, nil
end

IAQuestPositionResolver.resolveFieldSurveyPoint = IAQuestPositionResolver.resolveFieldSamplePoint

function IAQuestPositionResolver:resolvePlaceType(position, context)
	local placeType = position.placeType or position.type or position.targetType or position.value
	local placeSizes = position.placeSizes or position.sizeTypes or {}
	-- The authored filter, kept for diagnostics (a spawn target replaces placeSizes with its safety set).
	local authoredPlaceSizes = placeSizes
	local minPlaceSize = position.minPlaceSize or position.minSizeType
	local isSpawnPosition = isSpawnPositionContext(context)
	if placeType == nil or placeType == "" then
		return nil, "placeType selector missing placeType"
	end
	local function resolveFallback(reason)
		local fallbackPlaceType = position.fallbackPlaceType
		if fallbackPlaceType == nil or fallbackPlaceType == "" or tostring(fallbackPlaceType) == tostring(placeType) then
			return nil, reason
		end
		local fallbackPose, fallbackReason = self:resolvePlaceType({
			selector = "placeType",
			placeType = fallbackPlaceType,
			placeSizes = { "large_area", "oversize_vehicle", "vehicle_attachment", "vehicle" },
			minPlaceSize = "vehicle",
			excludeOccupied = true,
		}, context)
		if fallbackPose ~= nil then
			fallbackPose.primaryPlaceType = placeType
			fallbackPose.fallbackPlaceType = fallbackPlaceType
			return fallbackPose
		end
		return nil, fallbackReason or reason
	end
	-- Place sizes an item may be spawned on. Never "character": an item dropped on an on-foot slot
	-- cannot be picked up properly and blocks the slot.
	local safeSpawnSizes = {
		"large_area",
		"oversize_vehicle",
		"vehicle_attachment",
		"vehicle",
	}
	if isSpawnPosition then
		local safeSizes = safeSpawnSizes
		if #placeSizes == 0 then
			placeSizes = safeSizes
		else
			local safeSet = {}
			for _, size in ipairs(safeSizes) do
				safeSet[string.lower(tostring(size))] = true
			end
			local filteredSizes = {}
			for _, size in ipairs(placeSizes) do
				if safeSet[string.lower(tostring(size))] then
					table.insert(filteredSizes, size)
				end
			end
			placeSizes = filteredSizes
		end
		if #placeSizes == 0 then
			warnOnce("IAQuestPositionResolver:resolvePlaceType()",
				"unsafeSpawnSize:" .. tostring(placeType),
				"spawn step refuses a character-sized or unsupported place for placeType '" .. tostring(placeType) .. "'")
			return nil, "spawn step requires a non-character place"
		end
	end
	local placetypes = asArray(placeType)
	local places = getContextPlaces(context)
	-- A homebase selector is always owner-scoped: a return/park step must resolve to the quest
	-- giver's own yard. Without an explicit <character> the owner is the quest's character.
	local scopedToHomebase = false
	for _, pt in ipairs(placetypes) do
		if string.lower(tostring(pt)) == "character_homebase" then
			scopedToHomebase = true
			break
		end
	end
	-- Optional neighbour scope: only places assigned to that character (its homebase slots). Lets a
	-- step happen at a specific neighbour's farm instead of at any place of the type.
	local character = position.character or position.characterNumber or position.neighbourId
	if (character == nil or character == "") and scopedToHomebase then
		character = getQuestOwningCharacter(context)
	end
	local assignedIds = nil
	if character ~= nil and character ~= "" then
		assignedIds = getNeighbourHomebasePlaceIdSet(character)
		if assignedIds == nil then
			warnOnce("IAQuestPositionResolver:resolvePlaceType()", "noHomebase:" .. tostring(character),
				"character " .. tostring(character) .. " has no homebase places for placeType '"
				.. tostring(placeType) .. "'")
			if scopedToHomebase then
				-- Never relax to another neighbour's homebase: no target beats the wrong yard.
				return resolveFallback("character " .. tostring(character) .. " has no homebase places")
			end
		end
	end
	local matches = {}
	local seen = {}
	local function addMatch(place)
		if place == nil or seen[place] then
			return
		end
		seen[place] = true
		table.insert(matches, place)
	end
	local function collectMatches(attempt)
		matches = {}
		seen = {}
		local function placeFitsSelector(place)
			return placeMatchesRequestedSize(place, attempt.sizes)
				and placeMeetsMinSize(place, attempt.minSize)
				and (attempt.assigned == nil or placeIsAssignedToNeighbour(attempt.assigned, place))
		end
		local gameLoopHelper = IANeighbours ~= nil and IANeighbours.gameLoopHelper or nil
		if gameLoopHelper ~= nil and type(gameLoopHelper.collectPlacesMatchingPlacetypes) == "function" then
			local collected = gameLoopHelper:collectPlacesMatchingPlacetypes(placetypes)
			if collected ~= nil then
				for _, place in ipairs(collected) do
					if placeFitsSelector(place) then
						addMatch(place)
					end
				end
			end
		end
		if #matches == 0 then
			for _, place in ipairs(places) do
				if placeMatchesPlacetypes(place, placetypes) and placeFitsSelector(place) then
					addMatch(place)
				end
			end
		end
	end

	-- Non-spawn targets may relax size filters instead of leaving a step without a target. Spawn
	-- targets only relax down to the spawn safety sizes: placing an item on an on-foot-sized or
	-- underspecified spot is unsafe. The neighbour scope of a homebase selector is never relaxed for
	-- either kind of target.
	local sizeFilterText = "<placeSizes>/<minPlaceSize>"
	-- Stable label for log keys (a placeType may also be a list of place types).
	local placeTypeLabel = ""
	for _, entry in ipairs(placetypes) do
		placeTypeLabel = placeTypeLabel .. (placeTypeLabel ~= "" and "|" or "") .. tostring(entry)
	end
	if placeTypeLabel == "" then
		placeTypeLabel = tostring(placeType)
	end
	local lockCharacterScope = scopedToHomebase and character ~= nil and character ~= "" and assignedIds ~= nil
	local attempts = { { sizes = placeSizes, minSize = minPlaceSize, assigned = assignedIds } }
	if not isSpawnPosition and position.strictPlaceSize ~= true
		and (#placeSizes > 0 or minPlaceSize ~= nil) then
		table.insert(attempts, { sizes = nil, minSize = nil, assigned = assignedIds, relaxed = sizeFilterText })
	end
	if not isSpawnPosition and assignedIds ~= nil and not lockCharacterScope then
		table.insert(attempts, { sizes = placeSizes, minSize = minPlaceSize, assigned = nil, relaxed = "<character>" })
		if #placeSizes > 0 or minPlaceSize ~= nil then
			table.insert(attempts, { sizes = nil, minSize = nil, assigned = nil, relaxed = sizeFilterText .. " and <character>" })
		end
	end
	-- A spawn target normally never relaxes its size filter, so a <character_homebase> spawn whose
	-- <placeSizes> the neighbour's yard simply does not offer (e.g. "large_area" at a farm that only
	-- has vehicle slots) resolved to nil and kept the quest's items out of the world (run #200: six
	-- quests). An ownerless spawn such as <placeType>public_place</placeType> + large_area fails the
	-- same way: no public place on the shipped maps is authored as a large_area slot (they are
	-- vehicle/vehicle_attachment), so spawn_trash_container never provisioned. The final attempt may
	-- therefore drop only the size filter — never the owner scope (assignedIds stays), and never onto
	-- a character-sized slot (safeSpawnSizes). It runs after the strict attempt, so every step that
	-- resolves today keeps the exact same place; <strictPlaceSize>true</strictPlaceSize> keeps a step
	-- strict.
	if isSpawnPosition and position.strictPlaceSize ~= true
		and (#placeSizes > 0 or minPlaceSize ~= nil)
		and not sameSizeSet(placeSizes, safeSpawnSizes) then
		table.insert(attempts, {
			sizes = safeSpawnSizes,
			minSize = nil,
			assigned = assignedIds,
			relaxed = sizeFilterText .. " (spawn safety sizes)",
		})
	end
	-- Diagnostics shared by the "no place" and "relaxed spawn" console lines: every ladder rung tried.
	local function describeAttempts()
		local attemptsText = {}
		for _, attempt in ipairs(attempts) do
			table.insert(attemptsText, string.format("[sizes=%s min=%s character=%s%s]",
				attempt.sizes ~= nil and #attempt.sizes > 0 and table.concat(attempt.sizes, "|") or "-",
				tostring(attempt.minSize or "-"),
				attempt.assigned ~= nil and tostring(character) or "any",
				attempt.relaxed ~= nil and (" relaxed=" .. tostring(attempt.relaxed)) or ""))
		end
		return table.concat(attemptsText, " ")
	end
	local accepted = nil
	for _, attempt in ipairs(attempts) do
		collectMatches(attempt)
		if #matches > 0 then
			accepted = attempt
			break
		end
	end
	if accepted == nil then
		-- A target that resolves to nil leaves a quest without a destination — for a spawn step its
		-- items never reach the world, and nothing else in the log explains why. Name the selector,
		-- its owner and every ladder attempt that was made.
		consoleOnce("IAQuestPositionResolver:resolvePlaceType()",
			"noPlace:" .. placeTypeLabel .. ":" .. tostring(character) .. ":" .. tostring(isSpawnPosition),
			string.format("placeType '%s' (character=%s placeSizes=%s minPlaceSize=%s spawn=%s) resolved to no "
				.. "place; attempts: %s; fallbackPlaceType=%s", placeTypeLabel,
				tostring(character or "-"),
				#authoredPlaceSizes > 0 and table.concat(authoredPlaceSizes, "|") or "-",
				tostring(minPlaceSize or "-"), tostring(isSpawnPosition),
				describeAttempts(), tostring(position.fallbackPlaceType or "-")))
	end
	if accepted ~= nil and accepted.relaxed ~= nil then
		warnOnce("IAQuestPositionResolver:resolvePlaceType()",
			"relaxed:" .. tostring(placeType) .. ":" .. tostring(character) .. ":" .. tostring(accepted.relaxed),
			"placeType '" .. tostring(placeType) .. "': no place matched its filters; ignoring " .. accepted.relaxed)
		if isSpawnPosition then
			-- Resolution runs every frame: name the authored sizes and the whole ladder, once per selector.
			consoleOnce("IAQuestPositionResolver:resolvePlaceType()",
				"relaxedSpawn:" .. placeTypeLabel .. ":" .. tostring(character) .. ":"
					.. (#authoredPlaceSizes > 0 and table.concat(authoredPlaceSizes, "|") or "-"),
				string.format("spawn step placeType '%s' (character=%s authored placeSizes=%s) found no place "
					.. "matching its filters; spawned items use the place type's safety sizes instead "
					.. "(ignored %s); attempts: %s", placeTypeLabel,
					tostring(character or "-"),
					#authoredPlaceSizes > 0 and table.concat(authoredPlaceSizes, "|") or "-",
					tostring(accepted.relaxed), describeAttempts()))
		end
	end

	local runtime = context ~= nil and context.questRuntime or nil
	-- B1: a marker step of a quest that spawns items at this placeType must point at a place the
	-- spawn can put them on, otherwise the player drives to one shop for the marker and to another
	-- one for the pallets. Applies to a marker without its own size filter and to one that could only
	-- resolve by relaxing it, and only narrows the candidates — a spawn-safe place always wins.
	if accepted ~= nil and not isSpawnPosition and #matches > 1
		and (accepted.relaxed ~= nil or (#placeSizes == 0 and minPlaceSize == nil))
		and questHasSpawnAtPlaceType(runtime, placetypes, character) then
		local spawnSafeMatches = {}
		for _, place in ipairs(matches) do
			if placeMatchesRequestedSize(place, safeSpawnSizes) then
				table.insert(spawnSafeMatches, place)
			end
		end
		if #spawnSafeMatches > 0 then
			matches = spawnSafeMatches
		end
	end
	-- The cache key carries the selector's filters, so two steps that ask for the same place type with
	-- different sizes (or for different neighbours) don't share one chosen place.
	local cacheKey = tostring(placeType)
	if position.strictPlaceSize == true then
		cacheKey = cacheKey .. "#strict:1"
	end
	if assignedIds ~= nil then
		cacheKey = cacheKey .. "#char:" .. tostring(character)
	end
	if #placeSizes > 0 then
		cacheKey = cacheKey .. "#sizes:" .. table.concat(placeSizes, ",")
	end
	if minPlaceSize ~= nil then
		cacheKey = cacheKey .. "#min:" .. tostring(minPlaceSize)
	end
	if position.excludeOccupied == true then
		cacheKey = cacheKey .. "#free"
	end

	-- B1: the first place chosen for a placeType/side is remembered on the runtime and reused by the
	-- quest's other steps selecting it, so marker and spawned items stay on ONE place. A step whose
	-- own size filter matches keeps its own place; a step that could only resolve by relaxing one
	-- (or a spawn whose authored sizes the yard does not offer) follows the remembered place instead.
	local primaryKey = #placetypes == 1
		and (string.lower(tostring(placetypes[1])) .. "|" .. tostring(character or "")) or nil
	local primary = primaryKey ~= nil and runtime ~= nil and runtime.questPrimaryPlaces ~= nil
		and runtime.questPrimaryPlaces[primaryKey] or nil
	-- A spawn whose safety filter rejects the remembered place must not silently move the items to a
	-- second spot: the rejected place is kept for the "all candidates blocked" fallback and the primary
	-- is re-pointed at the place the items really use, so the quest's goto/marker follows them.
	local primaryRejectedForSpawn = nil
	if primary ~= nil then
		local sizeFits = placeMatchesRequestedSize(primary, placeSizes)
			and placeMeetsMinSize(primary, minPlaceSize)
		-- One shop point: a spawn reuses the place the marker step already resolved even when its own
		-- <placeSizes> reject it, as long as that place is safe for items (spawn safety sizes, never a
		-- character-sized slot). A step that is not a spawn only follows a relaxed place when it could
		-- relax itself, and <strictPlaceSize> keeps its exact filter.
		local sizeAcceptable = sizeFits
			or (position.strictPlaceSize ~= true
				and ((isSpawnPosition and placeMatchesRequestedSize(primary, safeSpawnSizes))
					or (accepted ~= nil and accepted.relaxed ~= nil)))
		if not placeMatchesPlacetypes(primary, placetypes)
			or (assignedIds ~= nil and not placeIsAssignedToNeighbour(assignedIds, primary))
			or not sizeAcceptable then
			primary = nil
		elseif isSpawnPosition and (not placeMatchesRequestedSize(primary, safeSpawnSizes)
			or isPlaceBlockedForQuestSpawn(primary) or isPlaceOccupiedForQuest(primary, runtime)) then
			warnOnce("IAQuestPositionResolver:resolvePlaceType()",
				"spawnMoved:" .. placeTypeLabel .. ":" .. tostring(character) .. ":" .. tostring(primary.id),
				"spawn step placeType '" .. placeTypeLabel .. "' cannot use the shared place id="
					.. tostring(primary.id) .. " (blocked or occupied); the quest's marker follows the spawn")
			primaryRejectedForSpawn = primary
			primary = nil
		elseif not isSpawnPosition and position.excludeOccupied == true
			and isPlaceOccupiedForQuest(primary, runtime) then
			primary = nil
		end
	end
	if accepted == nil and primary == nil then
		return resolveFallback("no place matched placetype " .. tostring(placeType))
	end

	-- Fast path: a place was already chosen for this quest run. Reuse it without re-scanning
	-- occupancy every frame (the active quest target is resolved each frame). A place remembered for
	-- the whole placeType (primary) wins, so marker and spawn slots of a quest stay on one place.
	local selected = primary
		or (runtime ~= nil and runtime.questPlaceCache ~= nil and runtime.questPlaceCache[cacheKey] or nil)
	local checkPhysicalOccupancy = isSpawnPosition or (position.excludeOccupied == true and selected == nil)
	if selected ~= nil and selected ~= primary
		and (position.excludeOccupied == true or isSpawnPosition)
		and (isPlaceOccupiedForQuest(selected, runtime)
			or (isSpawnPosition and isPlaceBlockedForQuestSpawn(selected))) then
		IAQuestPositionResolver.releaseQuestPlace(runtime, selected)
		runtime.questPlaceCache[cacheKey] = nil
		selected = nil
	end

	if selected == nil then
		-- Quest place selection must not steal a slot that a character situation, a parked fleet
		-- vehicle, another quest, or any hidden vehicle holds; only its own target hold is ignored.
		if runtime ~= nil and #matches > 0 then
			local freeMatches = {}
			for _, place in ipairs(matches) do
				if not isPlaceOccupiedForQuest(place, runtime)
					and not (checkPhysicalOccupancy and isPlaceBlockedForQuestSpawn(place)) then
					table.insert(freeMatches, place)
				end
			end
			if #freeMatches > 0 then
				matches = freeMatches
			elseif isSpawnPosition then
				-- Every size-valid place is held or physically blocked. Items that never reach the world
				-- make the quest impossible (run #200/#R37: emma_vegetable_crates, emma_big_delivery and
				-- interval_market_crates spawns resolved to nil because the giver's single large_area yard
				-- slot was guarded), so the spawn keeps the place the quest already points at - still a
				-- non-character slot - and the abnormal condition is logged once per selector.
				local reused = primaryRejectedForSpawn or matches[1]
				consoleOnce("IAQuestPositionResolver:resolvePlaceType()",
					"blockedSpawn:" .. placeTypeLabel .. ":" .. tostring(character) .. ":"
						.. (#authoredPlaceSizes > 0 and table.concat(authoredPlaceSizes, "|") or "-"),
					string.format("spawn step placeType '%s' (character=%s authored placeSizes=%s): all %d "
						.. "candidate(s) are occupied or blocked; reusing place id=%s (sizeType %s) so the "
						.. "quest items still reach the world", placeTypeLabel, tostring(character or "-"),
						#authoredPlaceSizes > 0 and table.concat(authoredPlaceSizes, "|") or "-",
						#matches, tostring(reused ~= nil and reused.id or nil),
						tostring(reused ~= nil and reused.sizeType or "-")))
				matches = { reused }
			elseif checkPhysicalOccupancy then
				return resolveFallback("all safe places matched by placetype " .. tostring(placeType) .. " are occupied")
			elseif IANeighbours ~= nil and IANeighbours.debug then
				IAprintDebug("IAQuestPositionResolver:resolvePlaceType", "all " .. tostring(#matches) .. " candidates for '" .. tostring(placeType) .. "' are occupied; reusing one")
			end
		end

		if #matches > 0 then
			if isSpawnPosition and #matches > 1 then
				local priority = {
					large_area = 1,
					oversize_vehicle = 2,
					vehicle_attachment = 3,
					vehicle = 4,
				}
				local bestPriority = math.huge
				local preferred = {}
				for _, place in ipairs(matches) do
					local rank = priority[string.lower(tostring(place.sizeType or ""))] or math.huge
					if rank < bestPriority then
						bestPriority = rank
						preferred = { place }
					elseif rank == bestPriority then
						table.insert(preferred, place)
					end
				end
				matches = preferred
			end
			if runtime ~= nil then
				-- Random but stable per quest run: cache the chosen place per placeType on the runtime,
				-- so multiple steps referencing the same placeType (e.g. "workshop") agree on one place.
				local cache = runtime.questPlaceCache
				if cache == nil then
					cache = {}
					runtime.questPlaceCache = cache
				end
				selected = matches[math.random(1, #matches)]
				cache[cacheKey] = selected
			else
				selected = matches[1]
			end
		end
	end

	if selected == nil and not isSpawnPosition and context ~= nil and context.place ~= nil then
		selected = context.place
	end
	if selected == nil then
		return resolveFallback("no place matched placetype " .. tostring(placeType))
	end

	if runtime ~= nil then
		-- Hold the place for this quest so character situations and other quests skip it.
		IAQuestPositionResolver.reserveQuestPlace(runtime, cacheKey, selected)
		if primaryKey ~= nil then
			-- First place of this placeType wins and is reused by the quest's other steps (B1). Never
			-- overwritten, so two steps with incompatible filters cannot flip the target every frame —
			-- except for a spawn that could not use the remembered place: the items are already placed
			-- elsewhere, so the goto/marker must follow them instead of sending the player to a second
			-- shop/yard point.
			runtime.questPrimaryPlaces = runtime.questPrimaryPlaces or {}
			if runtime.questPrimaryPlaces[primaryKey] == nil or primaryRejectedForSpawn ~= nil then
				runtime.questPrimaryPlaces[primaryKey] = selected
			end
		end
	end
	local pose = {
		x = tonumber(selected.x) or 0,
		y = tonumber(selected.y) or 0,
		z = tonumber(selected.z) or 0,
		rotationX = 0,
		rotationY = normalizeYaw((tonumber(selected.rotation) or tonumber(selected.rotationY) or 0)
			+ (tonumber(position.rotationOffsetY) or 0)),
		rotationZ = 0,
		place = selected,
	}
	if selected.type ~= nil then
		pose.placeType = selected.type
	end
	return pose
end

local function normalizedPlaceFilter(value)
	if type(value) == "table" then
		local entries = {}
		for _, item in ipairs(value) do
			table.insert(entries, string.lower(tostring(item or "")))
		end
		return table.concat(entries, ",")
	end
	return string.lower(tostring(value or ""))
end

local function samePlaceTarget(first, second)
	if first == nil or second == nil
		or string.lower(tostring(first.selector or "")) ~= "placetype"
		or string.lower(tostring(second.selector or "")) ~= "placetype" then
		return false
	end
	local firstType = first.placeType or first.type or first.targetType or first.value
	local secondType = second.placeType or second.type or second.targetType or second.value
	return string.lower(tostring(firstType or "")) == string.lower(tostring(secondType or ""))
		and tostring(first.character or first.characterNumber or first.neighbourId or "")
			== tostring(second.character or second.characterNumber or second.neighbourId or "")
		and normalizedPlaceFilter(first.placeSizes or first.sizeTypes)
			== normalizedPlaceFilter(second.placeSizes or second.sizeTypes)
		and normalizedPlaceFilter(first.minPlaceSize or first.minSizeType)
			== normalizedPlaceFilter(second.minPlaceSize or second.minSizeType)
		and tostring(first.strictPlaceSize or "") == tostring(second.strictPlaceSize or "")
		and tostring(first.excludeOccupied or "") == tostring(second.excludeOccupied or "")
end

--- Find the nearest preceding wait step that points to the same place as a meeting.
--- The meeting reuses its resolved pose so the NPC and the player's wait destination agree.
function IAQuestPositionResolver.getPreviousMatchingWaitStep(runtime, step)
	if runtime == nil or step == nil or step.type ~= "meet_character"
		or runtime.definition == nil or type(runtime.definition.steps) ~= "table" then
		return nil
	end
	local currentIndex = nil
	for index, candidate in ipairs(runtime.definition.steps) do
		if candidate ~= nil and tostring(candidate.id) == tostring(step.id) then
			currentIndex = index
			break
		end
	end
	if currentIndex == nil then
		return nil
	end
	for index = currentIndex - 1, 1, -1 do
		local candidate = runtime.definition.steps[index]
		if candidate ~= nil and candidate.type == "wait"
			and samePlaceTarget(candidate.position, step.position) then
			return candidate
		end
	end
	return nil
end

--- True when a wait destination is reused by a later meeting step in the same quest.
function IAQuestPositionResolver.hasMatchingMeetingAfterWait(runtime, step)
	if runtime == nil or step == nil or step.type ~= "wait"
		or runtime.definition == nil or type(runtime.definition.steps) ~= "table" then
		return false
	end
	local currentIndex = nil
	for index, candidate in ipairs(runtime.definition.steps) do
		if candidate ~= nil and tostring(candidate.id) == tostring(step.id) then
			currentIndex = index
			break
		end
	end
	if currentIndex == nil then
		return false
	end
	for index = currentIndex + 1, #runtime.definition.steps do
		local candidate = runtime.definition.steps[index]
		if candidate ~= nil and candidate.type == "meet_character"
			and samePlaceTarget(step.position, candidate.position) then
			return true
		end
	end
	return false
end

--- Local player's farm id (nil when unavailable). Prefers the borrow layer, which already
--- encapsulates farm-id resolution for the mod.
local function getPlayerFarmId()
	if IABorrowAccess ~= nil and type(IABorrowAccess.getPlayerFarmId) == "function" then
		local ok, id = IAsafeCall("IAQuestPositionResolver.getPlayerFarmId",
			IABorrowAccess.getPlayerFarmId)
		if ok and id ~= nil then
			return tonumber(id)
		end
	end
	if g_localPlayer ~= nil and g_localPlayer.farmId ~= nil then
		return tonumber(g_localPlayer.farmId)
	end
	if g_currentMission ~= nil and type(g_currentMission.getFarmId) == "function" then
		local ok, id = IAsafeCall("IAQuestPositionResolver.getCurrentFarmId",
			g_currentMission.getFarmId, g_currentMission)
		if ok and id ~= nil then
			return tonumber(id)
		end
	end
	return nil
end

--- Farmland id for a farmland entry / field (nil when neither exposes one).
local function getFarmlandId(farmland, field)
	if farmland ~= nil then
		if farmland.id ~= nil then
			return tonumber(farmland.id)
		end
		if farmland.farmlandId ~= nil then
			return tonumber(farmland.farmlandId)
		end
	end
	if field ~= nil then
		if field.farmland ~= nil and field.farmland.id ~= nil then
			return tonumber(field.farmland.id)
		end
		if field.farmlandId ~= nil then
			return tonumber(field.farmlandId)
		end
	end
	return nil
end

local function isFieldScheduledOrActive(farmlandId)
	local wantedId = tonumber(farmlandId)
	if wantedId == nil then
		return false
	end
	for _, neighbour in pairs(IANeighbours ~= nil and IANeighbours.neighbours or {}) do
		if neighbour ~= nil then
			local situation = neighbour.activeSituation
			if situation ~= nil and situation.jobType ~= nil
				and tonumber(situation.farmlandId) == wantedId then
				return true
			end
			-- The day scheduler writes situationScheduleTasks; fieldworkScheduleTasks is the legacy
			-- queue still carried by older saves and tooling.
			for _, row in ipairs(neighbour.situationScheduleTasks or {}) do
				if row ~= nil and tonumber(row.farmlandId) == wantedId then
					return true
				end
			end
			for _, row in ipairs(neighbour.fieldworkScheduleTasks or {}) do
				if row ~= nil and tonumber(row.farmlandId) == wantedId then
					return true
				end
			end
		end
	end
	local helper = IANeighbours ~= nil and IANeighbours.gameLoopHelper or nil
	if helper ~= nil and type(helper.hasActivePlayerFieldOutcomeForFarmland) == "function" then
		local ok, active = IAsafeCall("IAQuestPositionResolver.hasActivePlayerFieldOutcome",
			helper.hasActivePlayerFieldOutcomeForFarmland, helper, wantedId)
		if ok and active == true then
			return true
		end
	end
	return false
end

--- True when the farmland/field is owned by the given farm. FS25 exposes the canonical owner as
--- `farmland.isOwned` + `farmland.farmId` (this is what IAGameLoopHelper / IANeighbours use to tell
--- player farmland from NPC farmland); `field.fieldState.ownerFarmId` is only a last-resort fallback
--- because it is not reliably set for player fields.
local function isFarmlandOwnedByFarm(farmland, field, farmId)
	if farmId == nil then
		return false
	end
	local want = tonumber(farmId)
	if farmland ~= nil then
		local owner = tonumber(farmland.farmId)
		if owner == nil and farmland.ownerFarmId ~= nil then
			owner = tonumber(farmland.ownerFarmId)
		end
		if owner ~= nil then
			return owner == want
		end
		if type(farmland.getOwnerFarmId) == "function" then
			local ok, value = IAsafeCall("IAQuestPositionResolver.getFarmlandOwnerFarmId",
				farmland.getOwnerFarmId, farmland)
			if ok and value ~= nil then
				return tonumber(value) == want
			end
		end
		if type(farmland.getIsOwnedByFarm) == "function" then
			local ok, owned = IAsafeCall("IAQuestPositionResolver.isOwnedByFarm",
				farmland.getIsOwnedByFarm, farmland, farmId)
			if ok then
				return owned == true
			end
		end
	end
	if field ~= nil and field.fieldState ~= nil and field.fieldState.ownerFarmId ~= nil then
		return tonumber(field.fieldState.ownerFarmId) == want
	end
	return false
end

--- Quest field-state tokens → FS25 growth-state names. READY_TO_HARVEST is the quest vocabulary;
--- the engine's name for the same state is "harvestReady".
local FIELD_STATE_NAME_ALIASES = {
	readytoharvest = "harvestready",
}

--- Normalize a field-state/growth-state name the way IAGameLoopHelper:doesFieldMatchSituationConfig
--- does: lowercase, drop separators, the trailing variant digit and the "Second" suffix.
local function normalizeFieldStateName(name)
	if name == nil then
		return nil
	end
	local n = string.lower(tostring(name))
	n = string.gsub(n, "[%s_%-]", "")
	n = string.gsub(n, "%d+$", "")
	n = string.gsub(n, "second$", "")
	local alias = FIELD_STATE_NAME_ALIASES[n]
	return alias or n
end

--- Build a set of normalized requested field-state names.
local function normalizeFieldStates(list)
	local set = {}
	if list ~= nil then
		for _, value in ipairs(list) do
			local name = normalizeFieldStateName(value)
			if name ~= nil then
				set[name] = true
			end
		end
	end
	return set
end

--- Growth-state name of a sampled field state (via the engine's growthStateToName table), or nil.
local function fieldStateGrowthName(fieldState)
	if fieldState == nil or type(getFruitTypeGrowthStateName) ~= "function" then
		return nil
	end
	local fruitIndex = tonumber(fieldState.fruitTypeIndex)
	local growthState = tonumber(fieldState.growthState) or tonumber(fieldState.growth)
	if fruitIndex == nil or growthState == nil then
		return nil
	end
	local ok, name = IAsafeCall("IAQuestPositionResolver.getGrowthStateName",
		getFruitTypeGrowthStateName, fruitIndex, growthState)
	if ok then
		return name
	end
	return nil
end

--- True when a sampled field state carries an actual crop (not empty/tramline).
local function fieldStateHasFruit(fieldState)
	if fieldState == nil then
		return false
	end
	local fruitIndex = tonumber(fieldState.fruitTypeIndex)
	local growthState = tonumber(fieldState.growthState) or tonumber(fieldState.growth)
	local unknown = (FruitType ~= nil and FruitType.UNKNOWN ~= nil) and tonumber(FruitType.UNKNOWN) or 0
	if fruitIndex == nil or fruitIndex == 0 or fruitIndex == unknown then
		return false
	end
	if growthState ~= nil and growthState == 0 then
		return false
	end
	return true
end

--- True when the field's growth-state name matches one of the requested states.
--- Returns false for a withered crop and nil when the state cannot be judged (unknown growth
--- metadata) so callers stay permissive instead of rejecting on incomplete data.
local function fieldStateMatchesRequestedStates(fieldState, requestedStates)
	if next(requestedStates) == nil then
		return true
	end
	if fieldState == nil then
		return nil
	end
	if not fieldStateHasFruit(fieldState) then
		return false
	end
	local name = fieldStateGrowthName(fieldState)
	if name == nil then
		return nil
	end
	local norm = normalizeFieldStateName(name)
	if norm == "withered" then
		return false
	end
	return requestedStates[norm] == true
end

--- Field state used for selection. Prefers a fresh probe: `field.fieldState` is a cached snapshot
--- that can still read "harvestReady" on a crop that has since withered (which is why IAHelper
--- offers getFieldStateFresh). Falls back to the cached state when a fresh probe is unavailable.
local function getSelectionFieldState(field)
	if field == nil then
		return nil
	end
	if type(IAHelper_getFieldStateFresh) == "function" then
		local fresh = IAHelper_getFieldStateFresh(field)
		if fresh ~= nil then
			return fresh
		end
	end
	return field.fieldState or field
end

--- Sorted field list of a neighbour ("around his fields" selectors, R17). Prefers farmlands owned by
--- the neighbour; when this mod keeps map fields at farm 0 (no NPC ownership), it falls back to all
--- fields ordered by distance to the neighbour's homebase. Deterministic, so repeated resolution
--- lands on the same field (marker == spawned sensor/vehicle pose).
--- @param number|string character neighbour id
--- @return table list of { farmland, field, id }
local function collectNeighbourFieldEntries(character)
	local farmId = getCharacterFarmId(character)
	local farmlands = getContextFarmlands(nil)
	local owned, others = {}, {}
	for _, farmland in ipairs(farmlands) do
		local field = farmland ~= nil and (farmland.field or farmland) or nil
		if field ~= nil then
			local entry = {
				farmland = farmland,
				field = field,
				id = tonumber(getFarmlandId(farmland, field)) or 0,
			}
			if farmId ~= nil and isFarmlandOwnedByFarm(farmland, field, farmId) then
				table.insert(owned, entry)
			else
				table.insert(others, entry)
			end
		end
	end
	table.sort(owned, function(a, b) return a.id < b.id end)
	if #owned > 0 then
		return owned
	end
	-- No NPC-owned farmland: order by distance to the neighbour's homebase.
	local neighbour = nil
	if IANeighbours ~= nil and IANeighbours.neighbours ~= nil then
		for _, candidate in pairs(IANeighbours.neighbours) do
			if candidate ~= nil and tostring(candidate.id) == tostring(character) then
				neighbour = candidate
				break
			end
		end
	end
	local hx = neighbour ~= nil and (neighbour.realPositionX or neighbour.positionX) or nil
	local hz = neighbour ~= nil and (neighbour.realPositionZ or neighbour.positionZ) or nil
	local function fieldCenter(field)
		local cx, cz = tonumber(field.x), tonumber(field.z)
		if (cx == nil or cz == nil) and field ~= nil and field.polygonPoints ~= nil and field.polygonPoints[1] ~= nil
			and entityExists ~= nil and getWorldTranslation ~= nil then
			local node = field.polygonPoints[1]
			if entityExists(node) then
				local wx, _, wz = getWorldTranslation(node)
				if wx ~= nil and wz ~= nil then
					cx, cz = wx, wz
				end
			end
		end
		if (cx == nil or cz == nil) and field ~= nil then
			local minX, maxX = tonumber(field.minX), tonumber(field.maxX)
			local minZ, maxZ = tonumber(field.minZ), tonumber(field.maxZ)
			if minX ~= nil and maxX ~= nil and minZ ~= nil and maxZ ~= nil then
				cx, cz = (minX + maxX) * 0.5, (minZ + maxZ) * 0.5
			end
		end
		return cx, cz
	end
	for _, entry in ipairs(others) do
		local cx, cz = fieldCenter(entry.field)
		if cx ~= nil and cz ~= nil and hx ~= nil and hz ~= nil then
			entry.distance = (cx - hx) * (cx - hx) + (cz - hz) * (cz - hz)
		else
			entry.distance = math.huge
		end
	end
	table.sort(others, function(a, b)
		if a.distance == b.distance then
			return a.id < b.id
		end
		return a.distance < b.distance
	end)
	return others
end

function IAQuestPositionResolver:resolveField(position, context)
	local fieldSelector = position.field
	local fieldType = position.fieldType
	local availabilityCheck = context ~= nil and context.fieldAvailabilityCheck == true
	-- R17: <position selector="field"><character>N</character><index>k</index></position> selects the
	-- neighbour's k-th field ("around his fields") without pinning a crop.
	local characterFieldMode = fieldSelector == nil and fieldType == nil and position.character ~= nil
	if fieldSelector == nil and fieldType == nil and not characterFieldMode then
		return nil, "field selector missing field or fieldType"
	end
	local runtime = context ~= nil and context.questRuntime or nil
	local targetFarmlandId = tonumber(fieldSelector)
	local requestedStates = normalizeFieldStates(position.fieldStates)
	local allowOwned = position.allowOwnedFields == true
	local playerFarmId = getPlayerFarmId()
	local characterFarmId = getCharacterFarmId(position.character)

	local wantedFruitIndex = nil
	if fieldType ~= nil and fieldType ~= "" then
		if IAFieldwork ~= nil and type(IAFieldwork.resolveFruitTypeNameOrIndex) == "function" then
			wantedFruitIndex = IAFieldwork.resolveFruitTypeNameOrIndex(fieldType)
		end
		if wantedFruitIndex == nil then
			return nil, "field selector could not resolve fruit type " .. tostring(fieldType)
		end
	end

	local cacheKey = table.concat({
		tostring(fieldSelector or ""),
		tostring(fieldType or ""),
		table.concat(position.fieldStates or {}, ","),
		tostring(position.character or ""),
		tostring(position.index or ""),
		tostring(allowOwned),
	}, "|")

	local farmlands = getContextFarmlands(context)
	local field = nil
	if not availabilityCheck and runtime ~= nil and runtime.questFieldCache ~= nil then
		field = runtime.questFieldCache[cacheKey]
	end

	if characterFieldMode and field == nil then
		local entries = collectNeighbourFieldEntries(position.character)
		if #entries == 0 then
			return nil, "character " .. tostring(position.character) .. " has no field"
		end
		local index = math.max(1, tonumber(position.index) or 1)
		if index > #entries then
			index = #entries
		end
		field = entries[index].field
		if not availabilityCheck and runtime ~= nil then
			runtime.questFieldCache = runtime.questFieldCache or {}
			runtime.questFieldCache[cacheKey] = field
		end
	end

	local function evaluateFarmland(farmland)
		if farmland == nil then
			return nil
		end
		local candidateField = farmland.field or farmland
		if candidateField == nil then
			return nil
		end
		if targetFarmlandId ~= nil then
			local farmlandId = getFarmlandId(farmland, candidateField)
			if farmlandId == nil or farmlandId ~= targetFarmlandId then
				return nil
			end
		end
		local fieldState = getSelectionFieldState(candidateField)
		if wantedFruitIndex ~= nil then
			local haveFruit = fieldState ~= nil and tonumber(fieldState.fruitTypeIndex) or nil
			if haveFruit == nil or haveFruit ~= tonumber(wantedFruitIndex) then
				return nil
			end
		end
		if next(requestedStates) ~= nil then
			local stateMatches = fieldStateMatchesRequestedStates(fieldState, requestedStates)
			if stateMatches == false or (availabilityCheck and stateMatches ~= true) then
				return nil
			end
		end
		if not allowOwned and playerFarmId ~= nil and isFarmlandOwnedByFarm(farmland, candidateField, playerFarmId) then
			return nil
		end
		return candidateField
	end

	if field == nil then
		-- A full scan probes fresh field states; when it found nothing, back off for a few
		-- seconds instead of re-probing every field every frame.
		local nowSeconds = IANeighbours ~= nil and IANeighbours._wallClockSec or nil
		if not availabilityCheck and targetFarmlandId == nil and runtime ~= nil and runtime.questFieldNoMatchAt ~= nil
			and nowSeconds ~= nil and nowSeconds < runtime.questFieldNoMatchAt then
			return nil, "no matching field (rescan throttled)"
		end

		local matches = {}
		local characterMatches = {}
		for _, farmland in ipairs(farmlands) do
			local candidateField = evaluateFarmland(farmland)
			if candidateField ~= nil then
				table.insert(matches, candidateField)
				if characterFarmId ~= nil and isFarmlandOwnedByFarm(farmland, candidateField, characterFarmId) then
					table.insert(characterMatches, candidateField)
				end
			end
		end
		-- Prefer the quest giver's own field when it satisfies every other filter.
		if #characterMatches > 0 then
			matches = characterMatches
		end
		if #matches > 0 then
			field = availabilityCheck and matches[1] or matches[math.random(1, #matches)]
			if not availabilityCheck and runtime ~= nil then
				if runtime.questFieldCache == nil then
					runtime.questFieldCache = {}
				end
				runtime.questFieldCache[cacheKey] = field
				runtime.questFieldNoMatchAt = nil
			end
		elseif not availabilityCheck and runtime ~= nil and nowSeconds ~= nil then
			runtime.questFieldNoMatchAt = nowSeconds + 5
		end
	end

	if field == nil and not availabilityCheck and targetFarmlandId ~= nil and IAHelper_getFieldForFarmlandId ~= nil then
		field = IAHelper_getFieldForFarmlandId(targetFarmlandId)
	end
	if field == nil then
		return nil, "field selector could not resolve field " .. tostring(fieldSelector or fieldType)
	end
	if availabilityCheck then
		return { field = field }, nil
	end
	-- Reuse a previously resolved pose for the same selector (stable marker/spawn/check target).
	if runtime ~= nil and runtime.questFieldPoseCache ~= nil then
		local cachedPose = runtime.questFieldPoseCache[cacheKey]
		if cachedPose ~= nil then
			return {
				x = cachedPose.x,
				y = cachedPose.y or 0,
				z = cachedPose.z,
				rotationX = 0,
				rotationY = cachedPose.rotationY or 0,
				rotationZ = 0,
				field = field,
			}
		end
	end
	local candidate = nil
	if IAHelper_getRandomPointsInField ~= nil then
		local points = IAHelper_getRandomPointsInField(field, 1, nil)
		if points ~= nil and #points > 0 then
			candidate = points[1]
		end
	end
	if candidate == nil then
		if IAHelper_computeFieldBorderSpawnPose ~= nil then
			local x, z, yaw = IAHelper_computeFieldBorderSpawnPose(field, 0, 0)
			if x ~= nil and z ~= nil then
				candidate = { x = x, y = 0, z = z, rotationY = yaw }
			end
		end
	end
	if candidate == nil then
		candidate = {
			x = tonumber(field.x) or 0,
			y = tonumber(field.y) or 0,
			z = tonumber(field.z) or 0,
			rotationY = tonumber(field.rotation) or 0,
		}
	end
	local poseYaw = normalizeYaw(candidate.rotationY or candidate.rotation or 0)
	local pose = {
		x = tonumber(candidate.x) or 0,
		y = tonumber(candidate.y) or 0,
		z = tonumber(candidate.z) or 0,
	}
	-- R17: cache the resolved POSE, not only the field. IAHelper_getRandomPointsInField() returns a
	-- random point on every call, so a selector resolved twice (step marker vs. spawn/check pose)
	-- could disagree and the marker wandered around the field.
	if runtime ~= nil then
		runtime.questFieldPoseCache = runtime.questFieldPoseCache or {}
		runtime.questFieldPoseCache[cacheKey] = { x = pose.x, y = pose.y, z = pose.z, rotationY = poseYaw }
	end
	return {
		x = pose.x,
		y = pose.y,
		z = pose.z,
		rotationX = 0,
		rotationY = poseYaw,
		rotationZ = 0,
		field = field,
	}
end

--- Distance between loan units when several are spawned in the vehicle shop spawn area.
IAQuestPositionResolver.SHOP_SPAWN_UNIT_PITCH_M = 14

--- Pose inside the game's vehicle shop spawn area (`g_currentMission.storeSpawnPlaces`) for the
--- given unit index. Picks the rectangle nearest the player and steps `index` units along its row,
--- so a multi-unit loan (combine + header + trailer) does not overlap. Nil when the map has no
--- shop spawn area.
-- @param number|nil index 1-based unit slot (default 1)
-- @return table|nil pose { x, y, z, rotationY, dirX, dirZ }
function IAQuestPositionResolver.getShopSpawnPose(index, runtime)
	index = math.max(1, tonumber(index) or 1)
	local mission = g_currentMission
	local spawnPlaces = mission ~= nil and mission.storeSpawnPlaces or nil
	if type(spawnPlaces) ~= "table" or #spawnPlaces == 0 then
		return nil
	end

	local basePose = runtime ~= nil and runtime.questShopSpawnBasePose or nil
	if basePose == nil then
		local playerX, playerZ = nil, nil
		if g_localPlayer ~= nil and type(g_localPlayer.getPosition) == "function" then
			local ok, x, _, z = IAsafeCall("IAQuestPositionResolver.getPlayerPosition",
				g_localPlayer.getPosition, g_localPlayer)
			if ok and x ~= nil then
				playerX, playerZ = x, z
			end
		end

		local best, bestDist = nil, nil
		for _, spawn in ipairs(spawnPlaces) do
			if spawn ~= nil and tonumber(spawn.startX) ~= nil and tonumber(spawn.startZ) ~= nil then
				if playerX == nil then
					best = spawn
					break
				end
				local dx = tonumber(spawn.startX) - playerX
				local dz = tonumber(spawn.startZ) - playerZ
				local distSq = dx * dx + dz * dz
				if bestDist == nil or distSq < bestDist then
					best, bestDist = spawn, distSq
				end
			end
		end
		if best == nil then
			return nil
		end

		local startX = tonumber(best.startX) or 0
		local startZ = tonumber(best.startZ) or 0
		local rotY = tonumber(best.rotY) or 0
		local dirX = tonumber(best.dirX) or 0
		local dirZ = tonumber(best.dirZ) or 0
		local dirLen = math.sqrt(dirX * dirX + dirZ * dirZ)
		if dirLen < 1e-6 then
			dirX, dirZ = math.cos(rotY), math.sin(rotY)
		else
			dirX, dirZ = dirX / dirLen, dirZ / dirLen
		end
		basePose = {
			x = startX,
			y = tonumber(best.startY) or 0,
			z = startZ,
			rotationY = rotY,
			dirX = dirX,
			dirZ = dirZ,
		}
		if runtime ~= nil then
			runtime.questShopSpawnBasePose = basePose
		end
	end

	local dirX = tonumber(basePose.dirX) or 0
	local dirZ = tonumber(basePose.dirZ) or 0
	local rotY = tonumber(basePose.rotationY) or 0
	local offset = (index - 1) * IAQuestPositionResolver.SHOP_SPAWN_UNIT_PITCH_M
	local x = (tonumber(basePose.x) or 0) + dirX * offset
	local z = (tonumber(basePose.z) or 0) + dirZ * offset
	local y = tonumber(basePose.y) or 0
	if g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
		local terrainY = getTerrainHeightAtWorldPos(g_terrainNode, x, 0, z)
		if terrainY ~= nil and terrainY == terrainY then
			y = terrainY + 0.2
		end
	end

	return { x = x, y = y, z = z, rotationY = rotY, dirX = dirX, dirZ = dirZ }
end

function IAQuestPositionResolver:resolveShopSpawn(position, context)
	local index = position ~= nil and (position.index or position.unitIndex) or 1
	local runtime = context ~= nil and context.questRuntime or nil
	local pose = IAQuestPositionResolver.getShopSpawnPose(index, runtime)
	if pose == nil then
		return nil, "no vehicle shop spawn area available"
	end
	pose.rotationX = 0
	pose.rotationZ = 0
	pose.selector = "shopSpawn"
	return pose
end

--- Resolve the REAL map workshop repair trigger (the PlaceableWorkshop player trigger the game
--- uses to open the repair UI). Runtime-only, so a map with no PlaceableWorkshop resolves to an
--- error instead of a hardcoded coordinate. The goto step for repair quests points here, never at
--- the generic placeType=workshop place.
function IAQuestPositionResolver:resolveWorkshopTrigger(position, context)
	if IAQuestVehicleCondition == nil or type(IAQuestVehicleCondition.getWorkshopSellingPoints) ~= "function" then
		return nil, "workshop trigger module unavailable"
	end
	local workshops = IAQuestVehicleCondition.getWorkshopSellingPoints()
	if #workshops == 0 then
		return nil, "no workshop repair trigger on this map"
	end
	local workshop = workshops[1]
	local node = workshop.playerTrigger or workshop.triggerNode
	if node == nil or getWorldTranslation == nil then
		return nil, "workshop trigger node unavailable"
	end
	local ok, x, y, z = IAsafeCall("IAQuestPositionResolver.getNodePosition",
		getWorldTranslation, node)
	if not ok or x == nil then
		return nil, "workshop trigger pose unavailable"
	end
	return {
		x = x,
		y = y or 0,
		z = z,
		rotationX = 0,
		rotationY = 0,
		rotationZ = 0,
		selector = "workshopTrigger",
		workshop = workshop,
	}
end

--- Real vehicle dealer / workshop icon: the game's vehicle shop spawn area (`storeSpawnPlaces`),
--- the same place loan vehicles are spawned and where the map draws the dealer icon. Reachable
--- and marker-backed; fails with a clear message when the map has no shop spawn area.
function IAQuestPositionResolver:resolveVehicleDealer(position, context)
	local index = position ~= nil and (position.index or position.unitIndex) or 1
	local runtime = context ~= nil and context.questRuntime or nil
	local pose = IAQuestPositionResolver.getShopSpawnPose(index, runtime)
	if pose == nil then
		return nil, "no vehicle shop spawn area (dealer icon) on this map"
	end
	pose.rotationX = 0
	pose.rotationZ = 0
	pose.selector = "vehicleDealer"
	pose.displayName = "Vehicle dealer"
	return pose
end

--- Collect economy selling stations in the same shape IAPlacesLoader uses (wrapper { station } or
--- flat), with a helper `supportsFillType` for fill-type filtering.
-- @return table list of { station = table, supportsFillType = function }
local function collectSellingStationEntries()
	local out = {}
	local m = g_currentMission
	local stations = m ~= nil and m.economyManager ~= nil and m.economyManager.sellingStations or nil
	if type(stations) ~= "table" then
		return out
	end
	for _, entry in ipairs(stations) do
		local station = entry
		if entry ~= nil and type(entry.station) == "table" then
			station = entry.station
		end
		if station ~= nil and type(station.unloadTriggers) == "table" then
			local supported = type(station.supportedFillTypes) == "table" and station.supportedFillTypes or nil
			table.insert(out, {
				station = station,
				supportsFillType = function(fillTypeIndex)
					if fillTypeIndex == nil then
						return true
					end
					if supported == nil or next(supported) == nil then
						return true
					end
					return supported[fillTypeIndex] ~= nil
				end,
			})
		end
	end
	return out
end

--- Real manure buying/sell station. Resolves the map's `buyingStationManure` placeable (or a
--- selling station that accepts MANURE) to its unload trigger pose. Never falls back to the
--- generic place system; a map without a manure station is a clear resolution error.
function IAQuestPositionResolver:resolveManureBuyingStation(position, context)
	local ps = g_currentMission ~= nil and g_currentMission.placeableSystem or nil
	local candidates = {}
	if ps ~= nil and ps.placeables ~= nil then
		for _, placeable in ipairs(ps.placeables) do
			if placeable ~= nil and placeable.spec_sellingStation ~= nil and not placeable.isDeleted then
				local config = string.lower(tostring(placeable.configFileNameClean or placeable.configFileName or ""))
				local typeName = string.lower(tostring(placeable.typeName or ""))
				if config == "buystationmanure" or config:find("manure", 1, true) ~= nil
					or typeName == "buyingstationmanure" then
					table.insert(candidates, placeable)
				end
			end
		end
	end
	-- Fallback: a selling station that accepts MANURE (some maps model the buying station as a
	-- plain sellingStation placeable).
	if #candidates == 0 and IAQuestVehicleCondition ~= nil then
		local manureIndex = IAQuestVehicleCondition.resolveFillTypeIndex("manure")
		for _, entry in ipairs(collectSellingStationEntries()) do
			if entry ~= nil and entry.station ~= nil and entry.supportsFillType(manureIndex) then
				table.insert(candidates, entry.station)
			end
		end
	end
	if #candidates == 0 then
		return nil, "no manure buying station on this map"
	end
	table.sort(candidates, function(a, b)
		return tostring(a.uniqueId or a.rootNodeName or "") < tostring(b.uniqueId or b.rootNodeName or "")
	end)
	local selected = candidates[1]
	local pose = nil
	if selected.spec_sellingStation ~= nil then
		local station = selected.spec_sellingStation.sellingStation or selected.spec_sellingStation
		local triggers = station ~= nil and station.unloadTriggers or nil
		if type(triggers) == "table" then
			for _, trigger in ipairs(triggers) do
				local node = trigger ~= nil and (trigger.aiNode or trigger.triggerNode) or nil
				if node ~= nil and getWorldTranslation ~= nil then
					local ok, x, y, z = IAsafeCall("IAQuestPositionResolver.getNodePosition",
						getWorldTranslation, node)
					if ok and x ~= nil then
						pose = { x = x, y = y or 0, z = z }
						break
					end
				end
			end
		end
	end
	if pose == nil and selected.rootNode ~= nil and getWorldTranslation ~= nil then
		local ok, x, y, z = IAsafeCall("IAQuestPositionResolver.getSelectedPosition",
			getWorldTranslation, selected.rootNode)
		if ok and x ~= nil then
			pose = { x = x, y = y or 0, z = z }
		end
	end
	if pose == nil then
		return nil, "manure buying station pose unavailable"
	end
	pose.rotationX = 0
	pose.rotationY = 0
	pose.rotationZ = 0
	pose.selector = "manureBuyingStation"
	pose.station = selected
	pose.place = selected
	pose.displayName = "Manure buying station"
	return pose
end

--- Character-size place at a neighbour's private door. Resolves the neighbour's assigned homebase
--- places filtered to `sizeType == "character"` (the door-side spots of their farm buildings), so
--- an on-foot pickup (e.g. a data stick) is never routed to a vehicle-sized yard slot.
function IAQuestPositionResolver:resolveCharacterFrontDoor(position, context)
	local character = position ~= nil and (position.character or position.characterNumber or position.neighbourId) or nil
	if character == nil or character == "" then
		character = getQuestOwningCharacter(context)
	end
	if character == nil or character == "" then
		return nil, "characterFrontDoor selector missing character"
	end
	local assignedIds = getNeighbourHomebasePlaceIdSet(character)
	local places = getContextPlaces(context)
	local candidates = {}
	for _, place in ipairs(places) do
		if place ~= nil and placeIsAssignedToNeighbour(assignedIds, place)
			and string.lower(tostring(place.type or "")) == "character_homebase"
			and string.lower(tostring(place.sizeType or "")) == "character" then
			table.insert(candidates, place)
		end
	end
	if #candidates == 0 then
		-- The map may only define larger homebase slots for this neighbour; the closest assigned
		-- character-sized semantic is better than a vehicle slot, so fall back to any assigned
		-- character_homebase place of the smallest available size before failing.
		local fallback = {}
		for _, place in ipairs(places) do
			if place ~= nil and placeIsAssignedToNeighbour(assignedIds, place)
				and string.lower(tostring(place.type or "")) == "character_homebase" then
				table.insert(fallback, place)
			end
		end
		if #fallback == 0 then
			return nil, "character " .. tostring(character) .. " has no front-door (character_homebase) place"
		end
		table.sort(fallback, function(a, b)
			local ra = PLACE_SIZE_RANK[string.lower(tostring(a.sizeType or ""))] or 99
			local rb = PLACE_SIZE_RANK[string.lower(tostring(b.sizeType or ""))] or 99
			return ra < rb
		end)
		candidates = fallback
	end
	table.sort(candidates, function(a, b)
		return tostring(a.id or "") < tostring(b.id or "")
	end)
	local selected = candidates[1]
	local ownerNeighbour = findNeighbourById(character)
	local ownerName = ownerNeighbour ~= nil and ownerNeighbour.name or ("Character " .. tostring(character))
	return {
		x = tonumber(selected.x) or 0,
		y = tonumber(selected.y) or 0,
		z = tonumber(selected.z) or 0,
		rotationX = 0,
		rotationY = tonumber(selected.rotation) or tonumber(selected.rotationY) or 0,
		rotationZ = 0,
		selector = "characterFrontDoor",
		place = selected,
		placeType = selected.type,
		ownerCharacterId = tonumber(character),
		displayName = "Front door of " .. tostring(ownerName),
	}
end

--- Official unloading station (map selling station / rail loading point) that accepts the
--- requested fill type. Resolved from the real economy manager, never the place system. The
--- returned pose carries the station + a `noPayoutKey` so the quest manager can mark the station
--- as quest-reward-only (the player must not be paid for tipping here).
--- True when one unload trigger of a station accepts the fill type. `UnloadTrigger.fillTypes` is the
--- authoritative per-trigger table (UnloadingStation:validateUnloadTriggers uses it), so a station
--- that supports a product globally can still have a trigger for a different product group.
local function unloadTriggerAcceptsFillType(trigger, fillTypeIndex)
	if trigger == nil or fillTypeIndex == nil then
		return false
	end
	if type(trigger.fillTypes) == "table" then
		return trigger.fillTypes[fillTypeIndex] ~= nil
	end
	return true -- trigger without a fill-type table inherits the station's support
end

local function unloadTriggerMatchesType(trigger, wantedType)
	if wantedType == nil or wantedType == "" then
		return true
	end
	local triggerClass = nil
	if ClassUtil ~= nil and type(ClassUtil.getClassObjectByObject) == "function" then
		triggerClass = ClassUtil.getClassObjectByObject(trigger)
	end
	if wantedType == "bulk" then
		return UnloadTrigger ~= nil and triggerClass == UnloadTrigger
	elseif wantedType == "pallet" then
		return (PalletUnloadTrigger ~= nil and triggerClass == PalletUnloadTrigger)
			or type(trigger.palletsInRange) == "table"
	elseif wantedType == "bale" then
		return (BaleUnloadTrigger ~= nil and triggerClass == BaleUnloadTrigger)
			or type(trigger.balesInTrigger) == "table"
			or (trigger.triggerNode ~= nil and trigger.exactFillRootNode == nil
				and trigger.palletsInRange == nil and trigger.woodInTrigger == nil)
	elseif wantedType == "wood" then
		return (WoodUnloadTrigger ~= nil and triggerClass == WoodUnloadTrigger)
			or type(trigger.woodInTrigger) == "table"
	end
	return false
end

local function stationHasMatchingUnloadTrigger(station, fillTypeIndex, wantedType)
	for _, trigger in ipairs(station ~= nil and station.unloadTriggers or {}) do
		if unloadTriggerMatchesType(trigger, wantedType)
			and unloadTriggerAcceptsFillType(trigger, fillTypeIndex) then
			return true
		end
	end
	return false
end

--- True when the selling station (station level OR one of its unload triggers) accepts the fill
--- type. Used by `officialUnloading` so the marked destination really accepts the goods.
local function sellingStationAcceptsFillType(station, fillTypeIndex)
	if station == nil or fillTypeIndex == nil then
		return false
	end
	local verdict = nil
	local supported = type(station.supportedFillTypes) == "table" and station.supportedFillTypes or nil
	if supported ~= nil and next(supported) ~= nil then
		verdict = supported[fillTypeIndex] ~= nil
	end
	local spec = station.spec_sellingStation
	local accepted = spec ~= nil and type(spec.acceptedFillTypes) == "table" and spec.acceptedFillTypes or nil
	if accepted ~= nil and next(accepted) ~= nil then
		verdict = (verdict == true) or accepted[fillTypeIndex] ~= nil
	end
	if verdict ~= nil then
		return verdict
	end
	if type(station.unloadTriggers) == "table" then
		for _, trigger in ipairs(station.unloadTriggers) do
			if type(trigger) == "table" and type(trigger.fillTypes) == "table"
				and trigger.fillTypes[fillTypeIndex] ~= nil then
				return true
			end
		end
	end
	-- No machine-readable acceptance data: keep the historical "accepts" behaviour instead of
	-- refusing every station (documented fail-soft).
	return true
end

function IAQuestPositionResolver:resolveOfficialUnloading(position, context)
	if position == nil or position.fillType == nil or position.fillType == "" then
		return nil, "officialUnloading selector missing fillType"
	end
	local unloadTriggerType = position.unloadTriggerType
	if unloadTriggerType ~= nil and unloadTriggerType ~= ""
		and unloadTriggerType ~= "bulk" and unloadTriggerType ~= "pallet"
		and unloadTriggerType ~= "bale" and unloadTriggerType ~= "wood" then
		return nil, "officialUnloading selector has unsupported unloadTriggerType "
			.. tostring(unloadTriggerType)
	end
	local fillTypeIndex = nil
	if IAQuestVehicleCondition ~= nil then
		fillTypeIndex = IAQuestVehicleCondition.resolveFillTypeIndex(position.fillType)
	end
	if fillTypeIndex == nil then
		return nil, "officialUnloading selector could not resolve fill type " .. tostring(position.fillType)
	end
	local entries = collectSellingStationEntries()
	local filtered = {}
	for _, entry in ipairs(entries) do
		-- R17: station-level support is not enough when the station has several triggers — verify the
		-- station (or one of its unload triggers) actually accepts the fill type.
		if entry.supportsFillType(fillTypeIndex)
			and sellingStationAcceptsFillType(entry.station, fillTypeIndex)
			and (unloadTriggerType == nil or unloadTriggerType == ""
				or stationHasMatchingUnloadTrigger(entry.station, fillTypeIndex, unloadTriggerType)) then
			table.insert(filtered, entry)
		end
	end
	if #filtered == 0 then
		if unloadTriggerType ~= nil and unloadTriggerType ~= "" then
			return nil, "no official unloading station accepts " .. tostring(position.fillType)
				.. " via a " .. tostring(unloadTriggerType) .. " trigger"
		end
		return nil, "no official unloading station accepts " .. tostring(position.fillType)
	end
	table.sort(filtered, function(a, b)
		return tostring(a.station.rootNodeName or a.station.id or "") < tostring(b.station.rootNodeName or b.station.id or "")
	end)
	local authoredIndex = position.index ~= nil
	local index = math.max(1, tonumber(position.index) or 1)
	if index > #filtered then
		index = #filtered
	end
	if #filtered > 1 then
		local names = {}
		for i, entry in ipairs(filtered) do
			names[#names + 1] = string.format("%d=%s", i, tostring(entry.station.rootNodeName or entry.station.id or i))
		end
		warnOnce("IAQuestPositionResolver:resolveOfficialUnloading()",
			"officialUnloading:" .. tostring(authoredIndex and index or "none"),
			"multiple official unloading stations match (" .. table.concat(names, ", ")
				.. "); using index " .. tostring(index)
				.. (authoredIndex and "" or " (deterministic first match, set <index> to pick another)"))
	end
	local selected = filtered[index]
	local station = selected.station
	local pose = nil
	-- Prefer an unload trigger that really accepts this fill type (multi-product stations expose
	-- separate triggers); only fall back to any trigger when no per-trigger data is available.
	local function triggerPose(requireFillType)
		for _, trigger in ipairs(station.unloadTriggers or {}) do
			local matches = (requireFillType ~= true or unloadTriggerAcceptsFillType(trigger, fillTypeIndex))
				and unloadTriggerMatchesType(trigger, unloadTriggerType)
			local node = trigger ~= nil and (trigger.aiNode or trigger.triggerNode) or nil
			if matches and node ~= nil and getWorldTranslation ~= nil then
				local ok, x, y, z = IAsafeCall("IAQuestPositionResolver.getStationNodePosition",
					getWorldTranslation, node)
				if ok and x ~= nil then
					return { x = x, y = y or 0, z = z }
				end
			end
		end
		return nil
	end
	pose = triggerPose(true) or triggerPose(false)
	if pose == nil and station.rootNode ~= nil and getWorldTranslation ~= nil then
		local ok, x, y, z = IAsafeCall("IAQuestPositionResolver.getStationPosition",
			getWorldTranslation, station.rootNode)
		if ok and x ~= nil then
			pose = { x = x, y = y or 0, z = z }
		end
	end
	if pose == nil then
		return nil, "official unloading station trigger pose unavailable"
	end
	pose.rotationX = 0
	pose.rotationY = 0
	pose.rotationZ = 0
	pose.selector = "officialUnloading"
	pose.station = station
	pose.silo = station
	pose.fillTypeIndex = fillTypeIndex
	pose.unloadTriggerType = unloadTriggerType
	pose.noPayoutKey = station.owningPlaceable ~= nil and tostring(station.owningPlaceable.uniqueId)
		or tostring(station.id or station.rootNodeName or "official-unloading")
	pose.displayName = station.rootNodeName or "Official unloading station"
	return pose
end

--- Live silo placeables (spec_silo) with the station a bulk step needs: the LOADING station for
--- a source silo (the player fills the trailer there), the UNLOADING station for a target silo
--- (the player tips the trailer there). Never hardcodes coordinates.
-- @param boolean wantLoading true = loadingStation (siloSource), false = unloadingStation (siloTarget)
-- @return table list of placeables
local function collectSiloPlaceables(wantLoading)
	local out = {}
	local ps = g_currentMission ~= nil and g_currentMission.placeableSystem or nil
	if ps == nil or ps.placeables == nil then
		return out
	end
	for _, placeable in ipairs(ps.placeables) do
		if placeable ~= nil and placeable.spec_silo ~= nil then
			local station = wantLoading and placeable.spec_silo.loadingStation or placeable.spec_silo.unloadingStation
			if station ~= nil then
				table.insert(out, placeable)
			end
		end
	end
	return out
end

--- Stable ordering key for a silo placeable (deterministic index selection).
local function siloSortKey(placeable)
	local uid = tonumber(placeable ~= nil and placeable.uniqueId or nil)
	local id = uid or 0
	local name = placeable ~= nil and placeable.configFileName or tostring(placeable ~= nil and placeable.uniqueId or "")
	return string.format("%012d:%s", id, tostring(name))
end

--- World position of the station trigger node a player drives to (prefer the AI node, then the
--- fill trigger node, then the placeable root). Nil when nothing exposes a node.
local function getSiloTriggerPose(placeable, wantLoading)
	local station = wantLoading and placeable.spec_silo.loadingStation or placeable.spec_silo.unloadingStation
	if station == nil then
		return nil
	end
	local triggers = wantLoading and station.loadTriggers or station.unloadTriggers
	if type(triggers) == "table" then
		for _, trigger in ipairs(triggers) do
			if trigger ~= nil then
				local node = trigger.aiNode or trigger.triggerNode or trigger.exactFillRootNode
				if node ~= nil and getWorldTranslation ~= nil then
					local ok, x, y, z = IAsafeCall("IAQuestPositionResolver.getPlaceableNodePosition",
						getWorldTranslation, node)
					if ok and x ~= nil then
						return { x = x, y = y or 0, z = z }
					end
				end
			end
		end
	end
	if placeable.rootNode ~= nil and getWorldTranslation ~= nil then
		local ok, x, y, z = IAsafeCall("IAQuestPositionResolver.getPlaceablePosition",
			getWorldTranslation, placeable.rootNode)
		if ok and x ~= nil then
			return { x = x, y = y or 0, z = z }
		end
	end
	return nil
end

--- Resolve a real silo placeable's load (siloSource) or unload (siloTarget) trigger. Candidates
--- are ordered deterministically and <index> (1-based) selects one; when several qualify and no
--- index was authored the ambiguity is reported once. Owner scope:
---   - <siloOwner>grainDealer|contractor|<character>N</siloOwner>  (new, role/owner scoped)
---   - <character>N</character>                                    (legacy owner scope)
--- An owner scope is STRICT: a silo that belongs to another neighbour never qualifies, so the
--- story target ("Brian's silo") can never land on Jacob's silo. An optional <fillType> keeps
--- only silos whose station supports the type. Every resolved pose carries a localized
--- <displayName> and the resolved <ownerCharacterId> for conversations and tests.
function IAQuestPositionResolver:resolveSilo(position, context, wantLoading)
	if position == nil then
		return nil, "silo selector missing position"
	end
	local candidates = collectSiloPlaceables(wantLoading == true)
	if #candidates == 0 then
		return nil, wantLoading == true and "no source silo (loading station) on this map"
			or "no target silo (unloading station) on this map"
	end

	-- Owner scope: the new <siloOwner> wins, the legacy <character> still works. Roles:
	--   grainDealer  -> the map's REAL trade silo (spec_silo + spec_sellingStation); when the map
	--                   has none, fall back to the contractor's silo (Paul), never a random farmer.
	--   contractor   -> Paul's own silo (strict).
	--   <character>N -> that neighbour's own silo (strict).
	-- The strict character scope means "Brian's silo" can never land on Jacob's silo.
	local scopeKind = nil          -- "trade" | "character"
	local scopeCharacter = nil
	local scopeSource = nil
	if position.siloOwner ~= nil and position.siloOwner ~= "" then
		local ownerKey = string.lower(tostring(position.siloOwner))
		if ownerKey == "graindealer" or ownerKey == "grain_dealer" then
			scopeKind = "trade"
			scopeSource = "siloOwner:grainDealer"
		else
			scopeKind = "character"
			scopeCharacter = resolveSiloScopeCharacter(position.siloOwner)
			scopeSource = "siloOwner:" .. tostring(position.siloOwner)
		end
	else
		local legacy = position.character or position.characterNumber or position.neighbourId
		if legacy ~= nil and legacy ~= "" then
			scopeKind = "character"
			scopeCharacter = tonumber(legacy)
			scopeSource = "character:" .. tostring(legacy)
		end
	end
	if scopeSource ~= nil and scopeKind ~= "trade" and scopeCharacter == nil then
		return nil, wantLoading == true and "silo source owner scope unresolved"
			or "silo target owner scope unresolved"
	end

	local function matchesFillType(placeable)
		local fillTypeName = position.fillType
		if fillTypeName == nil or fillTypeName == "" or IAQuestVehicleCondition == nil then
			return true
		end
		local fillTypeIndex = IAQuestVehicleCondition.resolveFillTypeIndex(fillTypeName)
		if fillTypeIndex == nil then
			return true
		end
		local station = wantLoading == true and placeable.spec_silo.loadingStation or placeable.spec_silo.unloadingStation
		if station == nil then
			return false
		end
		if type(station.getSupportedFillTypes) == "function" then
			local ok, supported = IAsafeCall("IAQuestPositionResolver.getSupportedFillTypes",
				station.getSupportedFillTypes, station)
			if ok and type(supported) == "table" then
				return supported[fillTypeIndex] == true or next(supported) == nil
			end
		end
		if type(station.supportedFillTypes) == "table" then
			return station.supportedFillTypes[fillTypeIndex] == true or next(station.supportedFillTypes) == nil
		end
		return true
	end

	--- True when the placeable is a real trade silo (a selling station with silo storage).
	local function isTradeSilo(placeable)
		return placeable ~= nil and placeable.spec_silo ~= nil and placeable.spec_sellingStation ~= nil
	end

	local filtered = {}
	if scopeKind == "trade" then
		-- Primary: the map's real trade silo(s), never a neighbour's farm silo.
		for _, placeable in ipairs(candidates) do
			if isTradeSilo(placeable) and matchesFillType(placeable) then
				table.insert(filtered, placeable)
			end
		end
		-- Fallback: the contractor's silo (Paul) when the map has no dedicated trade silo.
		if #filtered == 0 then
			local contractorId = resolveSiloScopeCharacter("contractor")
			if contractorId ~= nil then
				for _, placeable in ipairs(candidates) do
					if siloPlaceableBelongsToCharacter(placeable, contractorId) and matchesFillType(placeable) then
						table.insert(filtered, placeable)
					end
				end
				if #filtered > 0 then
					scopeCharacter = contractorId
					scopeKind = "character"
					scopeSource = "siloOwner:grainDealer(contractor fallback)"
				end
			end
		end
	else
		for _, placeable in ipairs(candidates) do
			if (scopeCharacter == nil or siloPlaceableBelongsToCharacter(placeable, scopeCharacter))
				and matchesFillType(placeable) then
				table.insert(filtered, placeable)
			end
		end
	end
	if #filtered == 0 then
		return nil, wantLoading == true and "no source silo matches the selector filters"
			or "no target silo matches the selector filters"
	end
	table.sort(filtered, function(a, b)
		return siloSortKey(a) < siloSortKey(b)
	end)

	local authoredIndex = position.index ~= nil
	local index = math.max(1, tonumber(position.index) or 1)
	if index > #filtered then
		index = #filtered
	end
	if #filtered > 1 then
		local names = {}
		for i, placeable in ipairs(filtered) do
			local label = placeable.configFileName or placeable.name or tostring(placeable.uniqueId)
			names[#names + 1] = string.format("%d=%s", i, tostring(label))
		end
		warnOnce("IAQuestPositionResolver:resolveSilo()",
			"silo:" .. tostring(wantLoading and "source" or "target") .. ":" .. tostring(authoredIndex and index or "none"),
			"multiple " .. (wantLoading and "source" or "target") .. " silos match ("
				.. table.concat(names, ", ") .. "); using index " .. tostring(index)
				.. (authoredIndex and "" or " (deterministic first match, set <index> to pick another)"))
	end

	local selected = filtered[index]
	local pose = getSiloTriggerPose(selected, wantLoading == true)
	if pose == nil then
		return nil, "silo station trigger pose unavailable"
	end
	pose.rotationX = 0
	pose.rotationY = 0
	pose.rotationZ = 0
	pose.selector = wantLoading == true and "siloSource" or "siloTarget"
	pose.silo = selected
	pose.place = selected
	-- Owner identity for conversations and tests. When no explicit scope was authored but the
	-- selected silo belongs to exactly one known neighbour, report that neighbour as the owner.
	local ownerCharacterId = scopeCharacter
	local isTradeSiloPick = scopeKind == "trade" and ownerCharacterId == nil
	if ownerCharacterId == nil and not isTradeSiloPick and IANeighbours ~= nil and IANeighbours.neighbours ~= nil then
		local uid = selected ~= nil and tostring(selected.uniqueId) or nil
		local matches = {}
		if uid ~= nil then
			for _, neighbour in pairs(IANeighbours.neighbours) do
				if neighbour ~= nil and not neighbour.isDeleted and neighbour.placeables ~= nil then
					for _, pl in pairs(neighbour.placeables) do
						if pl ~= nil and tostring(pl.uniqueId) == uid then
							matches[tonumber(neighbour.id)] = true
						end
					end
				end
			end
		end
		if matches ~= nil then
			local ids = {}
			for id in pairs(matches) do
				table.insert(ids, id)
			end
			if #ids == 1 then
				ownerCharacterId = ids[1]
			end
		end
	end
	pose.ownerCharacterId = ownerCharacterId
	if isTradeSiloPick then
		pose.displayName = (getDisplayLanguageCode ~= nil and getDisplayLanguageCode() == "de") and "Handelssilo" or "Trade silo"
	else
		pose.displayName = ownerCharacterId ~= nil and buildSiloDisplayName(ownerCharacterId) or nil
	end
	pose.siloOwnerScope = scopeSource
	return pose
end

function IAQuestPositionResolver:resolveRelative(position, context)
	local stepRef = position.stepRef or position.relativeTo
	if stepRef == nil or stepRef == "" then
		return nil, "relative selector missing stepRef / relativeTo"
	end
	local stepPositions = getContextStepPositions(context)
	local basePose = stepPositions[tostring(stepRef)]
	if basePose == nil then
		for key, pose in pairs(stepPositions) do
			if tostring(key) == tostring(stepRef) then
				basePose = pose
				break
			end
		end
	end
	if basePose == nil then
		local runtime = context ~= nil and context.questRuntime or nil
		local steps = runtime ~= nil and runtime.definition ~= nil and runtime.definition.steps or nil
		local referenceStep, referenceIndex, currentIndex
		if type(steps) == "table" then
			local currentStep = getContextQuestStep(context)
			for index, step in ipairs(steps) do
				if step ~= nil and tostring(step.id) == tostring(stepRef) then
					referenceStep = step
					referenceIndex = index
				end
				if currentStep ~= nil and step ~= nil and tostring(step.id) == tostring(currentStep.id) then
					currentIndex = index
				end
			end
		end
		local resolvingRefs = context ~= nil and context.resolvingStepRefs or {}
		local refKey = tostring(stepRef)
		if referenceStep ~= nil and referenceStep.type == "goto" and referenceStep.position ~= nil
			and (currentIndex == nil or referenceIndex < currentIndex) and not resolvingRefs[refKey] then
			local nestedContext = {}
			for key, value in pairs(context or {}) do
				nestedContext[key] = value
			end
			local nestedResolvingRefs = {}
			for key, value in pairs(resolvingRefs) do
				nestedResolvingRefs[key] = value
			end
			nestedResolvingRefs[refKey] = true
			nestedContext.resolvingStepRefs = nestedResolvingRefs
			nestedContext.questStepId = referenceStep.id
			nestedContext.currentStepId = nil
			basePose = self:resolve(referenceStep.position, nestedContext)
			if basePose ~= nil and runtime ~= nil then
				runtime.questStepPositions = runtime.questStepPositions or {}
				runtime.questStepPositions[refKey] = basePose
			end
		end
	end
	if basePose == nil then
		return nil, "relative selector stepRef not yet resolved: " .. tostring(stepRef)
	end
	local yaw = normalizeYaw(basePose.rotationY or basePose.rotation or 0)
	local dx = tonumber(position.offsetX) or 0
	local dz = tonumber(position.offsetZ) or 0
	local x = (basePose.x or 0) + dx * math.cos(yaw) + dz * math.sin(yaw)
	local z = (basePose.z or 0) + dx * math.sin(yaw) + dz * math.cos(yaw)
	local resultYaw = normalizeYaw(yaw + (tonumber(position.rotationY) or 0))
	return {
		x = x,
		y = basePose.y or 0,
		z = z,
		rotationX = 0,
		rotationY = resultYaw,
		rotationZ = 0,
		stepRef = stepRef,
		basePose = basePose,
		place = basePose.place,
	}
end

--- Deterministic field pose for a giver's field placement (collect/return quests that say the
--- machine stands on one of the giver's fields). Picks the character's lowest-id farmland and a
--- stable border pose so the marker and the physically placed vehicle always agree.
--- @param number|string character neighbour id
--- @return table|nil pose { x, y, z, rotationY, field }
local function resolveGiverFieldPlacement(character, runtime, fallbackPlaceType, context)
	local cacheKey = tostring(character or "")
	if runtime ~= nil and runtime.questGiverFieldPlacementCache ~= nil
		and runtime.questGiverFieldPlacementCache[cacheKey] ~= nil then
		local cached = runtime.questGiverFieldPlacementCache[cacheKey]
		local result = {}
		for key, value in pairs(cached) do
			result[key] = value
		end
		return result
	end

	local neighbour = nil
	if IANeighbours ~= nil and IANeighbours.neighbours ~= nil then
		for _, candidate in pairs(IANeighbours.neighbours) do
			if candidate ~= nil and tostring(candidate.id) == tostring(character) then
				neighbour = candidate
				break
			end
		end
	end
	local assignedFarmlands = {}
	for _, farmlandId in ipairs(neighbour ~= nil and neighbour.assignedFarmlands or {}) do
		local id = tonumber(farmlandId)
		if id ~= nil then
			assignedFarmlands[id] = true
		end
	end
	local farmlands = getContextFarmlands(context)
	local eligible = {}
	for _, farmland in ipairs(farmlands) do
		local candidateField = farmland ~= nil and (farmland.field or farmland) or nil
		if candidateField ~= nil then
			local fieldId = getFarmlandId(farmland, candidateField)
			-- Character fields come only from assignedFarmlands. Engine farm IDs are not used:
			-- NPC fields stay unowned (farm 0) and all NPCs share the sentinel farm 99.
			if assignedFarmlands[fieldId] == true
				and not isFieldScheduledOrActive(fieldId) then
				table.insert(eligible, farmland)
			end
		end
	end
	if #eligible == 0 then
		if fallbackPlaceType ~= nil and fallbackPlaceType ~= "" then
			local pose, reason = IAQuestPositionResolver:resolvePlaceType({
				selector = "placeType",
				placeType = fallbackPlaceType,
				excludeOccupied = true,
			}, {
				questRuntime = runtime,
				places = context ~= nil and context.places or nil,
			})
			if pose ~= nil then
				pose.fallbackPlaceType = fallbackPlaceType
				if runtime ~= nil then
					runtime.questGiverFieldPlacementCache = runtime.questGiverFieldPlacementCache or {}
					runtime.questGiverFieldPlacementCache[cacheKey] = pose
				end
				return pose
			end
			return nil, reason or "no free fallback place"
		end
		return nil
	end
	table.sort(eligible, function(a, b)
		return tostring(getFarmlandId(a, a.field or a) or "") < tostring(getFarmlandId(b, b.field or b) or "")
	end)
	local farmland = eligible[1]
	local field = farmland.field or farmland
	local candidate = nil
	if IAHelper_computeFieldBorderSpawnPose ~= nil then
		local x, z, yaw = IAHelper_computeFieldBorderSpawnPose(field, 0, 0)
		if x ~= nil and z ~= nil then
			candidate = { x = x, y = 0, z = z, rotationY = yaw }
		end
	end
	if candidate == nil then
		candidate = {
			x = tonumber(field.x) or 0,
			y = tonumber(field.y) or 0,
			z = tonumber(field.z) or 0,
			rotationY = tonumber(field.rotation) or 0,
		}
	end
	-- R17: the placement must be a STABLE ground pose. The old y=0 made
	-- IANeighbourVehicle:mech_teleportToPose() place the machine below the terrain (isNearTerrain
	-- false → absolute setTranslation at y=0), so it fell/flipped and its marker circled over the map.
	local poseX = tonumber(candidate.x) or 0
	local poseZ = tonumber(candidate.z) or 0
	local poseY = tonumber(candidate.y)
	if poseY == nil or poseY == 0 then
		if g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
			local okTerrain, terrainY = IAsafeCall("IAQuestPositionResolver.getTerrainHeight",
				getTerrainHeightAtWorldPos, g_terrainNode, poseX, 0, poseZ)
			if okTerrain and terrainY ~= nil then
				poseY = terrainY + 0.2
			end
		end
	end
	local poseYaw = normalizeYaw(candidate.rotationY or 0)
	local pose = {
		x = poseX,
		y = poseY,
		z = poseZ,
		rotationY = poseYaw,
		-- both keys so callers using either convention (mech_teleportToPose reads .rotation) agree
		rotation = poseYaw,
		field = field,
	}
	if runtime ~= nil then
		runtime.questGiverFieldPlacementCache = runtime.questGiverFieldPlacementCache or {}
		runtime.questGiverFieldPlacementCache[cacheKey] = pose
	end
	return pose
end

function IAQuestPositionResolver:resolveNeighbourVehicle(position, context)
	local character = position.character or position.characterNumber or position.neighbourId
	local vehicleType = position.vehicleType
	local attachmentCategory = position.attachmentCategory or position.category
	if character == nil then
		return nil, "neighbourVehicle selector missing character"
	end
	-- R17: the "get the tractor" marker must sit on the machine the quest really hand over.
	-- Resolution order: (1) the unit this step already provisioned, (2) a unit this run reserved for
	-- the same selector, (3) a free/usable unit (the deterministic one provisioning picks), and only
	-- then (4) any matching unit (in-use ones are released by provisioning).
	local runtime = context ~= nil and context.questRuntime or nil
	local stepId = context ~= nil and context.questStepId or nil
	local neighbour, ia = nil, nil
	if runtime ~= nil and stepId ~= nil and runtime.questProvisionedVehicles ~= nil then
		local record = runtime.questProvisionedVehicles[stepId]
		if record ~= nil and record.vehicle ~= nil and record.iaVehicle ~= nil then
			ia = record.iaVehicle
			neighbour = record.neighbour
		end
	end
	local function matchesSelector(unit)
		if unit == nil then
			return false
		end
		local vType = unit.type ~= nil and IAHelper_lowerString(unit.type) or ""
		local vCat = unit.category ~= nil and IAHelper_lowerString(unit.category) or ""
		local wantType = vehicleType ~= nil and vehicleType ~= "" and IAHelper_lowerString(vehicleType) or nil
		local wantCat = attachmentCategory ~= nil and attachmentCategory ~= "" and IAHelper_lowerString(attachmentCategory) or nil
		if wantType == nil and wantCat == nil then
			return true
		end
		return vehicleTypeMatches(vType, wantType) and (wantCat == nil or vCat == wantCat)
	end
	if ia == nil and runtime ~= nil and runtime.questReservedVehicles ~= nil then
		for _, reserved in ipairs(runtime.questReservedVehicles) do
			if reserved ~= nil and reserved.vehicle ~= nil and matchesSelector(reserved) then
				ia = reserved
				neighbour = reserved.neighbour
				break
			end
		end
	end
	if ia == nil and type(IAQuestPositionResolver.findNeighbourVehicleCandidates) == "function" then
		for _, candidate in ipairs(IAQuestPositionResolver.findNeighbourVehicleCandidates(character, vehicleType, attachmentCategory)) do
			local unit = candidate.ia
			if unit ~= nil and unit.vehicle ~= nil
				and IAQuestPositionResolver.isVehicleFreeForQuest(unit) then
				neighbour, ia = candidate.neighbour, unit
				break
			end
		end
	end
	if ia == nil then
		neighbour, ia = IAQuestPositionResolver.findNeighbourVehicle(character, vehicleType, attachmentCategory, false)
	end
	if ia == nil then
		return nil, "no vehicle matched for character " .. tostring(character)
	end

	-- `placement=field`: the story places the machine on one of the giver's fields ("he detached
	-- there, urgent appointment"). The marker and the provisioned vehicle must agree, so resolve
	-- the SAME deterministic field pose the provisioning layer teleports the vehicle to.
	local placement = position ~= nil and position.placement or nil
	if placement ~= nil and string.lower(tostring(placement)) == "field" then
		local fieldPose = resolveGiverFieldPlacement(character, runtime,
			position.fallbackPlaceType or "dirt_road", context)
		if fieldPose == nil then
			return nil, "character " .. tostring(character) .. " has no field for vehicle placement"
		end
		fieldPose.rotationX = 0
		fieldPose.rotationZ = 0
		fieldPose.selector = "neighbourVehicle"
		fieldPose.placement = "field"
		fieldPose.vehicle = ia.vehicle
		fieldPose.iaVehicle = ia
		fieldPose.neighbour = neighbour
		return fieldPose
	end

	local x, y, z, ry = ia.positionX or 0, ia.positionY or 0, ia.positionZ or 0, ia.rotation or 0
	if ia.vehicle ~= nil and ia.vehicle.rootNode ~= nil then
		local ok, wx, wy, wz = IAsafeCall("IAQuestPositionResolver.getVehiclePosition",
			getWorldTranslation, ia.vehicle.rootNode)
		if ok and wx ~= nil then
			x, y, z = wx, wy, wz
			local okR, _, ryWorld = IAsafeCall("IAQuestPositionResolver.getVehicleRotation",
				getWorldRotation, ia.vehicle.rootNode)
			if okR and ryWorld ~= nil then
				ry = ryWorld
			end
		end
	end
	return {
		x = tonumber(x) or 0,
		y = tonumber(y) or 0,
		z = tonumber(z) or 0,
		rotationX = 0,
		rotationY = normalizeYaw(ry),
		rotationZ = 0,
		selector = "neighbourVehicle",
		vehicle = ia.vehicle,
		iaVehicle = ia,
		neighbour = neighbour,
	}
end

-- ===========================================================================
-- R24 M7 — `forest` selector: thin adapter over `IAForestPlaces`
-- ===========================================================================
-- The scan itself (50 m cell grid, tree density via `overlapBox(..., CollisionFlag.TREE)`, water /
-- border / slope filters, deterministic ordering, per-session cache, statistics, and the "find a
-- usable spot inside the forest" search) lives in `lib/world/IAForestPlaces.lua`: per
-- docs/architecture.md §1 a world/places concern, not a quest concern. The tree source, the F2
-- diagnosis and every filter rule are documented there.
--
-- This file keeps only the quest-facing adapter:
--   * `resolveForest(position, context)` — pick the `<index>`-th chunk (1-based, wrap-around), ask
--     `IAForestPlaces.findSpot` for a concrete pose, apply `<rotationY>`, return the pose fields the
--     quest system expects (same shape as before the move).
--   * the `FOREST_*` values and `scanForestChunks` / `getForestChunks` / `describeForestScan` /
--     `invalidateForestCache` below — DEPRECATED compatibility aliases that forward to
--     `IAForestPlaces`, kept so `iaForestCheck`, the R24 forest tests and `lukas_reforestation`
--     keep working unchanged. Do NOT add new forest logic here; extend `IAForestPlaces` instead.
--
--- @deprecated Compatibility aliases. The authoritative values live in `IAForestPlaces` (sourced
--- before this file, see IANeighbours.lua); they are mirrored here at load time only.
IAQuestPositionResolver.FOREST_CELL_SIZE_M = IAForestPlaces ~= nil and IAForestPlaces.CELL_SIZE_M or 50
IAQuestPositionResolver.FOREST_MIN_TREES = IAForestPlaces ~= nil and IAForestPlaces.MIN_TREES or 30
IAQuestPositionResolver.FOREST_QUERY_HALF_HEIGHT_M = IAForestPlaces ~= nil and IAForestPlaces.QUERY_HALF_HEIGHT_M or 6
IAQuestPositionResolver.FOREST_QUERY_HEIGHT_OFFSET_M = IAForestPlaces ~= nil and IAForestPlaces.QUERY_HEIGHT_OFFSET_M or 2
IAQuestPositionResolver.FOREST_WATER_TOLERANCE_M = IAForestPlaces ~= nil and IAForestPlaces.WATER_TOLERANCE_M or 0.5
IAQuestPositionResolver.FOREST_MIN_BORDER_DISTANCE_M = IAForestPlaces ~= nil and IAForestPlaces.MIN_BORDER_DISTANCE_M or 150
IAQuestPositionResolver.FOREST_MAX_HEIGHT_DELTA_M = IAForestPlaces ~= nil and IAForestPlaces.MAX_HEIGHT_DELTA_M or 3
IAQuestPositionResolver.FOREST_FALLBACK_TOP_N = IAForestPlaces ~= nil and IAForestPlaces.FALLBACK_TOP_N or 5
IAQuestPositionResolver.FOREST_FALLBACK_MIN_TREES = IAForestPlaces ~= nil and IAForestPlaces.FALLBACK_MIN_TREES or 10

--- @deprecated Compatibility alias for `IAForestPlaces.getChunks({ ..., refresh = true })`.
--- Kept for `iaForestCheck` and the R24 forest tests; always scans (never serves the cache), like
--- the original scanForestChunks.
--- @param table|nil options { minTrees, cellSize, maxChunks, minBorderDistanceM, maxSlopeDeg }
--- @return table|nil chunks
--- @return string|nil reason
--- @return table|nil stats
function IAQuestPositionResolver.scanForestChunks(options)
	if IAForestPlaces == nil or type(IAForestPlaces.getChunks) ~= "function" then
		return nil, "IAForestPlaces unavailable", nil
	end
	local merged = {}
	if type(options) == "table" then
		for key, value in pairs(options) do
			merged[key] = value
		end
	end
	merged.refresh = true
	local chunks, statsOrReason = IAForestPlaces.getChunks(merged)
	if chunks == nil then
		return nil, statsOrReason, nil
	end
	return chunks, nil, statsOrReason
end

--- @deprecated Compatibility alias for `IAForestPlaces.getChunks()` (same caching, same stats).
--- @param boolean|nil forceRescan
--- @param table|nil options see IAForestPlaces.getChunks
--- @return table|nil chunks
--- @return string|nil reason
--- @return table|nil stats
function IAQuestPositionResolver.getForestChunks(forceRescan, options)
	if IAForestPlaces == nil or type(IAForestPlaces.getChunks) ~= "function" then
		return nil, "IAForestPlaces unavailable", nil
	end
	local merged = {}
	if type(options) == "table" then
		for key, value in pairs(options) do
			merged[key] = value
		end
	end
	if forceRescan == true then
		merged.refresh = true
	end
	local chunks, statsOrReason = IAForestPlaces.getChunks(merged)
	if chunks == nil then
		return nil, statsOrReason, nil
	end
	return chunks, nil, statsOrReason
end

--- @deprecated Compatibility alias: drops the cached scan in `IAForestPlaces._scanCache`.
function IAQuestPositionResolver.invalidateForestCache()
	if IAForestPlaces ~= nil and type(IAForestPlaces.invalidateCache) == "function" then
		IAForestPlaces.invalidateCache()
	end
	IAQuestPositionResolver._forestScanCache = nil
end

--- `forest` selector: a concrete, usable pose inside a forest chunk (thin adapter).
---
--- Chunk selection is unchanged: `<index>`N`</index>` picks the N-th chunk of the deterministic
--- ordering (default 1 = the densest; 1-based, wraps around) and `<rotationY>` sets the heading.
--- The pose itself comes from `IAForestPlaces.findSpot`, i.e. the flattest spot of the chunk that
--- really stands among trees — not merely the cell centre (which stays the documented fallback when
--- no sub-point qualifies).
---
--- Fails soft (nil + reason, logged once) only when the map has no tree query at all or no tree.
--- Never leaves a step without a target on a mapped, tree-carrying map: when no cell reaches
--- MIN_TREES the scan degrades to the densest cells (F2) and the pose says so via
--- `aboveThreshold = false` + `fallback = "densest"` / `"densest-weak"`.
function IAQuestPositionResolver:resolveForest(position, context)
	if IAForestPlaces == nil then
		local message = "forest selector unavailable: IAForestPlaces not loaded"
		warnOnce("IAQuestPositionResolver:resolveForest()", "forest:noplaces", message)
		return nil, message
	end
	local chunks, statsOrReason = IAForestPlaces.getChunks()
	if chunks == nil then
		local message = "forest selector unavailable: " .. tostring(statsOrReason)
		warnOnce("IAQuestPositionResolver:resolveForest()", "forest:" .. tostring(statsOrReason), message)
		return nil, message
	end
	if #chunks == 0 then
		local message = "forest selector: no chunk with at least "
			.. tostring(IAQuestPositionResolver.FOREST_MIN_TREES) .. " trees found on this map"
		warnOnce("IAQuestPositionResolver:resolveForest()", "forest:empty", message)
		return nil, message
	end
	local index = math.max(1, math.floor(tonumber(position ~= nil and position.index or nil) or 1))
	local chunk = chunks[((index - 1) % #chunks) + 1]
	local yaw = normalizeYaw(position ~= nil and position.rotationY or 0)
	local spot, info = IAForestPlaces.findSpot(chunk)
	local x, y, z = chunk.x, chunk.y, chunk.z
	local slopeHeightDelta = chunk.slopeHeightDelta
	local borderDistance = chunk.borderDistance
	local spotFallback = "centre"
	if spot ~= nil then
		x, y, z = spot.x, spot.y, spot.z
		slopeHeightDelta = spot.slopeHeightDelta
		borderDistance = spot.borderDistance
		spotFallback = info ~= nil and info.fallback or "none"
	else
		-- findSpot only fails when the chunk has no terrain at all; the cell centre (the pose the
		-- pre-refactor selector returned) still keeps the step playable.
		local message = "forest spot search found no pose in the chunk at ("
			.. string.format("%.0f", tonumber(chunk.x) or 0) .. ", "
			.. string.format("%.0f", tonumber(chunk.z) or 0) .. "): " .. tostring(info)
		warnOnce("IAQuestPositionResolver:resolveForest()", "forest:nospot", message)
	end
	return {
		x = x,
		y = y,
		z = z,
		rotationX = 0,
		rotationY = yaw,
		rotationZ = 0,
		-- both keys so callers using either convention agree
		rotation = yaw,
		selector = "forest",
		-- the chunk's density (what "forest" was measured with)
		treeCount = chunk.treeCount,
		-- true = the user's definition holds (>= MIN_TREES in the cell), false = the documented
		-- densest-cell degradation was used. `fallback` names the rule ("none"/"densest"/"densest-weak").
		requiredTreeCount = IAQuestPositionResolver.FOREST_MIN_TREES,
		aboveThreshold = chunk.aboveThreshold ~= false,
		fallback = chunk.fallback or "none",
		cellSize = chunk.cellSize,
		cellMinX = chunk.minX,
		cellMinZ = chunk.minZ,
		-- where inside the chunk the pose came from (new in the IAForestPlaces refactor)
		localTreeCount = spot ~= nil and spot.localTreeCount or chunk.treeCount,
		slopeHeightDelta = slopeHeightDelta,
		borderDistance = borderDistance,
		spotFallback = spotFallback,
		onCellCentre = spot == nil or spot.onCellCentre == true,
	}
end

--- @deprecated Compatibility alias for `IAForestPlaces.describeScan(stats)` (one-line verdict with
--- threshold, border/slope rejections, cells, trees, mean/max and fallback rule).
--- @param table|nil stats second return value of IAQuestPositionResolver.getForestChunks
--- @return string
function IAQuestPositionResolver.describeForestScan(stats)
	if IAForestPlaces ~= nil and type(IAForestPlaces.describeScan) == "function" then
		return IAForestPlaces.describeScan(stats)
	end
	if type(stats) ~= "table" then
		return "threshold=? met=? fallback=?"
	end
	return "threshold=" .. tostring(stats.minTrees or IAQuestPositionResolver.FOREST_MIN_TREES)
		.. " met=" .. (stats.thresholdMet == true and "yes" or "no")
		.. " fallback=" .. tostring(stats.fallback or "none")
end

-- Public exposure for the provisioning layer and the test framework.
IAQuestPositionResolver.resolveGiverFieldPlacement = resolveGiverFieldPlacement
IAQuestPositionResolver.resolveSiloScopeCharacter = resolveSiloScopeCharacter
IAQuestPositionResolver.buildSiloDisplayName = buildSiloDisplayName

return IAQuestPositionResolver
