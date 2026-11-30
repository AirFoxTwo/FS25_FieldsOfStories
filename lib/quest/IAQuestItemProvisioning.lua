--
-- FS25 - InteractiveNeighbours - Quest Item Provisioning
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 10.10.2026
-- @Version: 1.0.0.0
-- Gameplay wiring for spawn_item / pickup_item / deliver_item steps.
--
-- Mirrors IAQuestVehicleProvisioning: this module owns the engine-facing item spawning/cleanup,
-- while the step handlers only report what it publishes on the context:
--   spawn_item   -> context.spawnedItem
--   pickup_item  -> context.itemPickedUp
--   deliver_item -> context.itemDelivered
--
-- Items are spawned as pallet vehicles via VehicleLoadingData (same path the game's PalletSpawner
-- uses) and filled with the step's <fillType>. A <palletFilename> that cannot hold that fill type
-- (e.g. the base-game cerealsPallet, which is the pallet of the CEREAL product) is replaced by a
-- pallet that can (the fill type's registered pallet, else the bulk pallet for bulk goods) and the
-- mismatch is logged via IAprintDebug; the engine itself only `return 0`s such a fill, which is how
-- "empty pallets" used to appear without any log line at all. Detection is position based (the mod
-- has no deeper item-tracking API):
--   picked up  -> the player arrived at the items (reaching the pallets is enough; the following
--                 deliver_item step still requires the goods at the delivery point), or every item
--                 left its spawn spot (loaded onto a trailer / carried away)
--   delivered  -> every item reached the deliver_item <deliveryPoint> (or was sold/removed)
--
-- pickup_item / deliver_item carry no <position> of their own, so this module also answers where the
-- player has to drive for them (getStepTargetPose) and the manager puts its map marker there.
--
-- Items are laid out in <itemColumns> lanes (SPAWN_COLUMNS, default 2) along the step's heading;
-- lanes and rows straddle the group base. For a resolved place with debug-box dimensions the group
-- base is centred on the real rectangle of that place (and clamped so no item crosses its edges);
-- other resolved positions stay at their origin. A quest with several spawn_item steps puts their
-- groups into one laterally aligned row inside that box (see _resolveSpawnPoses). Place-type spawn
-- targets are constrained by the position resolver to non-character-sized areas.
--
-- The PICKUP_ARRIVAL_DISTANCE_M / DELIVERY_DISTANCE_M defaults can be overridden per step with
-- <goalDistanceThreshold>N</goalDistanceThreshold>.

IAQuestItemProvisioning = {}
IAQuestItemProvisioning._mt = Class(IAQuestItemProvisioning)

--- An item counts as picked up once it has moved at least this far from its spawn spot (m).
IAQuestItemProvisioning.PICKUP_DISTANCE_M = 4
--- Reaching the items within this distance already fulfils the pickup step (m), so the player gets
--- handed the deliver objective at the pallets.
IAQuestItemProvisioning.PICKUP_ARRIVAL_DISTANCE_M = 15
--- An item counts as delivered when it is at most this far from the delivery point (m).
IAQuestItemProvisioning.DELIVERY_DISTANCE_M = 12
--- A quest item's 3D grab marker is only shown while the player is on foot and within this
--- distance of the item (m).
IAQuestItemProvisioning.MARKER_SHOW_DISTANCE_M = 15
--- Spacing between item rows along the step's heading (m). Bulk pallets are ~0.9 m long, so three
--- rows (6 items in 2 lanes) still fit into the 6 m box of a vehicle-sized place.
IAQuestItemProvisioning.SPAWN_PITCH_M = 2.5
--- Row pitch for loose logs: a log is <logLength> long, so rows must be at least one log
--- length apart plus a small gap, otherwise the trunks interpenetrate and physics ejects them.
IAQuestItemProvisioning.SPAWN_LOG_PITCH_MARGIN_M = 1
--- Lateral spacing between item columns (m); pallets are ~1.3 m wide, so two lanes keep them apart
--- without spreading the group beyond the ~3 m width of a place.
IAQuestItemProvisioning.SPAWN_LANE_PITCH_M = 1.5
--- Default number of item columns (lanes); several lanes keep the pallets inside a place area.
--- Overridable per step with <itemColumns>N</itemColumns>.
IAQuestItemProvisioning.SPAWN_COLUMNS = 2
--- Lateral pitch (m) between the spawn groups of different spawn_item steps of the same quest.
--- Deterministic per step (spawnSlot, defaulting to the step's index among the quest's spawn_item
--- steps) and overridable per step via <spawnSlot>/<spawnOffsetX>/<spawnOffsetZ>.
IAQuestItemProvisioning.SPAWN_SLOT_PITCH_M = 6
--- Minimum centre distance (m) between two group slots of the same quest. Closer slots read as one
--- offset pile in game (run #123/#124: 2.377 m apart, min 3 m) and the playthrough tests assert it.
IAQuestItemProvisioning.SPAWN_SLOT_MIN_PAIR_M = 3
--- Safety margin (m) kept between a spawned item's footprint and the place area edge. Combined with
--- the item footprint half extents (computeSpawnItemFootprint) before a group centre is clamped
--- into a sized place area (clampSpawnGroupBaseLocal).
IAQuestItemProvisioning.SPAWN_AREA_EDGE_MARGIN_M = 0.3
--- Default half extents (m) of one pallet-like quest item along / across the step's heading. Added
--- on top of the row/lane half extents when a group is clamped into a sized place area.
IAQuestItemProvisioning.SPAWN_ITEM_FORWARD_HALF_M = 0.5
IAQuestItemProvisioning.SPAWN_ITEM_SIDE_HALF_M = 0.75
--- Half width (m) across the heading for loose logs; their length along the heading is <logLength>/2.
IAQuestItemProvisioning.SPAWN_LOG_SIDE_HALF_M = 0.6
--- Minimum XZ distance (m) a new spawn group must keep to every already spawned quest item. Groups
--- that would collide are shifted to the next free slot (bounded retry).
IAQuestItemProvisioning.MIN_SPAWN_GROUP_DISTANCE_M = 3.5
--- Maximum extra slots tried by the minimum-distance safety net before the original pose is kept.
IAQuestItemProvisioning.MAX_SPAWN_SLOT_SHIFT = 8
--- Guard against a spawn loop when the item xml persistently fails to load.
IAQuestItemProvisioning.MAX_SPAWN_ATTEMPTS = 3
--- Real seconds between pose-resolution retries while a spawn step has no usable place. The quest
--- manager provisions every frame; without this gate a step whose place is only transiently
--- blocked/occupied re-ran the whole place ladder every frame.
IAQuestItemProvisioning.POSE_RETRY_SEC = 2
--- Real seconds after which an in-flight item spawn is considered stuck (no load callback) and
--- re-armed for a bounded retry instead of waiting forever.
IAQuestItemProvisioning.SPAWN_TIMEOUT_SEC = 30
--- Real seconds after a savegame reload during which the saved item uniqueIds are re-linked to the
--- live engine objects. Bounded because map vehicles may still be loading right after the load; once
--- it elapsed an item that still cannot be resolved counts as gone and is spawned fresh.
IAQuestItemProvisioning.RELINK_TIMEOUT_SEC = 30
--- Radius around the saved spawn pose in which an object with the same config file is accepted as the
--- saved item when its uniqueId no longer resolves (the goods are still there, only the association
--- was lost). Small enough not to grab a neighbour's pallet on the same shop slot.
IAQuestItemProvisioning.RELINK_POSE_RADIUS_M = 6
--- Fallback pallet for bulk fill types (wheat/barley/... which have no registered pallet).
--- Capacity 2000 L, fillTypeCategories="BULK" — the same pallet the game's lost-cargo missions use.
IAQuestItemProvisioning.BULK_PALLET_FILENAME = "$data/objects/pallets/fillablePallet/fillablePallet.xml"
--- Generic convex collision skins for itemType="prop" (mod-relative). Each skin i3d contains one
--- convex, dynamic collision shape; the prop's visuals are linked under it at spawn time. Skins are
--- made by copying a base-game bale i3d (+ its .i3d.shapes) and removing the attacher trigger and
--- the visual child shapes, so only the convex collision shape remains.
IAQuestItemProvisioning.PROP_SKINS = {
	box22 = {
		filename = "data/collisionSkins/squarebale220.i3d",
		anchorY = -0.45,
	},
	box12 = {
		filename = "data/collisionSkins/squarebale120.i3d",
		-- Half the 0.35 m bale height: anchors the prop visuals to the bottom of the collision box.
		anchorY = -0.175,
	},
}
--- Default mass (kg) forced on spawned prop items; below HandToolHands.MAXIMUM_PICKUP_MASS.
IAQuestItemProvisioning.PROP_DEFAULT_MASS_KG = 5
--- Angular/linear damping forced on physics objects when the step authors <mass>; stops the
--- object from free-rolling so a strapped document/parcel/canister rests like a pallet.
IAQuestItemProvisioning.PHYSICS_OBJECT_ANGULAR_DAMPING = 1.0
IAQuestItemProvisioning.PHYSICS_OBJECT_LINEAR_DAMPING = 0.3
--- Vertical offset (m) for itemType="visual" assets so the small visual rests on the ground.
IAQuestItemProvisioning.VISUAL_GROUND_OFFSET_M = 0.05
--- Grab-marker height (m) above a visual item's origin when the step sets no <markerHeight>.
IAQuestItemProvisioning.VISUAL_MARKER_HEIGHT_M = 0.4
--- Default tree type for itemType="log" when the step does not set <treeType>. A conifer with a
--- straight, fully-grown trunk (the same default the base game's gsTreePlant uses).
IAQuestItemProvisioning.LOG_DEFAULT_TREE_TYPE = "lodgepolePine"
--- Default log length (m) for itemType="log". Overridable per step with <logLength>N</logLength>.
IAQuestItemProvisioning.LOG_DEFAULT_LENGTH_M = 8
--- Placeables spawned for a quest that carry <despawnAfterMinutes>N</despawnAfterMinutes> are kept
--- after the quest ends and removed once N real minutes have elapsed. Pending entries survive the
--- runtime reset (module-level), so the despawn still runs after the quest record is gone.
IAQuestItemProvisioning._pendingPlaceableDespawns = {}

local function debug(message)
	IAprintDebug("IAQuestItemProvisioning", message, nil, nil, nil)
end

local function getWallClockSec()
	if IANeighbours ~= nil then
		return IANeighbours._wallClockSec or 0
	end
	return 0
end

local function getPlayerFarmId()
	if g_localPlayer ~= nil and g_localPlayer.farmId ~= nil then
		return g_localPlayer.farmId
	end
	if g_currentMission ~= nil and type(g_currentMission.getFarmId) == "function" then
		local ok, farmId = IAsafeCall("IAQuestItemProvisioning.getCurrentFarmId",
			g_currentMission.getFarmId, g_currentMission)
		if ok and farmId ~= nil then
			return farmId
		end
	end
	return 0
end

--- World XZ pose of a spawned item (vehicle / bale / physics object / split-shape log), or nil when
--- it no longer exists (sold/deleted). Vehicles expose .rootNode, physics objects (bales, props)
--- expose .nodeId, and loose logs are stored as their raw split-shape node id (a plain number).
local function getItemWorldPose(item)
	if item == nil then
		return nil
	end
	if type(item) == "number" then
		if entityExists ~= nil and not entityExists(item) then
			return nil
		end
		if getWorldTranslation ~= nil then
			local ok, x, y, z = IAsafeCall("IAQuestItemProvisioning.getItemPosition",
				getWorldTranslation, item)
			if ok and x ~= nil then
				return { x = x, y = y or 0, z = z }
			end
		end
		return nil
	end
	if item.isDeleted == true then
		return nil
	end
	if item.position ~= nil and item.position.x ~= nil and item.position.z ~= nil then
		return item.position
	end
	local node = item.rootNode or item.nodeId
	if node == nil or (entityExists ~= nil and not entityExists(node)) then
		return nil
	end
	if getWorldTranslation ~= nil then
		local ok, x, y, z = IAsafeCall("IAQuestItemProvisioning.getNodePosition",
			getWorldTranslation, node)
		if ok and x ~= nil then
			return { x = x, y = y or 0, z = z }
		end
	end
	return nil
end

local function distanceXZ(a, b)
	if a == nil or b == nil then
		return nil
	end
	local dx = (a.x or 0) - (b.x or 0)
	local dz = (a.z or 0) - (b.z or 0)
	return math.sqrt(dx * dx + dz * dz)
end

--- Live engine vehicle of a provisioned item whose uniqueId survived a savegame reload (nil when the
--- object is gone — sold/deleted — or when the item family is not saved as a vehicle, e.g. props).
local function resolveSavedItem(uniqueId)
	if uniqueId == nil or g_currentMission == nil or g_currentMission.vehicleSystem == nil then
		return nil
	end
	local byId = g_currentMission.vehicleSystem.vehicleByUniqueId
	if byId == nil then
		return nil
	end
	local numericId = tonumber(uniqueId)
	local item = (numericId ~= nil and byId[numericId]) or byId[uniqueId] or byId[tostring(uniqueId)] or nil
	if item == nil or item.isDeleted == true then
		return nil
	end
	return item
end

--- Last-resort re-link: the same config file, still standing where it was spawned (a picked-up pallet
--- is attached to a vehicle or has moved, so that is covered by its uniqueId). Guards against a
--- uniqueId that does not resolve after the reload while the object itself is still there.
local function resolveSavedItemByPose(entry, claimed)
	if entry == nil or entry.spawnPose == nil or entry.file == nil then
		return nil
	end
	if g_currentMission == nil or g_currentMission.vehicleSystem == nil then
		return nil
	end
	local vehicles = g_currentMission.vehicleSystem.vehicles
	if vehicles == nil then
		return nil
	end
	local wanted = string.lower(tostring(entry.file))
	local best = nil
	local bestDist = IAQuestItemProvisioning.RELINK_POSE_RADIUS_M
	for _, vehicle in pairs(vehicles) do
		if vehicle ~= nil and vehicle.isDeleted ~= true
			and (claimed == nil or claimed[vehicle] ~= true)
			and vehicle.configFileName ~= nil
			and string.lower(tostring(vehicle.configFileName)) == wanted then
			local pose = getItemWorldPose(vehicle)
			local dist = pose ~= nil and distanceXZ(pose, entry.spawnPose) or nil
			if dist ~= nil and dist <= bestDist then
				best = vehicle
				bestDist = dist
			end
		end
	end
	return best
end

--- Resolve a step-provided filename; "$data/..." paths are passed through, others are mod-relative.
local function resolveItemFilename(path)
	if path == nil or path == "" then
		return nil
	end
	if string.sub(path, 1, 1) == "$" then
		return path
	end
	-- Already absolute / already resolved: keep it (avoids double-prefixing the mod directory).
	if string.find(path, ":", 1, true) ~= nil or string.sub(path, 1, 1) == "/" or string.sub(path, 1, 1) == "\\" then
		return path
	end
	if IANeighbours ~= nil and IANeighbours.dir ~= nil and Utils ~= nil then
		return Utils.getFilename(path, IANeighbours.dir)
	end
	return path
end

--- Fill-type registrations use base-game paths relative to the game data root, not the mod root.
local function resolveFillTypePalletFilename(path)
	if path == nil or path == "" then
		return nil
	end
	local normalizedPath = string.gsub(path, "\\", "/")
	local lowerPath = string.lower(normalizedPath)
	if string.sub(lowerPath, 1, 5) == "data/" then
		return "$data/" .. string.sub(normalizedPath, 6)
	elseif string.sub(lowerPath, 1, 6) == "datas/" then
		return "$dataS/" .. string.sub(normalizedPath, 7)
	end
	return resolveItemFilename(path)
end

--- Resolve "$data/..." mounts to the canonical game path used by file and store-item lookups.
local function resolveDataPath(path)
	if path == nil or path == "" then
		return nil
	end
	if string.sub(path, 1, 1) == "$" and Utils ~= nil and type(Utils.getFilename) == "function" then
		local baseDirectory = nil
		if type(getAppBaseDirectory) == "function" then
			baseDirectory = getAppBaseDirectory()
		end
		return Utils.getFilename(path, baseDirectory)
	end
	return path
end

local function normalizeStoreXmlPath(path)
	return (string.lower(tostring(path or "")):gsub("\\", "/"))
end

--- Find a base-game store item by its `$data/...` path when the mounted and registered path spellings differ.
local function findMountedDataStoreItem(storeManager, filename)
	if storeManager == nil or type(storeManager.items) ~= "table"
		or type(filename) ~= "string" or string.sub(filename, 1, 6) ~= "$data/" then
		return nil
	end
	local relativePath = normalizeStoreXmlPath(string.sub(filename, 7))
	local dataPath = "data/" .. relativePath
	local suffix = "/" .. dataPath
	local matches = {}
	for _, item in pairs(storeManager.items) do
		if type(item) == "table" and item.isMod ~= true then
			local itemPath = normalizeStoreXmlPath(item.xmlFilenameLower or item.xmlFilename)
			if itemPath == "$data/" .. relativePath or itemPath == dataPath
				or (#itemPath >= #suffix and string.sub(itemPath, -#suffix) == suffix) then
				table.insert(matches, item)
			end
		end
	end
	if #matches == 1 then
		return matches[1]
	end
	if #matches > 1 then
		debug(string.format("ambiguous base-game store item lookup filename=%s matches=%d",
			tostring(filename), #matches))
	end
	return nil
end

--- True when the fill type belongs to the BULK category (grains/bulk goods carried in pallets).
local function isBulkFillType(fillTypeIndex)
	if fillTypeIndex == nil or g_fillTypeManager == nil or type(g_fillTypeManager.getFillTypesByCategoryNames) ~= "function" then
		return false
	end
	local ok, list = IAsafeCall("IAQuestItemProvisioning.getBulkFillTypes",
		g_fillTypeManager.getFillTypesByCategoryNames, g_fillTypeManager, "BULK", nil)
	if not ok or list == nil then
		return false
	end
	for _, id in ipairs(list) do
		if id == fillTypeIndex then
			return true
		end
	end
	return false
end

--- Diagnostics name for a fill type index ("WHEAT", "CEREAL", …); nil-safe.
local function fillTypeNameFor(fillTypeIndex)
	if fillTypeIndex == nil or g_fillTypeManager == nil then
		return nil
	end
	local byIndex = g_fillTypeManager.indexToFillType
	local desc = byIndex ~= nil and byIndex[fillTypeIndex] or nil
	if desc ~= nil and desc.name ~= nil then
		return tostring(desc.name)
	end
	if type(g_fillTypeManager.getFillTypeByIndex) == "function" then
		local ok, value = IAsafeCall("IAQuestItemProvisioning.getFillTypeByIndex",
			g_fillTypeManager.getFillTypeByIndex, g_fillTypeManager, fillTypeIndex)
		if ok and value ~= nil and value.name ~= nil then
			return tostring(value.name)
		end
	end
	return nil
end

--- Cached per-pallet-xml fill type support sets (key: resolved pallet xml path, value: set of fill
--- type indices, or `false` when the xml could not be inspected).
local palletFillTypeSupportCache = {}

--- Fill types a pallet xml declares as supported, read exactly the way the engine's FillUnit spec
--- reads them (FillUnit.lua `loadFillUnit`): `<fillUnit fillTypes="WHEAT …">` holds concrete fill
--- type names, `<fillUnit fillTypeCategories="BULK …">` holds fill type category names, and the
--- two are resolved through g_fillTypeManager. This is the authoring contract documented on
--- <fillType> in quests.xsd ("The spawned pallet must support it").
--- @param string path resolved pallet xml path
--- @return table|nil set of supported fill type indices (nil when the xml cannot be inspected)
local function readPalletSupportedFillTypes(path)
	if path == nil or g_fillTypeManager == nil
		or type(loadXMLFile) ~= "function" or type(getXMLString) ~= "function" then
		return nil
	end
	local okLoad, xmlFile = IAsafeCall("IAQuestItemProvisioning.loadPalletFillTypesXML",
		loadXMLFile, "IAQuestPalletFillTypes", path)
	if not okLoad or xmlFile == nil or xmlFile == 0 then
		return nil
	end
	local supported = {}
	local found = false
	local function addList(list)
		if type(list) ~= "table" then
			return
		end
		for _, id in ipairs(list) do
			if id ~= nil then
				supported[id] = true
			end
		end
	end
	-- Pallets carry one configuration with one fill unit; the extra indices keep a modded pallet
	-- with several units working without another code path.
	for configIndex = 0, 1 do
		for unitIndex = 0, 3 do
			local key = string.format(
				"vehicle.fillUnit.fillUnitConfigurations.fillUnitConfiguration(%d).fillUnits.fillUnit(%d)",
				configIndex, unitIndex)
			local names = getXMLString(xmlFile, key .. "#fillTypes")
			local categories = getXMLString(xmlFile, key .. "#fillTypeCategories")
			if names ~= nil or categories ~= nil then
				found = true
				if names ~= nil and type(g_fillTypeManager.getFillTypesByNames) == "function" then
					local okNames, list = IAsafeCall("IAQuestItemProvisioning.getFillTypesByNames",
						g_fillTypeManager.getFillTypesByNames, g_fillTypeManager, names, nil)
					if okNames then
						addList(list)
					end
				end
				if categories ~= nil and type(g_fillTypeManager.getFillTypesByCategoryNames) == "function" then
					local okCategories, list = IAsafeCall("IAQuestItemProvisioning.getFillTypesByCategoryNames",
						g_fillTypeManager.getFillTypesByCategoryNames, g_fillTypeManager, categories, nil)
					if okCategories then
						addList(list)
					end
				end
			end
		end
	end
	if type(delete) == "function" then
		IAsafeCall("IAQuestItemProvisioning.deletePalletFillTypesXML", delete, xmlFile)
	end
	if not found then
		return nil
	end
	return supported
end

--- True/false when the pallet xml can be inspected, nil when it cannot (unknown, never a mismatch).
--- @param string path resolved pallet xml path
--- @param number fillTypeIndex
--- @return boolean|nil
local function palletXmlSupportsFillType(path, fillTypeIndex)
	if path == nil or fillTypeIndex == nil then
		return nil
	end
	local cached = palletFillTypeSupportCache[path]
	if cached == nil then
		cached = readPalletSupportedFillTypes(path) or false
		palletFillTypeSupportCache[path] = cached
	end
	if cached == false then
		return nil
	end
	return cached[fillTypeIndex] == true
end

--- Level of a fill unit in litres (nil when the API is missing); used to prove a fill really landed.
local function itemFillLevel(item, fillUnitIndex)
	if item == nil then
		return nil
	end
	if type(item.getFillUnitFillLevel) == "function" then
		local ok, value = IAsafeCall("IAQuestItemProvisioning.getFillUnitFillLevel",
			item.getFillUnitFillLevel, item, fillUnitIndex)
		if ok and type(value) == "number" then
			return value
		end
	end
	if type(item.getFillUnits) == "function" then
		local ok, units = IAsafeCall("IAQuestItemProvisioning.getFillUnits", item.getFillUnits, item)
		if ok and type(units) == "table" and type(units[fillUnitIndex]) == "table"
			and type(units[fillUnitIndex].fillLevel) == "number" then
			return units[fillUnitIndex].fillLevel
		end
	end
	return nil
end

function IAQuestItemProvisioning.new()
	local self = setmetatable({}, IAQuestItemProvisioning._mt)
	self.resolver = IAQuestPositionResolver and type(IAQuestPositionResolver.new) == "function"
		and IAQuestPositionResolver.new() or nil
	return self
end

function IAQuestItemProvisioning.isItemSpawnStep(step)
	return step ~= nil and step.type == "spawn_item"
end

function IAQuestItemProvisioning.isPlaceableSpawnStep(step)
	return step ~= nil and step.type == "spawn_placeable"
end

--- Provisioned record for a step (or nil): { stepId, items, spawnPoses, fillTypeIndex }.
function IAQuestItemProvisioning.getProvisioned(runtime, stepId)
	if runtime == nil or stepId == nil or runtime.questProvisionedItems == nil then
		return nil
	end
	return runtime.questProvisionedItems[stepId]
end

--- Pallet xml for the step: explicit <palletFilename>, else the fill type's registered pallet,
--- else the generic bulk (fillable) pallet for bulk fill types.
function IAQuestItemProvisioning:_resolveItemFilename(step)
	local explicit = resolveItemFilename(step.palletFilename)
	if explicit ~= nil then
		-- The authored pallet must be able to hold the step's <fillType>. A pallet registered for a
		-- *different* fill type (the base-game cerealsPallet is the pallet of the CEREAL product and
		-- declares fillTypes="CEREAL") silently rejects the requested type: the engine's
		-- addFillUnitFillLevel() returns 0 for it, so the pallet spawned empty and nothing was
		-- logged. Substitute the pallet the fill type itself is registered with instead.
		local fillTypeIndex = self:_resolveFillTypeIndex(step)
		if fillTypeIndex ~= nil then
			explicit = self:_fillTypeAwarePalletFilename(step, explicit, fillTypeIndex)
		end
		return explicit
	end
	local fillTypeIndex = self:_resolveFillTypeIndex(step)
	if fillTypeIndex == nil or g_fillTypeManager == nil then
		return nil
	end
	local byIndex = g_fillTypeManager.indexToFillType
	local desc = byIndex ~= nil and byIndex[fillTypeIndex] or nil
	if desc ~= nil and desc.palletFilename ~= nil then
		return desc.palletFilename
	end
	if isBulkFillType(fillTypeIndex) then
		return IAQuestItemProvisioning.BULK_PALLET_FILENAME
	end
	return nil
end

--- The pallet a step's <fillType> can actually be filled into. When the authored <palletFilename>
--- supports the fill type (or its xml cannot be inspected) it is kept unchanged; otherwise the
--- fill type's registered pallet wins, then the generic bulk pallet for bulk goods (wheat/barley/…
--- have no registered pallet — the game carries them in the fillable pallet of its lost-cargo
--- missions). Every substitution is logged via IAprintDebug so a wrong pair is visible in the log
--- instead of showing up as an empty pallet in game.
--- @param table step parsed step
--- @param string explicitPath authored <palletFilename>
--- @param number fillTypeIndex resolved fill type
--- @return string pallet xml for the spawn
function IAQuestItemProvisioning:_fillTypeAwarePalletFilename(step, explicitPath, fillTypeIndex)
	local supports = palletXmlSupportsFillType(resolveDataPath(explicitPath), fillTypeIndex)
	if supports == nil or supports == true then
		return explicitPath
	end
	local replacement = nil
	if g_fillTypeManager ~= nil then
		local byIndex = g_fillTypeManager.indexToFillType
		local desc = byIndex ~= nil and byIndex[fillTypeIndex] or nil
		local candidate = desc ~= nil and resolveFillTypePalletFilename(desc.palletFilename) or nil
		if candidate ~= nil and candidate ~= explicitPath
			and palletXmlSupportsFillType(resolveDataPath(candidate), fillTypeIndex) ~= false then
			replacement = candidate
		end
	end
	if replacement == nil and isBulkFillType(fillTypeIndex) then
		replacement = IAQuestItemProvisioning.BULK_PALLET_FILENAME
	end
	local usedPath = replacement or explicitPath
	debug(string.format(
		"pallet %s cannot hold fill type %s (%s) — using %s instead (step=%s); fix <palletFilename>/<fillType> in the quest xml",
		tostring(explicitPath), tostring(fillTypeNameFor(fillTypeIndex) or fillTypeIndex),
		replacement ~= nil and "substituted" or "no replacement available",
		tostring(usedPath), tostring(step ~= nil and step.id)))
	return usedPath
end

function IAQuestItemProvisioning:_resolveFillTypeIndex(step)
	if step == nil or step.fillType == nil or g_fillTypeManager == nil then
		return nil
	end
	if type(g_fillTypeManager.getFillTypeIndexByName) == "function" then
		local ok, fillTypeIndex = IAsafeCall("IAQuestItemProvisioning.getFillTypeIndexByName",
			g_fillTypeManager.getFillTypeIndexByName, g_fillTypeManager, step.fillType)
		if ok and fillTypeIndex ~= nil then
			return fillTypeIndex
		end
	end
	-- Fallback for a manager that does not normalise the name: match it case-insensitively against
	-- the registered fill types (the same guard IAQuestVehicleCondition.resolveFillTypeIndex has).
	local wanted = string.upper(tostring(step.fillType))
	if type(g_fillTypeManager.getFillTypes) == "function" then
		local ok, list = IAsafeCall("IAQuestItemProvisioning.getFillTypes",
			g_fillTypeManager.getFillTypes, g_fillTypeManager)
		if ok and type(list) == "table" then
			for _, desc in ipairs(list) do
				if desc ~= nil and desc.name ~= nil and string.upper(tostring(desc.name)) == wanted then
					return tonumber(desc.index)
				end
			end
		end
	end
	return nil
end

--- Resolve a <position> / <deliveryPoint> selector to a world pose (nil when unresolvable).
function IAQuestItemProvisioning:_resolvePose(position, context)
	if position == nil or self.resolver == nil then
		return nil
	end
	local ok, pose = IAsafeCall("IAQuestItemProvisioning.resolvePosition",
		self.resolver.resolve, self.resolver, position, context)
	if ok and pose ~= nil and pose.x ~= nil and pose.z ~= nil then
		return pose
	end
	return nil
end

--- Pose gate for a spawn step, checked BEFORE the spawn attempt budget is consumed. Provisioning
--- runs every frame; an unresolvable pose (no place yet, place transiently blocked/occupied) used to
--- burn MAX_SPAWN_ATTEMPTS within three frames and locked the step out for the rest of the run, even
--- after the place became free again (R37: martin_dismantle_object's trash container, emma's pallets).
--- Unresolved poses are retried every POSE_RETRY_SEC instead of every frame.
--- @return boolean true when the step has a usable pose (or no authored position at all)
function IAQuestItemProvisioning:_spawnPoseAvailable(runtime, step, context)
	if runtime == nil or step == nil or step.position == nil or self.resolver == nil then
		return true
	end
	local now = getWallClockSec()
	local retryAt = runtime.questSpawnPoseRetryAt ~= nil and runtime.questSpawnPoseRetryAt[step.id] or nil
	if retryAt ~= nil and now ~= nil and now < retryAt then
		return false
	end
	if self:_resolvePose(step.position, context) ~= nil then
		if runtime.questSpawnPoseRetryAt ~= nil then
			runtime.questSpawnPoseRetryAt[step.id] = nil
		end
		return true
	end
	runtime.questSpawnPoseRetryAt = runtime.questSpawnPoseRetryAt or {}
	runtime.questSpawnPoseRetryAt[step.id] = (now or 0) + (IAQuestItemProvisioning.POSE_RETRY_SEC or 2)
	return false
end

--- The spawn_item step a pickup_item / deliver_item step acts on: its <itemStepRef>, else the run's
--- first spawn_item step.
function IAQuestItemProvisioning:_findSpawnStep(runtime, step)
	local steps = runtime ~= nil and runtime.definition ~= nil and runtime.definition.steps or nil
	if steps == nil then
		return nil
	end
	if step ~= nil and step.itemStepRef ~= nil then
		for _, candidate in ipairs(steps) do
			if candidate ~= nil and candidate.id == step.itemStepRef then
				return candidate
			end
		end
	end
	for _, candidate in ipairs(steps) do
		if IAQuestItemProvisioning.isItemSpawnStep(candidate) then
			return candidate
		end
	end
	return nil
end

--- The step of the given type that acts on the spawn step (`spawnStepId`), else the run's first one.
function IAQuestItemProvisioning:_findItemStep(runtime, stepType, spawnStepId)
	local steps = runtime ~= nil and runtime.definition ~= nil and runtime.definition.steps or nil
	if steps == nil then
		return nil
	end
	local fallback = nil
	for _, candidate in ipairs(steps) do
		if candidate ~= nil and candidate.type == stepType then
			if spawnStepId ~= nil and candidate.itemStepRef == spawnStepId then
				return candidate
			end
			if fallback == nil then
				fallback = candidate
			end
		end
	end
	return fallback
end

--- Where the player has to drive for an item step, so the quest marker can point at it. Only
--- pickup_item / deliver_item need this: the pickup step targets the spot the items were spawned on
--- (stable even while some are already loaded) and the deliver step its <deliveryPoint>, falling back
--- to its own <position> selector when no <deliveryPoint> is declared.
-- @return table|nil pose
function IAQuestItemProvisioning:getStepTargetPose(runtime, step, context)
	if runtime == nil or step == nil then
		return nil
	end
	if step.type == "deliver_to_trash" then
		-- The drop-off is the temporarily spawned trash container placeable (a spawn_placeable step).
		local containerStepId = step.placeableStepRef or step.placeableRef or step.containerStepRef
		if runtime ~= nil and runtime.questProvisionedPlaceables ~= nil and containerStepId ~= nil then
			local record = runtime.questProvisionedPlaceables[containerStepId]
			local placeable = record ~= nil and record.placeable or nil
			if placeable ~= nil and placeable.rootNode ~= nil and getWorldTranslation ~= nil then
				local ok, x, y, z = IAsafeCall("IAQuestItemProvisioning.getPlaceablePosition",
					getWorldTranslation, placeable.rootNode)
				if ok and x ~= nil then
					return { x = x, y = y or 0, z = z }
				end
			end
			if placeable ~= nil and placeable.position ~= nil then
				return placeable.position
			end
		end
		return self:_resolvePose(step.position, context)
	end
	if step.type == "deliver_item" then
		-- The delivery target is only pointed at once the matching pickup step was completed, so the
		-- HUD never sends the player to the drop-off before the goods are actually picked up.
		local spawnStep = self:_findSpawnStep(runtime, step)
		local pickupStep = self:_findItemStep(runtime, "pickup_item", spawnStep ~= nil and spawnStep.id or nil)
		if pickupStep ~= nil and (runtime.stepStates == nil or runtime.stepStates[pickupStep.id] ~= "completed") then
			return nil
		end
		-- <deliveryPoint> wins when declared; otherwise the step's own <position> selector (e.g.
		-- brian_data_stick's `sell_point`) is the delivery target.
		return self:_resolvePose(step.deliveryPoint or step.position, context)
	end
	if step.type ~= "pickup_item" then
		return nil
	end
	local spawnStep = self:_findSpawnStep(runtime, step)
	if spawnStep == nil then
		return nil
	end
	local record = IAQuestItemProvisioning.getProvisioned(runtime, spawnStep.id)
	if record ~= nil and record.spawnPoses ~= nil and record.spawnPoses[1] ~= nil then
		return record.spawnPoses[1]
	end
	return self:_resolvePose(spawnStep.position, context)
end

--- Spawn poses: `count` items laid out in `step.itemColumns` columns (lanes) that run along the step's
--- heading. Lanes and rows straddle the step's resolved position, so the whole group stays centred on
--- the place (and inside its area) instead of trailing off as one long row.
--- Multiple spawn_item steps of the same quest share one <position> (e.g. character_homebase/
--- large_area) and would therefore all resolve to the same pose. Each step now gets its own
--- deterministic group slot: an explicit <spawnOffsetX>/<spawnOffsetZ>, else <spawnSlot>, else the
--- step's index among the quest's spawn_item steps. Those slots form one laterally aligned row in the
--- place (identical perpendicular offset, even spacing along the axis with more room, heading of the
--- place). A minimum-distance safety net then shifts a group to the next free slot when it would
--- still intersect an already spawned quest item. A quest with a single spawn_item step keeps its
--- pose unchanged.
function IAQuestItemProvisioning:_resolveSpawnPoses(step, context, count)
	if step == nil then
		return nil
	end
	local runtime = type(context) == "table" and context.questRuntime or nil
	local resolveContext = {}
	if type(context) == "table" then
		for key, value in pairs(context) do
			resolveContext[key] = value
		end
	end
	resolveContext.questRuntime = runtime
	resolveContext.questStepId = step.id
	local pose = self:_resolvePose(step.position, resolveContext)
	if pose == nil then
		debug(string.format("item spawn pose unresolved step=%s selector=%s",
			tostring(step.id), tostring(step.position ~= nil and step.position.selector or "nil")))
		return nil
	end
	if pose.place ~= nil and string.lower(tostring(pose.place.sizeType or "")) == "character" then
		debug(string.format("refusing spawn step=%s on character-sized place id=%s",
			tostring(step.id), tostring(pose.place.id)))
		return nil
	end
	local rotation = tonumber(pose.rotationY) or tonumber(pose.rotation) or 0
	local forwardX = math.sin(rotation)
	local forwardZ = math.cos(rotation)
	local sideX = math.cos(rotation)
	local sideZ = -math.sin(rotation)
	local columns = math.floor(tonumber(step.itemColumns) or IAQuestItemProvisioning.SPAWN_COLUMNS)
	if columns < 1 then
		columns = IAQuestItemProvisioning.SPAWN_COLUMNS
	end
	columns = math.min(columns, math.max(1, count))
	local rows = math.max(1, math.ceil(count / columns))
	local firstLaneOffset = -(columns - 1) * 0.5 * IAQuestItemProvisioning.SPAWN_LANE_PITCH_M

	-- Deterministic per-step group slot. Explicit <spawnSlot> wins; otherwise the step's index
	-- among the quest's spawn_item steps is used, so every spawn_item step lands on its own slot.
	local steps = runtime ~= nil and runtime.definition ~= nil and runtime.definition.steps or nil
	local totalSpawnSteps = 0
	local slotIndex = 0
	if steps ~= nil then
		local spawnIndex = 0
		for _, candidate in ipairs(steps) do
			if candidate ~= nil and IAQuestItemProvisioning.isItemSpawnStep(candidate) then
				if candidate.id == step.id then
					slotIndex = spawnIndex
				end
				spawnIndex = spawnIndex + 1
			end
		end
		totalSpawnSteps = spawnIndex
	end
	if tonumber(step.spawnSlot) ~= nil then
		slotIndex = tonumber(step.spawnSlot)
	end
	if totalSpawnSteps < 1 then
		totalSpawnSteps = 1
	end

	local explicitOffsetX = tonumber(step.spawnOffsetX) or 0
	local explicitOffsetZ = tonumber(step.spawnOffsetZ) or 0
	local hasExplicitOffset = explicitOffsetX ~= 0 or explicitOffsetZ ~= 0

	-- The slots of one quest are spread inside the place area (see buildSlotRow below); a quest with
	-- a single spawn_item step keeps the resolved pose.
	-- R23 M2: when the resolved place carries a sized debug box (vehicle/attachment/oversize/
	-- large_area/silo), clamp each implicit group so every item of the group stays inside the
	-- place area. Explicit <spawnOffsetX>/<spawnOffsetZ> remain authoring intent and are used as-is.
	local boxLength, boxSideHalf, boxFront, boxBack = nil, nil, nil, nil
	if pose.place ~= nil and IANeighbours ~= nil and type(IANeighbours.getPlaceDebugBoxLength) == "function" then
		boxLength = IANeighbours.getPlaceDebugBoxLength(pose.place.withVehicle, pose.place.withAttachment, pose.place.sizeType)
		if boxLength ~= nil and boxLength > 0 then
			boxFront = IANeighbours.PLACE_DEBUG_FRONT_M or 3
			boxBack = math.max(0, boxLength - boxFront)
			boxSideHalf = IANeighbours.getPlaceDebugBoxSide(pose.place.withVehicle, pose.place.withAttachment, pose.place.sizeType)
				or IANeighbours.PLACE_DEBUG_SIDE_M or 1.5
		end
	end
	local itemForwardHalf = IAQuestItemProvisioning.SPAWN_ITEM_FORWARD_HALF_M
	local itemSideHalf = IAQuestItemProvisioning.SPAWN_ITEM_SIDE_HALF_M
	if step.itemType == "log" then
		itemForwardHalf = (tonumber(step.logLength) or IAQuestItemProvisioning.LOG_DEFAULT_LENGTH_M) * 0.5
		itemSideHalf = IAQuestItemProvisioning.SPAWN_LOG_SIDE_HALF_M
	end
	-- Row pitch (rows run along the heading): the pallet pitch for every other item family. A loose
	-- log is <logLength> long, so log rows must be at least one log length apart plus a small gap —
	-- at the pallet pitch of 2.5 m the trunks interpenetrated, physics ejected them and only one log
	-- was left where the quest marker points (lukas_log_delivery: 3 x 6 m logs, still unfinishable
	-- because deliver_item needs every log at the drop-off).
	local rowPitch = IAQuestItemProvisioning.SPAWN_PITCH_M
	if step.itemType == "log" then
		rowPitch = math.max(rowPitch, itemForwardHalf * 2 + IAQuestItemProvisioning.SPAWN_LOG_PITCH_MARGIN_M)
		if math.abs(rowPitch - IAQuestItemProvisioning.SPAWN_PITCH_M) > 0.001 then
			debug(string.format("log row pitch %s m instead of %s m (step=%s logLength=%s)",
				tostring(rowPitch), tostring(IAQuestItemProvisioning.SPAWN_PITCH_M), tostring(step.id),
				tostring(itemForwardHalf * 2)))
		end
	end
	local firstRowOffset = -(rows - 1) * 0.5 * rowPitch
	-- Bounds of a group centre inside the place box, published by clampSpawnGroupBaseLocal so the
	-- slot layout can see how much room it has (nil while the place carries no sized debug box).
	local groupForwardLo, groupForwardHi, groupSideLo, groupSideHi = nil, nil, nil, nil
	local function spawnGroupBounds(candidateRows, candidateColumns, candidateRowPitch,
		candidateForwardHalf, candidateSideHalf)
		if boxLength == nil or boxSideHalf == nil then
			return nil
		end
		local margin = IAQuestItemProvisioning.SPAWN_AREA_EDGE_MARGIN_M
		local halfForward = (candidateRows - 1) * 0.5 * candidateRowPitch + candidateForwardHalf
		local halfSide = (candidateColumns - 1) * 0.5 * IAQuestItemProvisioning.SPAWN_LANE_PITCH_M + candidateSideHalf
		local function bounds(edgeMargin)
			return -boxBack + edgeMargin + halfForward,
				boxFront - edgeMargin - halfForward,
				-boxSideHalf + edgeMargin + halfSide,
				boxSideHalf - edgeMargin - halfSide
		end
		local minForward, maxForward, minSide, maxSide = bounds(margin)
		if minForward > maxForward or minSide > maxSide then
			minForward, maxForward, minSide, maxSide = bounds(0)
			if minForward > maxForward or minSide > maxSide then
				return nil
			end
		end
		return minForward, maxForward, minSide, maxSide
	end
	local function clampSpawnGroupBaseLocal(forward, side)
		if boxLength == nil or boxSideHalf == nil then
			return forward, side
		end
		local minForward, maxForward, minSide, maxSide =
			spawnGroupBounds(rows, columns, rowPitch, itemForwardHalf, itemSideHalf)
		if minForward == nil then
			return nil, nil
		end
		groupForwardLo, groupForwardHi = minForward, maxForward
		groupSideLo, groupSideHi = minSide, maxSide
		local function clamp(value, lo, hi)
			return math.max(lo, math.min(hi, value))
		end
		return clamp(forward, minForward, maxForward), clamp(side, minSide, maxSide)
	end

	-- Grouped spawn slots form ONE laterally aligned row: same heading, identical perpendicular
	-- offset and even spacing along the axis with more room, so the groups read as a row of pallets
	-- instead of a pile. The former square-ish grid put a slot's offset on both axes and let the
	-- clamp squeeze two slots onto the same box edge (2.377 m apart with an x+z offset, #123/#124).
	-- The row uses the tightest group of the quest, so every slot keeps the same spacing even when the
	-- steps spawn different amounts of items.
	local function buildSlotRow()
		local tightest = nil
		for _, candidate in ipairs(steps or {}) do
			if candidate ~= nil and IAQuestItemProvisioning.isItemSpawnStep(candidate) then
				local candidateCount = math.max(1, math.floor(tonumber(candidate.amount) or 1))
				local candidateColumns = math.min(
					math.max(1, math.floor(tonumber(candidate.itemColumns) or IAQuestItemProvisioning.SPAWN_COLUMNS)),
					candidateCount)
				local candidateRows = math.max(1, math.ceil(candidateCount / candidateColumns))
				local candidateForwardHalf = IAQuestItemProvisioning.SPAWN_ITEM_FORWARD_HALF_M
				local candidateSideHalf = IAQuestItemProvisioning.SPAWN_ITEM_SIDE_HALF_M
				local candidatePitch = IAQuestItemProvisioning.SPAWN_PITCH_M
				if candidate.itemType == "log" then
					candidateForwardHalf = (tonumber(candidate.logLength)
						or IAQuestItemProvisioning.LOG_DEFAULT_LENGTH_M) * 0.5
					candidateSideHalf = IAQuestItemProvisioning.SPAWN_LOG_SIDE_HALF_M
					candidatePitch = math.max(candidatePitch,
						candidateForwardHalf * 2 + IAQuestItemProvisioning.SPAWN_LOG_PITCH_MARGIN_M)
				end
				local minForward, maxForward, minSide, maxSide = spawnGroupBounds(candidateRows,
					candidateColumns, candidatePitch, candidateForwardHalf, candidateSideHalf)
				if minForward ~= nil then
					if tightest == nil then
						tightest = { minForward, maxForward, minSide, maxSide }
					else
						tightest[1] = math.max(tightest[1], minForward)
						tightest[2] = math.min(tightest[2], maxForward)
						tightest[3] = math.max(tightest[3], minSide)
						tightest[4] = math.min(tightest[4], maxSide)
					end
				end
			end
		end
		if tightest == nil or tightest[1] > tightest[2] or tightest[3] > tightest[4] then
			tightest = { groupForwardLo, groupForwardHi, groupSideLo, groupSideHi }
		end
		local lo, hi = tightest[3], tightest[4]
		local alongForward = false
		if tightest[1] ~= nil and tightest[3] ~= nil
			and (tightest[2] - tightest[1]) > (tightest[4] - tightest[3]) then
			lo, hi = tightest[1], tightest[2]
			alongForward = true
		end
		local pitch = IAQuestItemProvisioning.SPAWN_SLOT_PITCH_M
		if lo ~= nil and totalSpawnSteps > 1 then
			pitch = math.min(pitch, math.max(0, (hi - lo) / (totalSpawnSteps - 1)))
		end
		local halfExtent = (totalSpawnSteps - 1) * 0.5 * pitch
		local centre = 0
		if lo ~= nil then
			-- Shift the whole row only as far as it has to, so the slots stay around the resolved place
			-- pose (the marker spot) instead of drifting to the middle of a long place area.
			if centre - halfExtent < lo then
				centre = lo + halfExtent
			elseif centre + halfExtent > hi then
				centre = hi - halfExtent
			end
		end
		return centre, pitch, alongForward
	end

	local rowCentre, rowSlotPitch, rowAlongForward = nil, nil, false
	if not hasExplicitOffset and totalSpawnSteps > 1 then
		clampSpawnGroupBaseLocal(0, 0)
		rowCentre, rowSlotPitch, rowAlongForward = buildSlotRow()
		if rowSlotPitch < IAQuestItemProvisioning.SPAWN_SLOT_MIN_PAIR_M then
			-- A visible symptom (groups that touch) with a non-obvious cause, so it stays in the log.
			IAprintConsole("IAQuestItemProvisioning:_resolveSpawnPoses",
				string.format("place box too small for %d aligned spawn slots: %.2f m apart instead of %.2f m "
					.. "(step=%s placeId=%s size=%s)", totalSpawnSteps, rowSlotPitch,
					IAQuestItemProvisioning.SPAWN_SLOT_MIN_PAIR_M, tostring(step.id),
					tostring(pose.place ~= nil and pose.place.id or "?"),
					tostring(pose.place ~= nil and pose.place.sizeType or "unknown")))
		end
	end

	local function alignedGroupBaseLocal(slot)
		local offset = rowCentre + (slot - (totalSpawnSteps - 1) * 0.5) * rowSlotPitch
		if rowAlongForward then
			return offset, 0
		end
		return 0, offset
	end

	local function groupBase(slotShift)
		local shifted = slotIndex + (slotShift or 0)
		local forward, side
		if hasExplicitOffset then
			forward = explicitOffsetX * forwardX + explicitOffsetZ * forwardZ
			side = explicitOffsetX * sideX + explicitOffsetZ * sideZ
		elseif totalSpawnSteps > 1 then
			forward, side = alignedGroupBaseLocal(shifted)
		else
			local gridCols = math.max(1, math.ceil(math.sqrt(totalSpawnSteps)))
			local gridRows = math.max(1, math.ceil(totalSpawnSteps / gridCols))
			local row = math.floor(shifted / gridCols)
			local col = shifted % gridCols
			forward = (row - (gridRows - 1) * 0.5) * IAQuestItemProvisioning.SPAWN_SLOT_PITCH_M
			side = (col - (gridCols - 1) * 0.5) * IAQuestItemProvisioning.SPAWN_SLOT_PITCH_M
		end
		forward, side = clampSpawnGroupBaseLocal(forward, side)
		if forward == nil or side == nil then
			return nil, nil
		end
		return pose.x + forwardX * forward + sideX * side, pose.z + forwardZ * forward + sideZ * side
	end

	local function buildGroup(slotShift)
		local baseX, baseZ = groupBase(slotShift)
		if baseX == nil or baseZ == nil then
			return nil
		end
		local group = {}
		for index = 1, count do
			local lane = (index - 1) % columns
			local row = math.floor((index - 1) / columns)
			local forward = firstRowOffset + row * rowPitch
			local side = firstLaneOffset + lane * IAQuestItemProvisioning.SPAWN_LANE_PITCH_M
			table.insert(group, {
				x = baseX + forwardX * forward + sideX * side,
				y = pose.y or 0,
				z = baseZ + forwardZ * forward + sideZ * side,
				rotationY = rotation,
			})
		end
		return group
	end

	local function groupCollides(group)
		if group == nil then
			return true
		end
		local records = runtime ~= nil and runtime.questProvisionedItems or nil
		if records == nil then
			return false
		end
		for _, record in pairs(records) do
			if record ~= nil and record.spawnPoses ~= nil then
				for _, existingPose in ipairs(record.spawnPoses) do
					if existingPose ~= nil and existingPose.x ~= nil and existingPose.z ~= nil then
						for _, candidatePose in ipairs(group) do
							if candidatePose ~= nil and candidatePose.x ~= nil and candidatePose.z ~= nil then
								local dx = candidatePose.x - existingPose.x
								local dz = candidatePose.z - existingPose.z
								if math.sqrt(dx * dx + dz * dz) < IAQuestItemProvisioning.MIN_SPAWN_GROUP_DISTANCE_M then
									return true
								end
							end
						end
					end
				end
			end
		end
		return false
	end

	local poses = buildGroup(0)
	if poses == nil then
		debug(string.format("spawn group does not fit its resolved place step=%s count=%d size=%s",
			tostring(step.id), tonumber(count) or 0,
			tostring(pose.place ~= nil and pose.place.sizeType or "unknown")))
		return nil
	end
	-- Safety net: explicit offsets are authoring intent and are used as-is. The aligned row gives every
	-- step its own slot, so a collision there can only come from a duplicated <spawnSlot> — and when
	-- the box is too small for the minimum group distance no shift can help either, so the row stays.
	-- A single spawn step keeps its historical nudge so its pose stays exactly what it was.
	if not hasExplicitOffset then
		local shiftNeeded = true
		if totalSpawnSteps > 1 then
			shiftNeeded = rowSlotPitch >= IAQuestItemProvisioning.MIN_SPAWN_GROUP_DISTANCE_M
				and groupCollides(poses)
		end
		if shiftNeeded then
			for shift = 1, IAQuestItemProvisioning.MAX_SPAWN_SLOT_SHIFT do
				local shifted = buildGroup(shift)
				if not groupCollides(shifted) then
					poses = shifted
					break
				end
			end
		end
	end
	return poses
end

--- Smallest fill type index a pallet fill unit reports as supported (nil when unknown). Pallet
--- quests without an explicit <fillType> (e.g. cement bricks / stone / wool pallets) carry the
--- supported set in their fill unit; picking the smallest index is a stable, deterministic choice
--- even for the rare pallet that supports several fill types.
local function resolvePalletSupportedFillType(item, fillUnitIndex)
	if item == nil or type(item.getFillUnits) ~= "function" then
		return nil
	end
	local ok, units = IAsafeCall("IAQuestItemProvisioning.getFillUnits", item.getFillUnits, item)
	if not ok or type(units) ~= "table" then
		return nil
	end
	local unit = units[fillUnitIndex]
	if type(unit) ~= "table" or type(unit.supportedFillTypes) ~= "table" then
		return nil
	end
	local smallestIndex = nil
	for fillTypeIndex, isSupported in pairs(unit.supportedFillTypes) do
		if isSupported == true and type(fillTypeIndex) == "number" then
			if smallestIndex == nil or fillTypeIndex < smallestIndex then
				smallestIndex = fillTypeIndex
			end
		end
	end
	return smallestIndex
end

--- Pure fill-target resolver for a spawn_item step. Full capacity by default; a fraction of the
--- capacity when the step sets <fillFraction>; an absolute litre amount (clamped to the capacity)
--- when the step sets <fillLevel>, which wins over <fillFraction>.
--- @param capacity number|nil fill-unit capacity in litres
--- @param step table|nil parsed step (may carry fillFraction / fillLevel)
--- @return number fill target in litres, always >= 0
function IAQuestItemProvisioning.resolveFillTarget(capacity, step)
	local cap = tonumber(capacity)
	if cap == nil or cap <= 0 then
		return 0
	end
	if step ~= nil then
		local fillLevel = tonumber(step.fillLevel)
		if fillLevel ~= nil then
			return math.max(0, math.min(cap, fillLevel))
		end
		local fillFraction = tonumber(step.fillFraction)
		if fillFraction ~= nil then
			if fillFraction < 0 then
				fillFraction = 0
			elseif fillFraction > 1 then
				fillFraction = 1
			end
			return cap * fillFraction
		end
	end
	return cap
end

--- Fill an item with the step's fill type. The fill target defaults to full capacity and can be
--- lowered with <fillFraction>/<fillLevel> (see resolveFillTarget); a target <= 0 leaves the item
--- empty without touching the fill unit.
-- Two engine behaviours made a wrong <palletFilename>/<fillType> pair fail silently:
--   * FillUnit:getFillUnitSupportsFillType() returns `supportedFillTypes[fillType]`, i.e. **nil**
--     (not false) for a fill type the unit does not declare, so a guard testing only for `false`
--     never fired and never logged;
--   * FillUnit:addFillUnitFillLevel() then `return 0`s, leaving the pallet empty.
-- Every answer other than `true` therefore counts as unsupported here: the pallet is filled with
-- the fill type it does declare (product pallets declare exactly one), and the mismatch is logged
-- via IAprintDebug instead of surfacing as an empty pallet in game.
--- @return boolean filled, string|nil reason (nil when filled)
function IAQuestItemProvisioning:_fillItem(item, fillTypeIndex, step)
	if item == nil or type(item.addFillUnitFillLevel) ~= "function" then
		return false, "no fill unit api"
	end
	local fillUnitIndex = 1
	if item.spec_pallet ~= nil and item.spec_pallet.fillUnitIndex ~= nil then
		fillUnitIndex = item.spec_pallet.fillUnitIndex
	end
	-- Empty-by-request without an explicit <fillType>: skip the supported-fill-type derivation
	-- entirely — the item stays empty and no "derived pallet fill type" log is emitted.
	if fillTypeIndex == nil and step ~= nil and (step.fillFraction == 0 or step.fillLevel == 0) then
		return false, "empty by request"
	end
	if fillTypeIndex == nil then
		fillTypeIndex = resolvePalletSupportedFillType(item, fillUnitIndex)
		if fillTypeIndex == nil then
			debug(string.format("pallet declares no supported fill type (uid=%s)", tostring(item.uniqueId)))
			return false, "pallet declares no fill type"
		end
		debug(string.format("derived pallet fill type %s (uid=%s)", tostring(fillTypeIndex), tostring(item.uniqueId)))
	end
	local requestedFillTypeIndex = fillTypeIndex
	if type(item.getFillUnitSupportsFillType) == "function" then
		local okSupport, supported = IAsafeCall("IAQuestItemProvisioning.supportsFillType",
			item.getFillUnitSupportsFillType, item, fillUnitIndex, fillTypeIndex)
		if okSupport and supported ~= true then
			local ownFillTypeIndex = resolvePalletSupportedFillType(item, fillUnitIndex)
			debug(string.format(
				"pallet does not support fill type %s (%s); %s (uid=%s)",
				tostring(fillTypeIndex), tostring(fillTypeNameFor(fillTypeIndex)),
				ownFillTypeIndex ~= nil
					and string.format("filling its own fill type %s (%s) instead",
						tostring(ownFillTypeIndex), tostring(fillTypeNameFor(ownFillTypeIndex)))
					or "it declares no supported fill type — the pallet stays empty",
				tostring(item.uniqueId)))
			if ownFillTypeIndex == nil then
				return false, "unsupported fill type"
			end
			fillTypeIndex = ownFillTypeIndex
		end
	end
	local capacity = nil
	if type(item.getFillUnitCapacity) == "function" then
		local ok, value = IAsafeCall("IAQuestItemProvisioning.getFillUnitCapacity",
			item.getFillUnitCapacity, item, fillUnitIndex)
		if ok then
			capacity = value
		end
	end
	if capacity == nil or capacity <= 0 then
		debug(string.format("pallet fill unit has no capacity (%s, uid=%s)",
			tostring(capacity), tostring(item.uniqueId)))
		return false, "no capacity"
	end
	local target = IAQuestItemProvisioning.resolveFillTarget(capacity, step)
	if target <= 0 then
		return false, "empty by request"
	end
	if target < capacity then
		debug(string.format("fill target %s/%s", tostring(target), tostring(capacity)))
	end
	local before = itemFillLevel(item, fillUnitIndex)
	local toolType = (ToolType ~= nil and ToolType.UNDEFINED) or 0
	IAsafeCall("IAQuestItemProvisioning.setFillUnitFillLevel", function()
		item:addFillUnitFillLevel(item:getOwnerFarmId(), fillUnitIndex, target, fillTypeIndex, toolType, nil)
	end)
	local after = itemFillLevel(item, fillUnitIndex)
	-- Server side only: a client receives the level through the fill-unit event, so "unchanged"
	-- there is not a rejection.
	if item.isServer ~= false and before ~= nil and after ~= nil and after <= before then
		debug(string.format(
			"fill was rejected by the fill unit: requested %s L of %s (%s) but the level stayed %s (uid=%s, step=%s)",
			tostring(target), tostring(fillTypeIndex), tostring(fillTypeNameFor(fillTypeIndex)),
			tostring(after), tostring(item.uniqueId), tostring(step ~= nil and step.id)))
		return false, "fill rejected"
	end
	if requestedFillTypeIndex ~= fillTypeIndex then
		debug(string.format("pallet %s filled with fill type %s instead of the requested %s (uid=%s)",
			tostring(step ~= nil and step.id), tostring(fillTypeIndex), tostring(requestedFillTypeIndex),
			tostring(item.uniqueId)))
	end
	return true
end

--- Re-link the items a run spawned BEFORE the savegame was written.
--
-- The item records are runtime Lua state: the engine saves the spawned objects (a pallet is a real
-- vehicle) but not `questProvisionedItems`, so after a reload the table is empty. Provisioning then
-- spawned a SECOND pallet at the shop and every pickup/deliver step tracked that duplicate, while the
-- pallet the player had actually taken never counted — `emma_grain_supply`'s "deliver the cereal
-- pallet" could be stood on with the pallet in the marker and never completed (R40 E).
--
-- The item uniqueIds saved by IAQuestSavegame are resolved back to the live objects here (the vehicles
-- may still be loading when the savegame data arrives, so this retries for RELINK_TIMEOUT_SEC). Steps
-- whose saved items are all gone are dropped so the normal spawn path provides fresh goods instead of
-- leaving the step without a record.
function IAQuestItemProvisioning:_relinkSavedItems(runtime)
	local saved = runtime ~= nil and runtime.questSavedProvisionedItems or nil
	if saved == nil then
		return false
	end
	runtime.questProvisionedItems = runtime.questProvisionedItems or {}
	local now = getWallClockSec()
	if runtime.questItemRelinkDeadline == nil then
		runtime.questItemRelinkDeadline = now + IAQuestItemProvisioning.RELINK_TIMEOUT_SEC
	end
	local relinked = false
	local pendingSteps = 0
	local records = runtime.questProvisionedItems
	local claimed = {}
	for _, existing in pairs(records) do
		if type(existing) == "table" and existing.items ~= nil then
			for _, item in ipairs(existing.items) do
				claimed[item] = true
			end
		end
	end
	for stepId, entries in pairs(saved) do
		if (records ~= nil and records[stepId] ~= nil) or type(entries) ~= "table" then
			-- Already provisioned (or malformed): nothing to restore.
			saved[stepId] = nil
		else
			local items, poses = {}, {}
			local missing = 0
			for _, entry in ipairs(entries) do
				local item = entry ~= nil and resolveSavedItem(entry.uniqueId) or nil
				if item == nil then
					item = resolveSavedItemByPose(entry, claimed)
					if item ~= nil then
						debug(string.format("item re-linked by file+pose step=%s uid=%s (uniqueId did not resolve)",
							tostring(stepId), tostring(entry.uniqueId)))
					end
				elseif claimed[item] == true then
					item = nil
				end
				if item ~= nil then
					claimed[item] = true
					item.iaQuestItemId = runtime.id
					table.insert(items, item)
					-- Index alignment matters (`_allPickedUp` reads spawnPoses[index]); a missing pose
					-- stays a hole and simply counts as "already moved".
					poses[#items] = entry.spawnPose
				else
					missing = missing + 1
				end
			end
			if #items > 0 then
				runtime.questProvisionedItems[stepId] = {
					stepId = stepId,
					items = items,
					spawnPoses = poses,
				}
				saved[stepId] = nil
				relinked = true
				debug(string.format("items re-linked after reload step=%s count=%d missing=%d",
					tostring(stepId), #items, missing))
			else
				pendingSteps = pendingSteps + 1
			end
		end
	end
	if next(saved) == nil then
		runtime.questSavedProvisionedItems = nil
		return relinked
	end
	if now >= (runtime.questItemRelinkDeadline or 0) then
		-- Give up: the objects are gone for good (sold, deleted by another mod, item family the
		-- engine does not save). Provisioning spawns fresh goods for these steps instead.
		local unresolved = {}
		for stepId in pairs(saved) do
			table.insert(unresolved, tostring(stepId))
		end
		table.sort(unresolved)
		debug(string.format("items not re-linkable after reload steps=%s — spawning fresh goods",
			table.concat(unresolved, ",")))
		if runtime.questItemRelinkReported ~= true then
			runtime.questItemRelinkReported = true
			IAprintConsole("IAQuestItemProvisioning:_relinkSavedItems()", string.format(
				"quest %s: %d provisioned item step(s) could not be restored after the savegame reload (%s) — the step provides fresh goods",
				tostring(runtime.id), pendingSteps, table.concat(unresolved, ",")))
		end
		runtime.questSavedProvisionedItems = nil
	end
	return relinked
end

--- Spawn the step's items once. Idempotent per step; async (returns "pending" until loaded).
--- @return boolean provided, string|nil reason
function IAQuestItemProvisioning:provision(runtime, step, context)
	if runtime == nil or step == nil then
		return false, "missing runtime or step"
	end
	self:_relinkSavedItems(runtime)
	if IAQuestItemProvisioning.isPlaceableSpawnStep(step) then
		return self:provisionPlaceable(runtime, step, context)
	end
	if not IAQuestItemProvisioning.isItemSpawnStep(step) then
		return false, "not a spawn_item step"
	end
	if runtime.questProvisionedItems == nil then
		runtime.questProvisionedItems = {}
	end
	if runtime.questProvisionedItems[step.id] ~= nil then
		return true
	end
	-- The saved objects of this step are still being re-linked (map vehicles load after the savegame
	-- data): spawning now would create a second pallet next to the real one.
	if runtime.questSavedProvisionedItems ~= nil and runtime.questSavedProvisionedItems[step.id] ~= nil then
		return false, "waiting for saved items to re-link"
	end
	if runtime.questItemPending ~= nil and runtime.questItemPending[step.id] ~= nil then
		local pending = runtime.questItemPending[step.id]
		local startedAt = tonumber(pending and pending.startedAt) or getWallClockSec()
		if (getWallClockSec() - startedAt) >= IAQuestItemProvisioning.SPAWN_TIMEOUT_SEC then
			pending.cancelled = true
			runtime.questItemPending[step.id] = nil
		else
			return false, "item spawn pending"
		end
	end
	runtime.questItemAttempts = runtime.questItemAttempts or {}
	local attempts = runtime.questItemAttempts[step.id] or 0
	if attempts >= IAQuestItemProvisioning.MAX_SPAWN_ATTEMPTS then
		return false, "item spawn attempts exhausted"
	end
	if not self:_spawnPoseAvailable(runtime, step, context) then
		return false, "item spawn pose unavailable"
	end
	runtime.questItemAttempts[step.id] = attempts + 1

	-- Non-vehicle item families use dedicated helpers. Pallets, big bags and every other
	-- "vehicle-like" item (including the <fillType>-registered big-bag pallets) keep using
	-- VehicleLoadingData below.
	if step.itemType == "bale" then
		return self:_provisionBales(runtime, step, context)
	end
	if step.itemType == "physicsObject" then
		return self:_provisionPhysicsObjects(runtime, step, context)
	end
	if step.itemType == "prop" then
		return self:_provisionProps(runtime, step, context)
	end
	if step.itemType == "visual" then
		return self:_provisionVisual(runtime, step, context)
	end
	if step.itemType == "log" then
		return self:_provisionLogs(runtime, step, context)
	end

	if g_currentMission == nil or VehicleLoadingData == nil then
		return false, "vehicle loading unavailable"
	end
	if g_storeManager == nil or type(g_storeManager.getItemByXMLFilename) ~= "function" then
		return false, "vehicle store-item lookup unavailable"
	end

	local filename = self:_resolveItemFilename(step)
	if filename == nil then
		debug(string.format("item xmlFilename unresolved step=%s fillType=%s (set <palletFilename> on the step)",
			tostring(step.id), tostring(step.fillType)))
		return false, "item xmlFilename unresolved"
	end
	local storeItem = g_storeManager:getItemByXMLFilename(filename)
	if storeItem == nil then
		local resolvedFilename = resolveDataPath(filename)
		if resolvedFilename ~= nil and resolvedFilename ~= filename then
			storeItem = g_storeManager:getItemByXMLFilename(resolvedFilename)
		end
	end
	if storeItem == nil then
		storeItem = findMountedDataStoreItem(g_storeManager, filename)
	end
	if storeItem == nil then
		debug(string.format("vehicle store item unresolved step=%s filename=%s resolved=%s",
			tostring(step.id), tostring(filename), tostring(resolveDataPath(filename))))
		return false, "vehicle store item unresolved"
	end
	local amount = math.max(1, math.floor(tonumber(step.amount) or 1))
	local poses = self:_resolveSpawnPoses(step, context, amount)
	if poses == nil then
		return false, "item spawn pose unresolved"
	end
	local farmId = getPlayerFarmId()
	local fillTypeIndex = self:_resolveFillTypeIndex(step)

	runtime.questItemPending = runtime.questItemPending or {}
	local pending = { remaining = amount, items = {}, spawnPoses = poses, fillTypeIndex = fillTypeIndex, startedAt = getWallClockSec() }
	runtime.questItemPending[step.id] = pending

	local function finish()
		if pending.cancelled then
			return
		end
		if pending.remaining > 0 then
			return
		end
		-- The run may have ended while the spawn was still loading; release() clears the table.
		if runtime.questItemPending ~= nil then
			runtime.questItemPending[step.id] = nil
		end
		if #pending.items == 0 then
			debug(string.format("item spawn produced no items step=%s", tostring(step.id)))
			return
		end
		runtime.questProvisionedItems = runtime.questProvisionedItems or {}
		runtime.questProvisionedItems[step.id] = {
			stepId = step.id,
			items = pending.items,
			spawnPoses = pending.spawnPoses,
			fillTypeIndex = pending.fillTypeIndex,
		}
		debug(string.format("items ready step=%s count=%d", tostring(step.id), #pending.items))
	end

	for index, pose in ipairs(poses) do
		local data = VehicleLoadingData.new()
		if data == nil then
			pending.remaining = pending.remaining - 1
			finish()
		else
			data:setStoreItem(storeItem)
			data:setPosition(pose.x, pose.y, pose.z)
			data:setRotation(0, pose.rotationY or 0, 0)
			if VehiclePropertyState ~= nil and VehiclePropertyState.OWNED ~= nil then
				data:setPropertyState(VehiclePropertyState.OWNED)
			end
			data:setOwnerFarmId(farmId)
			data:setCustomParameter("spawnEmpty", true)
			data:load(function(_, vehicleList, loadingState)
				if pending.cancelled then
					-- The engine already created the item before this callback fired; a cancelled
					-- spawn must not leak it at the spawn area (and must not let a timeout retry
					-- register it later).
					for _, v in ipairs(vehicleList or {}) do
						if v ~= nil and v.isDeleted ~= true and type(v.delete) == "function" then
							IAsafeCall("IAQuestItemProvisioning.deleteSpawnedVehicle", v.delete, v)
						end
					end
					return
				end
				pending.remaining = pending.remaining - 1
				local okState = VehicleLoadingState == nil or loadingState == VehicleLoadingState.OK
				local item = (okState and vehicleList ~= nil) and vehicleList[1] or nil
				if item ~= nil then
					local filled, fillReason = self:_fillItem(item, pending.fillTypeIndex, step)
					if not filled and fillReason ~= nil and fillReason ~= "empty by request" then
						debug(string.format("item '%s' spawned without content (step=%s index=%d reason=%s)",
							tostring(step.itemName or step.palletFilename or step.id), tostring(step.id), index,
							tostring(fillReason)))
					end
					item.iaQuestItemId = runtime.id
					table.insert(pending.items, item)
					debug(string.format("item spawned step=%s index=%d uid=%s", tostring(step.id), index, tostring(item.uniqueId)))
				else
					debug(string.format("item spawn failed step=%s index=%d state=%s", tostring(step.id), index, tostring(loadingState)))
				end
				finish()
			end)
		end
	end

	return false, "item spawn pending"
end

--- R17: strip engine-side helpers from a loaded prop visual before it is linked under the generic
--- collision skin:
---   * collision shapes of a base-game prop i3d (named "collision"/"col") must not become part of
---     the dynamic skin body,
---   * a base-game flashlight-style visual carries a `lightNode` (spot light) that must not light up
---     the scene while the prop is lying on the ground.
--- i3d `static="true"` has no Lua getter, so the node NAME is the only stable discriminator.
local PROP_VISUAL_SKIP_NAMES = {
	collision = true,
	col = true,
	lightnode = true,
	light = true,
}

local function prunePropVisualNode(node)
	if node == nil or (entityExists ~= nil and not entityExists(node)) then
		return
	end
	local children = {}
	local count = getNumOfChildren(node)
	for index = 0, count - 1 do
		table.insert(children, getChildAt(node, index))
	end
	for _, child in ipairs(children) do
		local name = (getName ~= nil and getName(child) ~= nil) and string.lower(tostring(getName(child))) or ""
		if PROP_VISUAL_SKIP_NAMES[name] == true then
			delete(child)
		else
			prunePropVisualNode(child)
		end
	end
end

--- Link every root child of a loaded visual i3d under `parent` (after pruning) and return how many
--- were linked. Multi-root props (e.g. a cart-wheel assembly with three wheel groups) used to lose
--- all but the first child.
local function linkVisualRoots(visRoot, parent, firstOnly)
	if visRoot == nil or visRoot == 0 then
		return 0
	end
	local roots = {}
	local count = getNumOfChildren(visRoot)
	for index = 0, count - 1 do
		table.insert(roots, getChildAt(visRoot, index))
	end
	local linked = 0
	for _, rootNode in ipairs(roots) do
		prunePropVisualNode(rootNode)
		link(parent, rootNode)
		linked = linked + 1
		if firstOnly == true then
			break
		end
	end
	return linked
end

--- Verified base-game source i3d for the former mod-local "*_visual.i3d" copies. R17: those copies
--- kept their geometry in `<Shapes externalShapesFile="$data/...">`, which FS25 does NOT resolve
--- (the prop loaded WITHOUT geometry). The broken copies were removed (GIANTS TestRunner
--- EditorCheck) and the quest XMLs now name these `$data` paths directly; the table stays so
--- savegames / quest data that still carry an old "*_visual.i3d" name are redirected by file name.
--- `bench01_visual.i3d` is still shipped (own local shapes). `linkPropVisual` prunes collision
--- shapes / light nodes of the base-game i3d (prunePropVisualNode).
IAQuestItemProvisioning.PROP_VISUAL_FALLBACKS = {
	["bench01_visual.i3d"] = "$data/maps/mapEU/textures/props/bench01.i3d",
	["cartwheel_visual.i3d"] = "$data/maps/mapEU/textures/props/cartWheel.i3d",
	["cementmixer01_visual.i3d"] = "$data/maps/mapEU/textures/props/cementMixer01.i3d",
	["datastick_visual.i3d"] = "$data/handTools/brandless/flashlight/flashlight.i3d",
	["electricityhouse_visual.i3d"] = "$data/maps/mapEU/textures/buildings/electricityHouse/electricityHouse.i3d",
	["firewood_visual.i3d"] = "$data/maps/mapEU/textures/props/firewood.i3d",
	["gardenwell01_visual.i3d"] = "$data/maps/mapEU/textures/props/gardenWell01.i3d",
	["hydrant01_visual.i3d"] = "$data/maps/mapEU/textures/props/hydrant01.i3d",
	["industriallight01_visual.i3d"] = "$data/maps/mapEU/textures/props/industrialLight01.i3d",
	["logstores_visual.i3d"] = "$data/maps/mapEU/textures/props/logStores.i3d",
	["oldcart_visual.i3d"] = "$data/maps/mapEU/textures/props/oldCart.i3d",
	["residentiallight01_visual.i3d"] = "$data/maps/mapEU/textures/props/residentialLight01.i3d",
	["sawhorse_visual.i3d"] = "$data/maps/mapEU/textures/props/sawhorse.i3d",
	["scarecrow_visual.i3d"] = "$data/maps/mapEU/textures/props/scarecrow.i3d",
	["stonebollards_visual.i3d"] = "$data/maps/mapEU/textures/props/stoneBollards.i3d",
	["wheelbarrow_visual.i3d"] = "$data/maps/mapEU/textures/props/wheelBarrow.i3d",
	["woodencratesopen_visual.i3d"] = "$data/maps/mapEU/textures/props/woodenCratesOpen.i3d",
}

--- Base-game fallback path for a mod-local visual copy (nil when the file has no known source).
local function visualFallbackPath(path)
	if path == nil or path == "" then
		return nil
	end
	local base = string.lower(tostring(path)):gsub("\\", "/")
	base = base:match("([^/]+)$") or base
	return IAQuestItemProvisioning.PROP_VISUAL_FALLBACKS[base]
end

--- Count renderable Shape nodes below a loaded i3d root (recursive).
local function countVisualShapes(node)
	if node == nil or (entityExists ~= nil and not entityExists(node)) then
		return 0
	end
	local count = 0
	if getHasClassId ~= nil and getHasClassId(node, ClassIds.SHAPE) then
		count = count + 1
	end
	local childCount = getNumOfChildren(node)
	for index = 0, childCount - 1 do
		count = count + countVisualShapes(getChildAt(node, index))
	end
	return count
end

--- Load one visual i3d, prune collision/light nodes and link all its roots under `parent`.
--- @return number shapeCount (0 when the file could not be loaded or carries no geometry)
local function linkVisualFile(path, parent, firstOnly)
	if path == nil or path == "" or g_i3DManager == nil then
		return 0
	end
	local resolved = resolveDataPath(resolveItemFilename(path))
	if resolved == nil then
		return 0
	end
	local visRoot = g_i3DManager:loadSharedI3DFile(resolved, false, false)
	if visRoot == nil or visRoot == 0 then
		return 0
	end
	local shapeCount = countVisualShapes(visRoot)
	if shapeCount <= 0 then
		delete(visRoot)
		return 0
	end
	linkVisualRoots(visRoot, parent, firstOnly)
	delete(visRoot)
	return shapeCount
end

--- Link a quest prop/visual. The mod-local "*_visual.i3d" copies carry their geometry in
--- `<Shapes externalShapesFile="$data/...">`, which FS25 does NOT resolve (the engine logs
--- "Failed to open shapes file '$data/...'" and the prop would render without geometry). Those
--- files are therefore REDIRECTED to their verified base-game source i3d (PROP_VISUAL_FALLBACKS)
--- *before* loading — so the broken copy is never opened and no engine error is logged. Files
--- without a mapping (the local bench copy, base-game paths authored directly) load as authored.
--- Returns the linked shape count plus the path that was actually used.
local function linkPropVisual(path, parent, firstOnly)
	local mapped = visualFallbackPath(path)
	if mapped ~= nil then
		local mappedLinked = linkVisualFile(mapped, parent, firstOnly)
		if mappedLinked > 0 then
			return mappedLinked, mapped
		end
	end
	local linked = linkVisualFile(path, parent, firstOnly)
	if linked > 0 then
		return linked, path
	end
	return 0, nil
end

--- Resolve the world Y for a ground object: prefer the resolved pose height, else sample the terrain.
local function resolveGroundY(pose)
	local y = pose ~= nil and (pose.y or 0) or 0
	if (y == 0) and g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
		local terrainY = getTerrainHeightAtWorldPos(g_terrainNode, pose.x or 0, 0, pose.z or 0)
		if terrainY ~= nil then
			y = terrainY + 0.5
		end
	end
	return y
end

--- Spawn the step's bales (itemType="bale"). Bales are physics objects (Bale extends
--- MountableObject extends PhysicsObject), so they are created through Bale + loadFromConfigXML
--- instead of VehicleLoadingData. The call sequence matches the base game's gsBaleAdd cheat command
--- (BaleManager:consoleCommandAddBale): loadFromConfigXML(filename, x, y, z, rx, ry, rz),
--- setFillType(fillTypeIndex, true), setOwnerFarmId(farmId, true), register() — verified against
--- external_docs/baseGameScripts/objects/Bale.lua and misc/BaleManager.lua.
--- The bale config XML is resolved from <fillType> + <baleShape> via g_baleManager, with an
--- explicit <palletFilename> as fallback.
function IAQuestItemProvisioning:_provisionBales(runtime, step, context)
	if g_currentMission == nil or Bale == nil or g_baleManager == nil then
		return false, "bale spawning unavailable"
	end
	local fillTypeIndex = self:_resolveFillTypeIndex(step)
	if fillTypeIndex == nil then
		debug(string.format("bale fill type unresolved step=%s fillType=%s", tostring(step.id), tostring(step.fillType)))
		return false, "bale fill type unresolved"
	end
	local amount = math.max(1, math.floor(tonumber(step.amount) or 1))
	local poses = self:_resolveSpawnPoses(step, context, amount)
	if poses == nil then
		return false, "bale spawn pose unresolved"
	end
	local isRound = true
	if step.baleShape ~= nil and string.lower(tostring(step.baleShape)) == "square" then
		isRound = false
	end
	-- getBaleXMLFilename(fillTypeIndex, isRoundbale, width, height, length, diameter, customEnvironment):
	-- nil size params match any size (verified against external_docs/baseGameScripts/misc/BaleManager.lua).
	-- Bale steps author the semantic fill type name (grass, dryGrass, straw, silage), but the
	-- registered bale XMLs carry the windrow variants for grass/hay (GRASS_WINDROW,
	-- DRYGRASS_WINDROW). g_fillTypeManager uppercases the lookup, so "dryGrass" resolves to
	-- DRYGRASS, which no bale fill type matches. We therefore retry with the "_WINDROW" sibling
	-- and keep the index that actually matched so setFillType uses the same registered fill type.
	local filename = nil
	local baleFillTypeIndex = fillTypeIndex
	local function tryResolveBaleXml(candidateIndex)
		if candidateIndex == nil or type(g_baleManager.getBaleXMLFilename) ~= "function" then
			return false
		end
		local ok, resolved = IAsafeCall("IAQuestItemProvisioning.getBaleXMLFilename",
			g_baleManager.getBaleXMLFilename, g_baleManager, candidateIndex, isRound, nil, nil, nil, nil, nil)
		if ok and resolved ~= nil then
			filename = resolved
			baleFillTypeIndex = candidateIndex
			return true
		end
		return false
	end
	if not tryResolveBaleXml(fillTypeIndex) then
		local baseName = tostring(step.fillType or "")
		if baseName ~= "" and g_fillTypeManager ~= nil and type(g_fillTypeManager.getFillTypeIndexByName) == "function" then
			local windrowName = string.upper(baseName) .. "_WINDROW"
			local okWindrow, windrowIndex = IAsafeCall("IAQuestItemProvisioning.getFillTypeIndexByName",
				g_fillTypeManager.getFillTypeIndexByName, g_fillTypeManager, windrowName)
			if okWindrow and windrowIndex ~= nil and windrowIndex ~= fillTypeIndex then
				tryResolveBaleXml(windrowIndex)
			end
		end
	end
	if filename == nil and step.palletFilename ~= nil then
		filename = resolveDataPath(resolveItemFilename(step.palletFilename))
	end
	if filename == nil then
		debug(string.format("bale xmlFilename unresolved step=%s fillType=%s shape=%s", tostring(step.id), tostring(step.fillType), tostring(step.baleShape)))
		return false, "bale xmlFilename unresolved"
	end
	local farmId = getPlayerFarmId()
	local items = {}
	for index, pose in ipairs(poses) do
		local ok, bale = IAsafeCall("IAQuestItemProvisioning.createBale",
			Bale.new, g_currentMission:getIsServer(), g_currentMission:getIsClient())
		if not ok or bale == nil then
			debug(string.format("bale allocation failed step=%s index=%d", tostring(step.id), index))
		else
			local y = resolveGroundY(pose)
			local okLoad, loaded = IAsafeCall("IAQuestItemProvisioning.loadBale",
				bale.loadFromConfigXML, bale, filename, pose.x, y, pose.z, 0, pose.rotationY or 0, 0)
			if okLoad and loaded then
				IAsafeCall("IAQuestItemProvisioning.setBaleFillType", bale.setFillType, bale, baleFillTypeIndex, true)
				IAsafeCall("IAQuestItemProvisioning.setBaleOwnerFarmId", bale.setOwnerFarmId, bale, farmId, true)
				IAsafeCall("IAQuestItemProvisioning.registerBale", bale.register, bale)
				bale.iaQuestItemId = runtime.id
				table.insert(items, bale)
				debug(string.format("bale spawned step=%s index=%d uid=%s", tostring(step.id), index, tostring(bale.uniqueId)))
			else
				debug(string.format("bale spawn failed step=%s index=%d", tostring(step.id), index))
			end
		end
	end
	if #items == 0 then
		return false, "no bales spawned"
	end
	runtime.questProvisionedItems = runtime.questProvisionedItems or {}
	runtime.questProvisionedItems[step.id] = { stepId = step.id, items = items, spawnPoses = poses, fillTypeIndex = baleFillTypeIndex }
	debug(string.format("bales ready step=%s count=%d", tostring(step.id), #items))
	return true
end

--- Spawn the step's generic physics objects (itemType="physicsObject"). The <palletFilename> is the
--- object's i3d file (e.g. $data/maps/mapEU/textures/props/gameplay/football.i3d). Best effort:
--- the object is a plain PhysicsObject, so registration is guarded and logged on failure.
function IAQuestItemProvisioning:_provisionPhysicsObjects(runtime, step, context)
	if g_currentMission == nil or PhysicsObject == nil or g_i3DManager == nil then
		return false, "physics object spawning unavailable"
	end
	local filename = resolveItemFilename(step.palletFilename)
	if filename == nil then
		debug(string.format("physics object i3d filename unresolved step=%s", tostring(step.id)))
		return false, "physics object i3d filename unresolved"
	end
	-- loadSharedI3DFile loads from disk and does not resolve the "$data" mount.
	filename = resolveDataPath(filename)
	if filename == nil or filename == "" then
		return false, "physics object i3d filename unresolved"
	end
	local amount = math.max(1, math.floor(tonumber(step.amount) or 1))
	local poses = self:_resolveSpawnPoses(step, context, amount)
	if poses == nil then
		return false, "physics object spawn pose unresolved"
	end
	local items = {}
	for index, pose in ipairs(poses) do
		local ok, obj = IAsafeCall("IAQuestItemProvisioning.createPhysicsObject",
			function() return PhysicsObject.new(g_currentMission:getIsServer(), g_currentMission:getIsClient()) end)
		if not ok or obj == nil then
			debug(string.format("physics object allocation failed step=%s index=%d", tostring(step.id), index))
		else
			local root, sharedId = g_i3DManager:loadSharedI3DFile(filename, false, false)
			if root == nil or root == 0 then
				debug(string.format("physics object i3d load failed step=%s index=%d file=%s", tostring(step.id), index, tostring(filename)))
			else
				local nodeId = getChildAt(root, 0)
				link(getRootNode(), nodeId)
				delete(root)
				IAsafeCall("IAQuestItemProvisioning.setPhysicsObjectNode", obj.setNodeId, obj, nodeId)
				local y = resolveGroundY(pose)
				setTranslation(nodeId, pose.x, y, pose.z)
				setRotation(nodeId, 0, pose.rotationY or 0, 0)

				-- Tension belts only fasten objects that advertise the mount interface
				-- (getSupportsTensionBelts / getMeshNodes / getTensionBeltNodeId); a bare
				-- PhysicsObject has none of those, so the belt never considers it. Wire the
				-- interface up and point the belt meshes at the spawned object's visual shape
				-- nodes (the body node is nonRenderable, so collect from its children).
				local visualShapes = {}
				local function collectShapes(node)
					if node == nil then
						return
					end
					if getHasClassId(node, ClassIds.SHAPE) then
						table.insert(visualShapes, node)
					end
					local numChildren = getNumOfChildren(node)
					for i = 0, numChildren - 1 do
						collectShapes(getChildAt(node, i))
					end
				end
				for i = 0, getNumOfChildren(nodeId) - 1 do
					collectShapes(getChildAt(nodeId, i))
				end
				obj.tensionBeltMeshes = visualShapes
				obj.getSupportsTensionBelts = function() return true end
				obj.getMeshNodes = function() return obj.tensionBeltMeshes end
				obj.getTensionBeltNodeId = function() return obj.nodeId end

				-- <mass> is authored in kilograms; the physics API (setMass/getMass/getTotalMass)
				-- uses tons, so convert once here and use the ton value below. Only forced when the
				-- step authors <mass>; otherwise the object keeps its density-based behaviour (e.g.
				-- the football, which must stay light enough to kick around).
				if step.mass ~= nil then
					local mass = (tonumber(step.mass) or 0) / 1000
					-- A forced-mass physics object behaves like a square bale/pallet: mark it as a
					-- pallet so the hands tool enables the level-object (rotate flat) action.
					obj.isPallet = true
					IAsafeCall("IAQuestItemProvisioning.setObjectMass", setMass, nodeId, mass)
					-- The hands tool weighs pickable objects via getTotalMass() when present; expose
					-- the quest mass so the object is always light enough to lift without super strength.
					obj.getTotalMass = function() return mass end
					-- Stop the object from free-rolling once its mass is forced, so it rests and
					-- straps like a pallet instead of rolling off the trailer.
					IAsafeCall("IAQuestItemProvisioning.setObjectAngularDamping",
						setAngularDamping, nodeId, IAQuestItemProvisioning.PHYSICS_OBJECT_ANGULAR_DAMPING)
					IAsafeCall("IAQuestItemProvisioning.setObjectLinearDamping",
						setLinearDamping, nodeId, IAQuestItemProvisioning.PHYSICS_OBJECT_LINEAR_DAMPING)
				end

				-- Runtime-spawned physics objects must NOT go through onCreateObjectSystem (that is
				-- map-load only). The node is already in the physics world via setNodeId(), so
				-- register() (same as the base game's gsBaleAdd) is enough.
				IAsafeCall("IAQuestItemProvisioning.registerPhysicsObject", obj.register, obj)
				obj.iaQuestItemId = runtime.id
				table.insert(items, obj)
				debug(string.format("physics object spawned step=%s index=%d", tostring(step.id), index))
			end
		end
	end
	if #items == 0 then
		return false, "no physics objects spawned"
	end
	runtime.questProvisionedItems = runtime.questProvisionedItems or {}
	runtime.questProvisionedItems[step.id] = { stepId = step.id, items = items, spawnPoses = poses }
	debug(string.format("physics objects ready step=%s count=%d", tostring(step.id), #items))
	return true
end

--- Spawn the step's "prop" items (itemType="prop"): a map/building prop made hand-pickable /
--- transportable by wrapping its visuals in a generic convex collision skin. <propFilename> is the
--- prop i3d (visuals only, no collision shapes); <collisionSkin> names a convex skin from
--- IAQuestItemProvisioning.PROP_SKINS. The skin's shape becomes the dynamic rigid body; the mass is
--- forced with setMass so the object is light enough for the hands tool (<mass> overrides, kg).
function IAQuestItemProvisioning:_provisionProps(runtime, step, context)
	if g_currentMission == nil or PhysicsObject == nil or g_i3DManager == nil then
		return false, "prop spawning unavailable"
	end

	local authoredPropPath = step.propFilename or step.palletFilename
	local propPath = resolveItemFilename(authoredPropPath)
	if propPath == nil then
		debug(string.format("prop i3d filename unresolved step=%s", tostring(step.id)))
		return false, "prop i3d filename unresolved"
	end
	-- NOTE: keep the authored path for linkPropVisual() — it resolves the path itself and derives the
	-- base-game fallback from the file name (R17).

	local skinName = step.collisionSkin or "box22"
	local skin = IAQuestItemProvisioning.PROP_SKINS[skinName]
	if skin == nil then
		debug(string.format("prop collision skin unknown step=%s skin=%s", tostring(step.id), tostring(skinName)))
		return false, "prop collision skin unknown"
	end
	local skinPath = resolveDataPath(resolveItemFilename(skin.filename))
	local anchorY = tonumber(skin.anchorY) or 0

	-- <mass> is authored in kilograms; the physics API (setMass/getMass/getTotalMass) uses tons,
	-- so convert once here and use the ton value everywhere below.
	local mass = (tonumber(step.mass) or IAQuestItemProvisioning.PROP_DEFAULT_MASS_KG) / 1000

	-- Optional collision rotation (degrees, around Y) to align the skin's long axis with the prop.
	local collisionRotationY = math.rad(tonumber(step.collisionRotation) or 0)

	local amount = math.max(1, math.floor(tonumber(step.amount) or 1))
	local poses = self:_resolveSpawnPoses(step, context, amount)
	if poses == nil then
		return false, "prop spawn pose unresolved"
	end

	local items = {}
	for index, pose in ipairs(poses) do
		local ok, obj = IAsafeCall("IAQuestItemProvisioning.createPhysicsObject",
			function() return PhysicsObject.new(g_currentMission:getIsServer(), g_currentMission:getIsClient()) end)
		if not ok or obj == nil then
			debug(string.format("prop allocation failed step=%s index=%d", tostring(step.id), index))
		else
			local skinRoot = g_i3DManager:loadSharedI3DFile(skinPath, false, false)
			local bodyNode = skinRoot ~= nil and skinRoot ~= 0 and getChildAt(skinRoot, 0) or nil
			if bodyNode == nil then
				debug(string.format("prop skin i3d load failed step=%s index=%d file=%s", tostring(step.id), index, tostring(skinPath)))
			else
				link(getRootNode(), bodyNode)
				if skinRoot ~= nil and skinRoot ~= 0 then
					delete(skinRoot)
				end

				-- Attach the prop's visuals under a holder anchored to the bottom of the collision
				-- box and counter-rotated, so the visuals keep their authored orientation and sit
				-- on the ground instead of floating at the box centre.
				local holder = createTransformGroup("propVisualHolder")
				link(bodyNode, holder)
				setTranslation(holder, 0, anchorY, 0)
				if collisionRotationY ~= 0 then
					setRotation(holder, 0, -collisionRotationY, 0)
				end

				-- R17: fall back to the verified base-game source i3d when the mod-local visual copy
				-- has no geometry (its "$data" shapes file cannot be opened).
				local linkedVisuals = linkPropVisual(authoredPropPath or propPath, holder)
				local visualNode = linkedVisuals > 0 and holder or nil
				if visualNode == nil then
					debug(string.format("prop visual i3d load failed step=%s index=%d file=%s", tostring(step.id), index, tostring(propPath)))
				end

				IAsafeCall("IAQuestItemProvisioning.setPhysicsObjectNode", obj.setNodeId, obj, bodyNode)
				-- A box-collision prop behaves like a square bale/pallet: mark it as a pallet so the
				-- hands tool enables the level-object (rotate flat) action while it is carried.
				obj.isPallet = true
				local y = resolveGroundY(pose)
				setTranslation(bodyNode, pose.x, y, pose.z)
				setRotation(bodyNode, 0, (pose.rotationY or 0) + collisionRotationY, 0)
				-- setMass after addToPhysics (done by setNodeId); keeps the body below the pickup limit.
				IAsafeCall("IAQuestItemProvisioning.setObjectMass", setMass, bodyNode, mass)
				-- The hands tool weighs pickable objects via getTotalMass() when present; expose the
				-- quest mass so the object is always light enough to lift without super strength.
				obj.getTotalMass = function() return mass end

				-- Tension belts only fasten objects that advertise the mount interface
				-- (getSupportsTensionBelts / getMeshNodes / getTensionBeltNodeId); a bare
				-- PhysicsObject has none of those, so the belt never considers it. Wire the
				-- interface up and point the belt meshes at the prop's visual shape nodes.
				local visualShapes = {}
				if visualNode ~= nil then
					local function collectShapes(node)
						if node == nil then
							return
						end
						if getHasClassId(node, ClassIds.SHAPE) then
							table.insert(visualShapes, node)
						end
						local numChildren = getNumOfChildren(node)
						for i = 0, numChildren - 1 do
							collectShapes(getChildAt(node, i))
						end
					end
					collectShapes(visualNode)
				end
				obj.tensionBeltMeshes = visualShapes
				obj.getSupportsTensionBelts = function() return true end
				obj.getMeshNodes = function() return obj.tensionBeltMeshes end
				obj.getTensionBeltNodeId = function() return obj.nodeId end

				IAsafeCall("IAQuestItemProvisioning.registerPhysicsObject", obj.register, obj)
				obj.iaQuestItemId = runtime.id
				-- 3D grab marker (approach A): float a small visual above the collision centre.
				if IAQuestItemIcon ~= nil and step.showWorldMarker ~= false then
					local markerPath = resolveDataPath(resolveItemFilename(step.markerFilename or IAQuestItemIcon.DEFAULT_MARKER_FILENAME))
					obj.iaQuestMarkerNode = IAQuestItemIcon.ensure():attach(bodyNode, tonumber(step.markerHeight) or nil, markerPath)
				end
				table.insert(items, obj)
				debug(string.format("prop spawned step=%s index=%d skin=%s", tostring(step.id), index, tostring(skinName)))
			end
		end
	end
	if #items == 0 then
		return false, "no props spawned"
	end
	runtime.questProvisionedItems = runtime.questProvisionedItems or {}
	runtime.questProvisionedItems[step.id] = { stepId = step.id, items = items, spawnPoses = poses }
	debug(string.format("props ready step=%s count=%d", tostring(step.id), #items))
	return true
end

--- Spawn a small, non-physics visual item (itemType="visual"). Used for objects the player
--- carries in hand/inventory instead of loading them onto a trailer (e.g. a data stick): the
--- <propFilename> visuals are linked at the spawn pose and the step's items are marked
--- `carryable`, so reaching them marks the item as picked up (the visual is removed — it is now
--- carried) and reaching the delivery point with the player completes the delivery.
function IAQuestItemProvisioning:_provisionVisual(runtime, step, context)
	if g_currentMission == nil or g_i3DManager == nil then
		return false, "visual item spawning unavailable"
	end
	local authoredFilename = step.propFilename or step.palletFilename
	local filename = resolveDataPath(resolveItemFilename(authoredFilename))
	if filename == nil then
		debug(string.format("visual item i3d filename unresolved step=%s", tostring(step.id)))
		return false, "visual item i3d filename unresolved"
	end
	local amount = math.max(1, math.floor(tonumber(step.amount) or 1))
	local poses = self:_resolveSpawnPoses(step, context, amount)
	if poses == nil then
		return false, "visual item spawn pose unresolved"
	end

	local markerPath = nil
	if step.showWorldMarker ~= false and IAQuestItemIcon ~= nil then
		markerPath = resolveDataPath(resolveItemFilename(step.markerFilename or IAQuestItemIcon.DEFAULT_MARKER_FILENAME))
	end
	local markerHeight = tonumber(step.markerHeight) or IAQuestItemProvisioning.VISUAL_MARKER_HEIGHT_M

	local items = {}
	for index, pose in ipairs(poses) do
		-- R17: mod-local "*_visual.i3d" copies cannot open their "$data" shapes file; linkPropVisual()
		-- retries with the verified base-game source i3d and prunes collision/light nodes, so the
		-- carryable visual always renders. A carryable item is one node: link only the first root.
		local before = getNumOfChildren(getRootNode())
		local linkedShapes = linkPropVisual(authoredFilename or filename, getRootNode(), true)
		local after = getNumOfChildren(getRootNode())
		local visualNode = nil
		if linkedShapes > 0 and after > before then
			visualNode = getChildAt(getRootNode(), after - 1)
		end
		if visualNode == nil then
			debug(string.format("visual item i3d load failed step=%s index=%d file=%s", tostring(step.id), index, tostring(filename)))
		else
			local y = resolveGroundY(pose) + IAQuestItemProvisioning.VISUAL_GROUND_OFFSET_M
			setTranslation(visualNode, pose.x, y, pose.z)
			setRotation(visualNode, 0, pose.rotationY or 0, 0)

			local item = {
				nodeId = visualNode,
				position = { x = pose.x, y = y, z = pose.z },
				-- R17 evidence: the visual actually linked (the authored copy or its verified base-game
				-- fallback). The authored `*_visual.i3d` copies cannot open their `$data` shapes file.
				visualFilename = visualFallbackPath(authoredFilename or filename) or (authoredFilename or filename),
				authoredVisualFilename = authoredFilename,
			}
			-- release()/releaseStep() delete engine objects through item:delete(); a raw node needs
			-- the same interface so the visual disappears with the run.
			item.delete = function(self)
				if self.iaQuestMarkerNode ~= nil and IAQuestItemIcon ~= nil and IAQuestItemIcon.instance ~= nil then
					IAQuestItemIcon.instance:hide(self.iaQuestMarkerNode)
					self.iaQuestMarkerNode = nil
				end
				if self.nodeId ~= nil and entityExists ~= nil and entityExists(self.nodeId) then
					delete(self.nodeId)
				end
				self.nodeId = nil
				self.isDeleted = true
			end
			if markerPath ~= nil and IAQuestItemIcon ~= nil then
				item.iaQuestMarkerNode = IAQuestItemIcon.ensure():attach(visualNode, markerHeight, markerPath)
			end
			table.insert(items, item)
		end
	end
	if #items == 0 then
		return false, "no visual items spawned"
	end
	runtime.questProvisionedItems = runtime.questProvisionedItems or {}
	runtime.questProvisionedItems[step.id] = {
		stepId = step.id,
		items = items,
		spawnPoses = poses,
		carryable = true,
	}
	debug(string.format("visual items ready step=%s count=%d", tostring(step.id), #items))
	return true
end

--- Spawn a static placeable for a spawn_placeable step (e.g. a trash container). Uses
--- IAPlaceableHelper.spawnPlaceable — the same path the mod's silo spawning uses — so the object is
--- a real, non-movable game placeable instead of a physics prop the player could carry around.
--- The spawn is async; the callback stores the placeable on runtime.questProvisionedPlaceables.
--- @return boolean provided, string|nil reason
function IAQuestItemProvisioning:provisionPlaceable(runtime, step, context)
	if runtime == nil or step == nil then
		return false, "missing runtime or step"
	end
	if IAPlaceableHelper == nil or type(IAPlaceableHelper.spawnPlaceable) ~= "function" then
		return false, "IAPlaceableHelper.spawnPlaceable not available"
	end
	runtime.questProvisionedPlaceables = runtime.questProvisionedPlaceables or {}
	if runtime.questProvisionedPlaceables[step.id] ~= nil then
		return true
	end
	-- A spawn already in flight must not be re-armed every frame while the callback is pending.
	if runtime.questPlaceablePending ~= nil and runtime.questPlaceablePending[step.id] == true then
		return false, "placeable spawn pending"
	end
	runtime.questPlaceableAttempts = runtime.questPlaceableAttempts or {}
	local attempts = runtime.questPlaceableAttempts[step.id] or 0
	if attempts >= IAQuestItemProvisioning.MAX_SPAWN_ATTEMPTS then
		return false, "placeable spawn attempts exhausted"
	end
	if not self:_spawnPoseAvailable(runtime, step, context) then
		return false, "placeable spawn pose unavailable"
	end
	runtime.questPlaceableAttempts[step.id] = attempts + 1

	local filename = resolveItemFilename(step.placeableFilename or step.palletFilename)
	if filename == nil then
		debug(string.format("placeable xmlFilename unresolved step=%s", tostring(step.id)))
		return false, "placeable xmlFilename unresolved"
	end
	filename = resolveDataPath(filename)

	local pose = self:_resolvePose(step.position, context)
	if pose == nil then
		debug(string.format("placeable spawn pose unresolved step=%s", tostring(step.id)))
		return false, "placeable spawn pose unresolved"
	end
	local farmId = getPlayerFarmId()

	runtime.questPlaceablePending = runtime.questPlaceablePending or {}
	runtime.questPlaceablePending[step.id] = true
	debug(string.format("placeable spawn requested step=%s file=%s", tostring(step.id), tostring(filename)))
	IAPlaceableHelper.spawnPlaceable(filename, pose.x, pose.y or 0, pose.z, pose.rotationY or 0, farmId,
		function(placeable, errorMsg)
			if runtime.questPlaceablePending ~= nil then
				runtime.questPlaceablePending[step.id] = nil
			end
			if placeable ~= nil then
				runtime.questProvisionedPlaceables = runtime.questProvisionedPlaceables or {}
				runtime.questProvisionedPlaceables[step.id] = {
					placeable = placeable,
					despawnAfterMinutes = tonumber(step.despawnAfterMinutes) or 0,
				}
				debug(string.format("placeable spawned step=%s uid=%s despawnAfterMinutes=%s", tostring(step.id), tostring(placeable.uniqueId), tostring(step.despawnAfterMinutes)))
			else
				debug(string.format("placeable spawn failed step=%s: %s", tostring(step.id), tostring(errorMsg)))
			end
		end
	)
	return false, "placeable spawn pending"
end

--- Spawn a single "prop" item at an explicit world pose. This is the dismantle path: the movable prop
--- appears exactly where the static map object was dismantled, using the same <propFilename> visuals
--- and <collisionSkin> as a normal spawn_item prop. Registers the item under the step id so the
--- following pickup_item / deliver_item steps detect it exactly like a spawn_item batch.
--- @return table|nil the spawned item, or nil on failure
function IAQuestItemProvisioning:provisionPropAtPose(runtime, step, pose, visualFilename)
	if runtime == nil or step == nil or pose == nil then
		return nil
	end
	if g_currentMission == nil or PhysicsObject == nil or g_i3DManager == nil then
		debug("prop spawning unavailable (dismantle)")
		return nil
	end

	local propPath = resolveItemFilename(visualFilename or step.propFilename or step.palletFilename)
	if propPath == nil then
		debug(string.format("prop i3d filename unresolved step=%s", tostring(step.id)))
		return nil
	end
	propPath = resolveDataPath(propPath)

	local skinName = step.collisionSkin or "box22"
	local skin = IAQuestItemProvisioning.PROP_SKINS[skinName]
	if skin == nil then
		debug(string.format("prop collision skin unknown step=%s skin=%s", tostring(step.id), tostring(skinName)))
		return nil
	end
	local skinPath = resolveDataPath(resolveItemFilename(skin.filename))
	local anchorY = tonumber(skin.anchorY) or 0
	local mass = (tonumber(step.mass) or IAQuestItemProvisioning.PROP_DEFAULT_MASS_KG) / 1000
	local collisionRotationY = math.rad(tonumber(step.collisionRotation) or 0)

	local ok, obj = IAsafeCall("IAQuestItemProvisioning.createPhysicsObject",
		function() return PhysicsObject.new(g_currentMission:getIsServer(), g_currentMission:getIsClient()) end)
	if not ok or obj == nil then
		debug(string.format("prop allocation failed step=%s", tostring(step.id)))
		return nil
	end
	local skinRoot = g_i3DManager:loadSharedI3DFile(skinPath, false, false)
	local bodyNode = skinRoot ~= nil and skinRoot ~= 0 and getChildAt(skinRoot, 0) or nil
	if bodyNode == nil then
		debug(string.format("prop skin i3d load failed step=%s file=%s", tostring(step.id), tostring(skinPath)))
		return nil
	end
	link(getRootNode(), bodyNode)
	if skinRoot ~= nil and skinRoot ~= 0 then
		delete(skinRoot)
	end

	local holder = createTransformGroup("propVisualHolder")
	link(bodyNode, holder)
	setTranslation(holder, 0, anchorY, 0)
	if collisionRotationY ~= 0 then
		setRotation(holder, 0, -collisionRotationY, 0)
	end

	local visualNode = nil
	if propPath ~= nil and propPath ~= "" then
		-- R17: fall back to the verified base-game source i3d when a mod-local visual copy has no
		-- geometry; linkPropVisual() also prunes base-game collision/light nodes.
		local linkedShapes = linkPropVisual(visualFilename or step.propFilename or step.palletFilename or propPath, holder)
		if linkedShapes > 0 then
			visualNode = holder
		end
	end
	if visualNode == nil then
		debug(string.format("prop visual i3d load failed step=%s file=%s", tostring(step.id), tostring(propPath)))
	end

	IAsafeCall("IAQuestItemProvisioning.setPhysicsObjectNode", obj.setNodeId, obj, bodyNode)
	obj.isPallet = true
	local y = resolveGroundY(pose)
	setTranslation(bodyNode, pose.x, y, pose.z)
	setRotation(bodyNode, 0, (pose.rotationY or 0) + collisionRotationY, 0)
	IAsafeCall("IAQuestItemProvisioning.setObjectMass", setMass, bodyNode, mass)
	obj.getTotalMass = function() return mass end

	local visualShapes = {}
	if visualNode ~= nil then
		local function collectShapes(node)
			if node == nil then
				return
			end
			if getHasClassId(node, ClassIds.SHAPE) then
				table.insert(visualShapes, node)
			end
			local numChildren = getNumOfChildren(node)
			for i = 0, numChildren - 1 do
				collectShapes(getChildAt(node, i))
			end
		end
		collectShapes(visualNode)
	end
	obj.tensionBeltMeshes = visualShapes
	obj.getSupportsTensionBelts = function() return true end
	obj.getMeshNodes = function() return obj.tensionBeltMeshes end
	obj.getTensionBeltNodeId = function() return obj.nodeId end

	IAsafeCall("IAQuestItemProvisioning.registerPhysicsObject", obj.register, obj)
	obj.iaQuestItemId = runtime.id
	-- R17 evidence: the prop visual actually linked (authored copy or verified base-game fallback).
	IAsafeCall("IAQuestItemProvisioning.setPhysicsObjectVisualMetadata", function()
		obj.visualFilename = visualFallbackPath(visualFilename or step.propFilename or step.palletFilename or propPath)
			or (visualFilename or step.propFilename or step.palletFilename or propPath)
		obj.authoredVisualFilename = visualFilename or step.propFilename or step.palletFilename
	end)
	if IAQuestItemIcon ~= nil and step.showWorldMarker ~= false then
		local markerPath = resolveDataPath(resolveItemFilename(step.markerFilename or IAQuestItemIcon.DEFAULT_MARKER_FILENAME))
		obj.iaQuestMarkerNode = IAQuestItemIcon.ensure():attach(bodyNode, tonumber(step.markerHeight) or nil, markerPath)
	end

	runtime.questProvisionedItems = runtime.questProvisionedItems or {}
	-- R16 multi-object dismantle: a dismantle step may produce several props (1-4 objects). They all
	-- belong to the same item record, so pickup/deliver_to_trash checks every one of them.
	local record = runtime.questProvisionedItems[step.id]
	if record == nil or type(record.items) ~= "table" then
		record = { stepId = step.id, items = {}, spawnPoses = {} }
		runtime.questProvisionedItems[step.id] = record
	end
	table.insert(record.items, obj)
	table.insert(record.spawnPoses, pose)
	debug(string.format("prop spawned at dismantled object pose step=%s (items=%d)", tostring(step.id), #record.items))
	return obj
end

--- Delete the items spawned for one step (used when a transported prop is installed again / removed).
function IAQuestItemProvisioning:releaseStep(runtime, stepId)
	if runtime == nil or stepId == nil or runtime.questProvisionedItems == nil then
		return
	end
	local record = runtime.questProvisionedItems[stepId]
	if record ~= nil and record.items ~= nil then
		for _, item in ipairs(record.items) do
			if item ~= nil and item.isDeleted ~= true and type(item.delete) == "function" then
				IAsafeCall("IAQuestItemProvisioning.deleteSpawnedItem", function() item:delete() end)
			end
		end
	end
	runtime.questProvisionedItems[stepId] = nil
end

--- Resolve the tree-type descriptor for itemType="log" from the step's <treeType> (name), falling
--- back to the default conifer, then to the first registered tree type.
local function resolveTreeType(step)
	local treePlantManager = g_treePlantManager
	if treePlantManager == nil then
		return nil
	end
	local name = step ~= nil and step.treeType or nil
	if name ~= nil and name ~= "" and type(treePlantManager.getTreeTypeDescFromName) == "function" then
		local desc = treePlantManager:getTreeTypeDescFromName(name)
		if desc ~= nil then
			return desc
		end
		debug(string.format("log treeType unknown step=%s treeType=%s", tostring(step and step.id), tostring(name)))
	end
	if type(treePlantManager.getTreeTypeDescFromName) == "function" then
		local desc = treePlantManager:getTreeTypeDescFromName(IAQuestItemProvisioning.LOG_DEFAULT_TREE_TYPE)
		if desc ~= nil then
			return desc
		end
	end
	if treePlantManager.treeTypes ~= nil and #treePlantManager.treeTypes > 0 then
		return treePlantManager.treeTypes[1]
	end
	return nil
end

--- Spawn the step's loose logs / tree trunks (itemType="log"). Logs are split-shape tree trunks,
--- spawned through the engine's own tree-cut path (the same one gsTreeAdd uses): a tree of
--- <treeType> is loaded via TreePlantManager:loadTreeNode and then cut over two frames by the
--- engine's loadTreeTrunkDatas pipeline (cutTreeTrunkCallback), which delimb the crown and keep a
--- <logLength>-metre trunk lying along the step's heading. The resulting split shape is what log
--- trailers / tension belts and sell points treat as a real cut log. The final split-shape node id
--- is recorded so pickup/delivery detection and release() can track it.
--- This mirrors TreePlantManager:loadTreeTrunk (verified against
--- external_docs/baseGameScripts/misc/TreePlantManager.lua): loadTreeNode returns
--- (treeId, splitShapeFileId), the cut data uses framesLeft=2 / shape=treeId+2, and the engine
--- resolves "cutTreeTrunkCallback" on the data table and calls it as (data, shape, isBelow, isAbove).
function IAQuestItemProvisioning:_provisionLogs(runtime, step, context)
	local treePlantManager = g_treePlantManager
	if g_currentMission == nil or treePlantManager == nil or treePlantManager.treesData == nil then
		return false, "log spawning unavailable"
	end
	local treeTypeDesc = resolveTreeType(step)
	if treeTypeDesc == nil or treeTypeDesc.stages == nil or #treeTypeDesc.stages == 0 then
		debug(string.format("log tree type unresolved step=%s", tostring(step.id)))
		return false, "log tree type unresolved"
	end

	local amount = math.max(1, math.floor(tonumber(step.amount) or 1))
	local poses = self:_resolveSpawnPoses(step, context, amount)
	if poses == nil then
		return false, "log spawn pose unresolved"
	end

	local length = tonumber(step.logLength) or IAQuestItemProvisioning.LOG_DEFAULT_LENGTH_M
	if length < 1 then
		length = IAQuestItemProvisioning.LOG_DEFAULT_LENGTH_M
	end
	-- growthStateI is 1-based; the last stage (#stages) is the fully grown tree
	-- (verified against external_docs/baseGameScripts/misc/TreePlantManager.lua).
	local growthStateI = #treeTypeDesc.stages
	local variationIndex = 1

	runtime.questItemPending = runtime.questItemPending or {}
	local pending = { remaining = amount, items = {}, spawnPoses = poses, startedAt = getWallClockSec() }
	runtime.questItemPending[step.id] = pending

	local function finish()
		if pending.cancelled then
			return
		end
		if pending.remaining > 0 then
			return
		end
		-- The run may have ended while the shapes were still being cut; release() clears the table.
		if runtime.questItemPending ~= nil then
			runtime.questItemPending[step.id] = nil
		end
		if #pending.items == 0 then
			debug(string.format("log spawn produced no items step=%s", tostring(step.id)))
			return
		end
		runtime.questProvisionedItems = runtime.questProvisionedItems or {}
		runtime.questProvisionedItems[step.id] = { stepId = step.id, items = pending.items, spawnPoses = pending.spawnPoses }
		debug(string.format("logs ready step=%s count=%d", tostring(step.id), #pending.items))
	end

	for index, pose in ipairs(poses) do
		local y = resolveGroundY(pose)
		local dirX = math.sin(pose.rotationY or 0)
		local dirZ = math.cos(pose.rotationY or 0)

		-- The cut data mirrors TreePlantManager:loadTreeTrunk. The engine resolves the callback by
		-- the "cutTreeTrunkCallback" field of this table and calls it with the table as first arg.
		local cut = {
			framesLeft = 2,
			shape = nil,
			x = pose.x,
			y = y,
			z = pose.z,
			length = length,
			offset = 0.5,
			dirX = dirX,
			dirY = 0,
			dirZ = dirZ,
			delimb = true,
			useOnlyStump = false,
			parts = {},
		}
		cut.cutTreeTrunkCallback = function(data, shape, isBelow, isAbove)
			g_treePlantManager:addingSplitShape(shape, data.shapeBeingCut)
			table.insert(data.parts, { shape = shape, isBelow = isBelow, isAbove = isAbove })
			-- The second cut (framesLeft == 0) keeps the upper part as the final log.
			if data.framesLeft == 0 and isAbove then
				pending.remaining = pending.remaining - 1
				table.insert(pending.items, shape)
				debug(string.format("log spawned step=%s index=%d node=%d", tostring(step.id), index, shape))
				finish()
			end
		end

		local treeId, splitShapeFileId = treePlantManager:loadTreeNode(treeTypeDesc, pose.x, y, pose.z, 0, 0, 0, growthStateI, variationIndex)
		if treeId == 0 or not getFileIdHasSplitShapes(splitShapeFileId) then
			if treeId ~= 0 then
				delete(treeId)
			end
			pending.remaining = pending.remaining - 1
			debug(string.format("log tree rejected step=%s index=%d treeType=%s", tostring(step.id), index, tostring(treeTypeDesc.name)))
			finish()
		else
			cut.shape = treeId + 2
			table.insert(treePlantManager.treesData.splitTrees, {
				node = treeId,
				growthStateI = growthStateI,
				variationIndex = variationIndex,
				x = pose.x,
				y = y,
				z = pose.z,
				rx = 0,
				ry = 0,
				rz = 0,
				treeType = treeTypeDesc.index,
				splitShapeFileId = splitShapeFileId,
				hasSplitShapes = true,
			})
			table.insert(treePlantManager.loadTreeTrunkDatas, cut)
			debug(string.format("log tree queued step=%s index=%d treeType=%s length=%.1f", tostring(step.id), index, tostring(treeTypeDesc.name), length))
		end
	end

	return false, "log spawn pending"
end

--- True once every provisioned item has left its spawn spot (or was removed).
function IAQuestItemProvisioning:_allPickedUp(record)
	if record == nil or record.items == nil or #record.items == 0 then
		return false
	end
	for index, item in ipairs(record.items) do
		local pose = getItemWorldPose(item)
		if pose ~= nil then
			local spawnPose = record.spawnPoses ~= nil and record.spawnPoses[index] or nil
			local moved = spawnPose == nil or (distanceXZ(pose, spawnPose) or 0) >= IAQuestItemProvisioning.PICKUP_DISTANCE_M
			if not moved then
				return false
			end
		end
	end
	return true
end

--- True when the player arrived at the items: driving up to the pallets fulfils the pickup step, the
--- deliver step then keeps asking for the goods at the delivery point.
function IAQuestItemProvisioning:_playerReachedItems(record, pickupStep, context)
	local playerPose = context ~= nil and (context.currentPosition or context.playerPosition) or nil
	if playerPose == nil or playerPose.x == nil or playerPose.z == nil then
		return false
	end
	local threshold = IAQuestItemProvisioning.PICKUP_ARRIVAL_DISTANCE_M
	if pickupStep ~= nil and tonumber(pickupStep.goalDistanceThreshold) ~= nil then
		threshold = tonumber(pickupStep.goalDistanceThreshold)
	end
	for _, item in ipairs(record.items) do
		local pose = getItemWorldPose(item)
		if pose ~= nil then
			local dist = distanceXZ(playerPose, pose)
			if dist ~= nil and dist <= threshold then
				return true
			end
		end
	end
	return false
end

--- Deliver point pose from the run's deliver_item step (cached on the record once resolved).
function IAQuestItemProvisioning:_resolveDeliveryPose(runtime, record, context, deliveryStep)
	if record.deliveryPose ~= nil then
		return record.deliveryPose
	end
	local step = deliveryStep or self:_findItemStep(runtime, "deliver_item", record.stepId)
	local target = nil
	if step ~= nil then
		-- <deliveryPoint> wins when declared; otherwise fall back to the step's own <position>
		-- selector (e.g. brian_data_stick delivers at its `sell_point`).
		target = step.deliveryPoint or step.position
	end
	local pose = self:_resolvePose(target, context)
	if pose ~= nil then
		record.deliveryPose = pose
	end
	return pose
end

--- True once every item is at the delivery point (or gone, e.g. sold).
function IAQuestItemProvisioning:_allDelivered(runtime, record, context, deliveryStep)
	local deliveryPose = self:_resolveDeliveryPose(runtime, record, context, deliveryStep)
	-- A carryable visual item (e.g. a data stick) is not loaded onto a trailer: it is picked up
	-- and travels with the player, so the delivery completes when the player reaches the point.
	if record.carryable == true then
		if record.carried ~= true then
			return false
		end
		if deliveryPose == nil then
			return true
		end
		local playerPose = context ~= nil and (context.currentPosition or context.playerPosition) or nil
		if playerPose == nil then
			return false
		end
		local threshold = IAQuestItemProvisioning.DELIVERY_DISTANCE_M
		if deliveryStep ~= nil and tonumber(deliveryStep.goalDistanceThreshold) ~= nil then
			threshold = tonumber(deliveryStep.goalDistanceThreshold)
		end
		local dist = distanceXZ(playerPose, deliveryPose)
		return dist ~= nil and dist <= threshold
	end
	if record.items == nil or #record.items == 0 then
		-- No tracked object can block the hand-over. Reaching this after a reload means the re-link
		-- did not find the objects; _relinkSavedItems already logged that (one console line), so we
		-- do not invent a delivery here — but an intentionally empty record (qty already consumed)
		-- must not stall the step either.
		return true
	end
	if deliveryPose == nil then
		-- No delivery point declared: treat removed items (sold) as delivered.
		for _, item in ipairs(record.items) do
			if getItemWorldPose(item) ~= nil then
				return false
			end
		end
		return true
	end
	local threshold = IAQuestItemProvisioning.DELIVERY_DISTANCE_M
	if deliveryStep ~= nil and tonumber(deliveryStep.goalDistanceThreshold) ~= nil then
		threshold = tonumber(deliveryStep.goalDistanceThreshold)
	end
	local allInside = true
	for _, item in ipairs(record.items) do
		local pose = getItemWorldPose(item)
		if pose ~= nil then
			local dist = distanceXZ(pose, deliveryPose)
			if dist == nil or dist > threshold then
				allInside = false
				break
			end
		end
	end
	if allInside then
		return true
	end
	-- R40 E: with the item records re-linked after a reload (persisted uniqueIds) the object positions
	-- are authoritative, so a delivery is accepted only when the tracked items are inside the marker.
	-- No player-position fallback: standing in the marker without the goods must NOT complete the step
	-- (the earlier "tolerant" variant did exactly that). Not logged: "goods still outside" is the
	-- normal waiting state and this check runs on every quest update.
	return false
end

--- The spawn_item step whose items the current step acts on. A pickup_item / deliver_item step
--- targets the spawn step named by its <itemStepRef>; a spawn_item step targets itself. Without a
--- current step id (e.g. direct calls from the test framework) this falls back to the run's first
--- spawn_item step, preserving the single-batch behaviour.
function IAQuestItemProvisioning:_spawnStepForCurrentStep(runtime, context)
	local currentStepId = context ~= nil and (context.questStepId or context.currentStepId) or nil
	if currentStepId ~= nil and runtime ~= nil and runtime.definition ~= nil then
		for _, candidate in ipairs(runtime.definition.steps) do
			if candidate ~= nil and candidate.id == currentStepId then
				if candidate.type == "spawn_item" then
					return candidate
				end
				return self:_findSpawnStep(runtime, candidate)
			end
		end
	end
	return self:_findSpawnStep(runtime, nil)
end

--- Publish the context flags the item step handlers read. Call before executeStep.
function IAQuestItemProvisioning:populateContext(runtime, context)
	if runtime == nil or context == nil then
		return context
	end
	-- A run restored from the savegame has item uniqueIds but no live records yet; re-link before
	-- anything below reads `questProvisionedItems` so the deliver step recognises the goods in the
	-- same frame (R40 E).
	self:_relinkSavedItems(runtime)
	-- spawn_placeable steps publish the spawned static placeable (handler reads context.spawnedPlaceable).
	local currentStepId = context.questStepId or context.currentStepId
	local currentStep = nil
	if currentStepId ~= nil and runtime.definition ~= nil then
		for _, candidate in ipairs(runtime.definition.steps or {}) do
			if candidate ~= nil and candidate.id == currentStepId then
				currentStep = candidate
				break
			end
		end
	end
	if currentStep ~= nil and IAQuestItemProvisioning.isPlaceableSpawnStep(currentStep) then
		local record = runtime.questProvisionedPlaceables ~= nil and runtime.questProvisionedPlaceables[currentStep.id] or nil
		if record ~= nil and record.placeable ~= nil then
			context.spawnedPlaceable = record.placeable
		end
		return context
	end
	local spawnStep = self:_spawnStepForCurrentStep(runtime, context)
	local record = spawnStep ~= nil and IAQuestItemProvisioning.getProvisioned(runtime, spawnStep.id) or nil
	if record == nil or record.items == nil or #record.items == 0 then
		return context
	end
	context.spawnedItem = record.items[1]
	context.questItems = record.items
	local function removeGroundVisuals()
		for _, item in ipairs(record.items) do
			if item ~= nil and item.isDeleted ~= true and type(item.delete) == "function" then
				IAsafeCall("IAQuestItemProvisioning.removeGroundItemVisual", function()
					item:delete()
				end)
			end
		end
	end
	-- A savegame reload re-spawns the visual but the carried state is not persisted; the pickup
	-- step's completed state is, so re-derive "carried" from it and drop the fresh ground visual.
	if record.carryable == true and record.carried ~= true then
		local pickupStep = self:_findItemStep(runtime, "pickup_item", spawnStep.id)
		if pickupStep ~= nil and runtime.stepStates ~= nil and runtime.stepStates[pickupStep.id] == "completed" then
			record.carried = true
			removeGroundVisuals()
		end
	end
	if self:_allPickedUp(record)
		or self:_playerReachedItems(record, self:_findItemStep(runtime, "pickup_item", spawnStep.id), context) then
		context.itemPickedUp = true
	end
	-- Carryable items are picked up into the player's pocket: the ground visual disappears and from
	-- then on the delivery is tracked through the player's position.
	if context.itemPickedUp and record.carryable == true and record.carried ~= true then
		record.carried = true
		removeGroundVisuals()
	end
	local delivered = self:_allDelivered(runtime, record, context, self:_findItemStep(runtime, "deliver_item", spawnStep.id))
	if delivered then
		context.itemDelivered = true
	end
	self:_syncItemMarkers(record, context, delivered)
	return context
end

--- Show each item's grab marker only while the player is on foot, within MARKER_SHOW_DISTANCE_M
--- of the item, and the item has not been delivered yet. Loose logs are raw node ids (numbers) and
--- never carry a marker.
function IAQuestItemProvisioning:_syncItemMarkers(record, context, delivered)
	if IAQuestItemIcon == nil or IAQuestItemIcon.instance == nil or record == nil or record.items == nil then
		return
	end
	local onFoot = true
	if g_localPlayer ~= nil and type(g_localPlayer.getCurrentVehicle) == "function" then
		local ok, vehicle = IAsafeCall("IAQuestItemProvisioning.getPlayerVehicle",
			g_localPlayer.getCurrentVehicle, g_localPlayer)
		if ok and vehicle ~= nil then
			onFoot = false
		end
	elseif context ~= nil and (context.vehicle ~= nil or context.currentVehicle ~= nil or context.playerVehicle ~= nil) then
		onFoot = false
	end
	local playerPose = context ~= nil and (context.currentPosition or context.playerPosition) or nil
	if playerPose == nil and g_localPlayer ~= nil and type(g_localPlayer.getPosition) == "function" then
		local ok, px, _, pz = IAsafeCall("IAQuestItemProvisioning.getPlayerPosition",
			g_localPlayer.getPosition, g_localPlayer)
		if ok and px ~= nil then
			playerPose = { x = px, y = 0, z = pz }
		end
	end
	for _, item in ipairs(record.items) do
		if type(item) ~= "number" and item.iaQuestMarkerNode ~= nil then
			local visible = false
			if not delivered and onFoot and playerPose ~= nil and playerPose.x ~= nil and playerPose.z ~= nil then
				local pose = getItemWorldPose(item)
				if pose ~= nil then
					local dist = distanceXZ(playerPose, pose)
					visible = dist ~= nil and dist <= IAQuestItemProvisioning.MARKER_SHOW_DISTANCE_M
				end
			end
			IAQuestItemIcon.instance:setVisible(item.iaQuestMarkerNode, visible)
		end
	end
end

--- Delete every item this layer spawned for the runtime. Items are either engine objects
--- (vehicles / bales / props / physics objects, deleted via item:delete()) or loose logs, which are
--- stored as their raw split-shape node id (a number, deleted via delete(nodeId)).
-- @param finishState string|nil "completed", "failed" or "reset" (nil = unknown)
function IAQuestItemProvisioning:release(runtime, finishState)
	if runtime == nil then
		return
	end
	local records = runtime.questProvisionedItems
	if records ~= nil then
		for _, record in pairs(records) do
			if record ~= nil and record.items ~= nil then
				for _, item in ipairs(record.items) do
					if item == nil then
						-- skip
					elseif type(item) == "number" then
						if entityExists ~= nil and entityExists(item) then
							IAsafeCall("IAQuestItemProvisioning.deleteSpawnedItem", delete, item)
						end
					elseif item.isDeleted ~= true and type(item.delete) == "function" then
						IAsafeCall("IAQuestItemProvisioning.deleteSpawnedItem", function()
							item:delete()
						end)
					end
				end
			end
		end
	end
	-- Cancel every in-flight async spawn before dropping its descriptor: the load/cut callbacks
	-- can still fire after the run ended and must not touch the cleared runtime tables.
	if runtime.questItemPending ~= nil then
		for _, pending in pairs(runtime.questItemPending) do
			if pending ~= nil then
				pending.cancelled = true
			end
		end
	end
	runtime.questProvisionedItems = nil
	runtime.questItemPending = nil
	runtime.questItemAttempts = nil
	-- Saved item uniqueIds of a restored run must not be re-linked into a finished/restarted run.
	runtime.questSavedProvisionedItems = nil
	runtime.questItemRelinkDeadline = nil
	runtime.questItemRelinkReported = nil

	-- Remove static placeables spawned for spawn_placeable steps. On a completed run a placeable
	-- with <despawnAfterMinutes>N is kept for N real minutes (removed by releaseExpiredPlaceables)
	-- instead of vanishing with the rest of the quest objects.
	if runtime.questProvisionedPlaceables ~= nil then
		for _, record in pairs(runtime.questProvisionedPlaceables) do
			if record ~= nil and record.placeable ~= nil then
				local minutes = tonumber(record.despawnAfterMinutes) or 0
				if finishState == "completed" and minutes > 0 then
					local pending = IAQuestItemProvisioning._pendingPlaceableDespawns
					if pending == nil then
						pending = {}
						IAQuestItemProvisioning._pendingPlaceableDespawns = pending
					end
					pending[#pending + 1] = {
						placeable = record.placeable,
						despawnAt = getWallClockSec() + minutes * 60,
					}
					debug(string.format("placeable despawn scheduled in %d min", minutes))
				elseif IAPlaceableHelper ~= nil and type(IAPlaceableHelper.removePlaceable) == "function" then
					IAsafeCall("IAQuestItemProvisioning.removePlaceable",
						IAPlaceableHelper.removePlaceable, record.placeable)
				end
			end
		end
		runtime.questProvisionedPlaceables = nil
	end
	runtime.questPlaceablePending = nil
	runtime.questPlaceableAttempts = nil
end

--- Remove quest placeables whose despawn timer has elapsed. Called every frame from IAQuestManager.
function IAQuestItemProvisioning:releaseExpiredPlaceables()
	local pending = IAQuestItemProvisioning._pendingPlaceableDespawns
	if pending == nil or #pending == 0 then
		return
	end
	if IAPlaceableHelper == nil or type(IAPlaceableHelper.removePlaceable) ~= "function" then
		return
	end
	local now = getWallClockSec()
	local remaining = {}
	for _, entry in ipairs(pending) do
		if entry ~= nil and entry.placeable ~= nil then
			if now >= (entry.despawnAt or 0) then
				IAsafeCall("IAQuestItemProvisioning.removePlaceable",
					IAPlaceableHelper.removePlaceable, entry.placeable)
				debug("placeable despawned (timer elapsed)")
			else
				remaining[#remaining + 1] = entry
			end
		end
	end
	IAQuestItemProvisioning._pendingPlaceableDespawns = remaining
end

return IAQuestItemProvisioning
