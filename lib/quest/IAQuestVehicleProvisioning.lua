--
-- FS25 - InteractiveNeighbours - Quest Vehicle Provisioning
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 04.10.2026
-- @Version: 1.0.0.0
-- Gameplay wiring for quests that need machines (e.g. a combine). A spawn_vehicle
-- step declares how the units are provided via <vehicleSource>:
--   "own"       - use a machine the player already owns.
--   "character" - borrow the quest giver's fleet machine (existing borrow system).
--   "loan"      - simulate a dealer loan: the listed <vehicles> (combine + header +
--                 header trailer, …) are spawned in the game's vehicle shop spawn area
--                 when the quest starts, owned by the neighbour farm and borrow-granted
--                 to the player (usable but not sellable), and removed when the quest ends.
-- This module owns the engine-facing spawning/cleanup; the step handler only reports
-- whether the unit is ready, and IAQuestManager decides when to call into this layer.

IAQuestVehicleProvisioning = {}
IAQuestVehicleProvisioning._mt = Class(IAQuestVehicleProvisioning)

IAQuestVehicleProvisioning.SOURCE_OWN = "own"
IAQuestVehicleProvisioning.SOURCE_CHARACTER = "character"
IAQuestVehicleProvisioning.SOURCE_LOAN = "loan"

-- Give up after this many failed loan load attempts so a persistently broken vehicle
-- cannot retry (and log) every frame.
IAQuestVehicleProvisioning.MAX_LOAN_ATTEMPTS = 3

-- Spacing between loan units when only the map-init fallback spawn is available.
IAQuestVehicleProvisioning.LOAN_FALLBACK_PITCH_M = 14

-- Real seconds after which an in-flight loan spawn is considered stuck (no load callback) and
-- re-armed for a bounded retry instead of waiting forever.
IAQuestVehicleProvisioning.LOAN_SPAWN_TIMEOUT_SEC = 30

-- Real seconds a `vehicleSource=character` step may fail before the run is failed with a reason.
-- The availability gate keeps such quests from being offered; this guard only covers a run that was
-- force-started or whose fleet unit disappeared mid-run, so the spawn_vehicle step cannot hang.
IAQuestVehicleProvisioning.CHARACTER_PROVISION_TIMEOUT_SEC = 40

-- Verified base-game fallback pool per category for cases where the live store inventory is not
-- available or has no matching category. The category keys mirror the quest vocabulary
-- (<vehicleCategory> / <randomVehicle category="..."/>).
IAQuestVehicleProvisioning.VEHICLE_POOL = {
	tractor = {
		"data/vehicles/johndeere/series6r/series6rextralarge.xml",
		"data/vehicles/fendt/vario700/vario700.xml",
		"data/vehicles/fiat/series90/series90.xml",
		"data/vehicles/claas/arion400/arion400.xml",
	},
	tractorLarge = {
		"data/vehicles/johndeere/series8r/series8r.xml",
		"data/vehicles/johndeere/series8rx/series8rx.xml",
		"data/vehicles/challenger/mt655/mt655.xml",
	},
	tractorMedium = {
		"data/vehicles/johndeere/series6r/series6rextralarge.xml",
		"data/vehicles/fiat/series90/series90.xml",
		"data/vehicles/claas/arion400/arion400.xml",
	},
	combine = {
		"data/vehicles/claas/evion450/evion450.xml",
		"data/vehicles/fendt/series5275csl/series5275csl.xml",
		"data/vehicles/johndeere/seriess7/seriess7.xml",
		"data/vehicles/masseyferguson/mf8570/mf8570.xml",
		"data/vehicles/newholland/cr11/cr11.xml",
	},
	trailer = {
		"data/vehicles/krampe/bigBodyS750/bigBodyS750.xml",
		"data/vehicles/krone/gx520/gx520.xml",
		"data/vehicles/rudolphsohn/dk280rp/dk280rp.xml",
	},
	sprayer = {
		"data/vehicles/amazone/ux5201super/ux5201super.xml",
		"data/vehicles/berthoud/vantage4300/vantage4300.xml",
		"data/vehicles/hardi/aeon5200/aeon5200.xml",
		"data/vehicles/hardi/mega1200l/mega1200l.xml",
	},
	header = {
		"data/vehicles/claas/vario620/vario620.xml",
		"data/vehicles/johndeere/headerrd35f/headerrd35f.xml",
		"data/vehicles/newholland/fd250/fd250.xml",
	},
	cultivator = {
		"data/vehicles/amazone/cenio4000/cenio4000.xml",
		"data/vehicles/knoche/ecocultivator300/ecocultivator300.xml",
		"data/vehicles/kuhn/prolander7500/prolander7500.xml",
		"data/vehicles/vaderstad/topdown600/topdown600.xml",
	},
	seeder = {
		"data/vehicles/bednar/omega6000fl/omega6000fl.xml",
		"data/vehicles/greatplains/seeder1500/seeder1500.xml",
		"data/vehicles/horsch/avatar1225/avatar1225.xml",
		"data/vehicles/kuhn/espro6000rc/espro6000rc.xml",
	},
	fertilizer = {
		"data/vehicles/amazone/zats3200/zats3200.xml",
		"data/vehicles/amazone/zgts10001/zgts10001.xml",
	},
	manureSpreader = {
		"data/vehicles/bergmann/tsw6240w/tsw6240w.xml",
		"data/vehicles/brantner/ta12050/ta12050.xml",
	},
	slurryTank = {
		"data/vehicles/fliegl/pfw18000maxxlineplus/pfw18000maxxlineplus.xml",
	},
	plow = {
		"data/vehicles/lemken/titan18/titan18.xml",
	},
}

local LIVE_STORE_CATEGORIES = {
	tractor = { "tractorsS", "tractorsM", "tractorsL", "tractorsXL" },
	tractorLarge = { "tractorsL", "tractorsXL" },
	tractorMedium = { "tractorsM" },
	combine = { "harvesters" },
	trailer = { "trailers" },
	sprayer = { "sprayers" },
	header = { "headers" },
	cultivator = { "cultivators" },
	seeder = { "seeders" },
	fertilizer = { "fertilizerSpreaders" },
	manureSpreader = { "manureSpreaders" },
	slurryTank = { "slurryTanks" },
	plow = { "plows" },
}

--- Stable borrow-holder key of a quest run (shared with IAQuestManager). R17.
function IAQuestVehicleProvisioning.questBorrowHolderKey(runtime)
	local id = runtime ~= nil and (runtime.id or (runtime.definition ~= nil and runtime.definition.id)) or nil
	return "quest:" .. tostring(id or "?")
end

--- Stable PRNG (minimal standard LCG) so a random vehicle pick is reproducible per quest run
--- while still varying across quests/steps. Uses only Lua 5.1 arithmetic (no bitwise operators)
--- and never touches the global math.random state.
local function makeSeededRandom(seed)
	local s = math.floor(tonumber(seed) or 0) % 2147483647
	if s <= 0 then
		s = 1
	end
	return function()
		s = (s * 16807) % 2147483647
		return (s - 1) / 2147483646
	end
end

--- Stable seed for a quest/step vehicle pick: a 32-bit arithmetic FNV-1a style hash of
--- "questId|stepId" keeps a test reproducible across runs without hardcoding an index.
local function vehiclePickSeed(questId, stepId)
	local text = tostring(questId or "") .. "|" .. tostring(stepId or "")
	local seed = 2166136261
	for i = 1, #text do
		seed = (seed * 16777619 + string.byte(text, i)) % 4294967296
	end
	return seed
end

local function getLiveStoreVehiclePool(category)
	if g_storeManager == nil or type(g_storeManager.getItems) ~= "function"
		or StoreSpecies == nil or StoreSpecies.VEHICLE == nil then
		return nil
	end
	local wantedCategories = nil
	for poolCategory, storeCategories in pairs(LIVE_STORE_CATEGORIES) do
		if string.lower(tostring(poolCategory)):gsub("%s", "") == category then
			wantedCategories = storeCategories
			break
		end
	end
	if wantedCategories == nil then
		return nil
	end

	local items = g_storeManager:getItems()
	if type(items) ~= "table" then
		return nil
	end
	local categorySet = {}
	for _, storeCategory in ipairs(wantedCategories) do
		categorySet[string.lower(storeCategory)] = true
	end

	local pool, seen = {}, {}
	for _, item in ipairs(items) do
		if type(item) == "table" and item.species == StoreSpecies.VEHICLE
			and item.showInStore == true and item.isBundleItem ~= true
			and item.xmlFilename ~= nil and item.xmlFilename ~= "" then
			local unlocked = item.extraContentId == nil
			if not unlocked and g_extraContentSystem ~= nil
				and type(g_extraContentSystem.getIsItemIdUnlocked) == "function" then
				unlocked = g_extraContentSystem:getIsItemIdUnlocked(item.extraContentId) == true
			end
			if unlocked then
				local storeCategories = item.categoryNames
				if type(storeCategories) ~= "table" and item.categoryName ~= nil then
					storeCategories = { item.categoryName }
				end
				for _, storeCategory in ipairs(storeCategories or {}) do
					if categorySet[string.lower(tostring(storeCategory))] then
						local xmlFilename = tostring(item.xmlFilename)
						local key = string.lower(xmlFilename)
						if not seen[key] then
							seen[key] = true
							table.insert(pool, xmlFilename)
						end
						break
					end
				end
			end
		end
	end
	return #pool > 0 and pool or nil
end

--- Deterministic pick from the live store category, falling back to the curated pool when needed.
--- Exposed for the production audit and tests.
-- @param string category pool key (case-insensitive)
-- @param string|nil seedKey stable seed text (questId|stepId)
-- @return string|nil xmlFilename
function IAQuestVehicleProvisioning.pickVehicleFromPool(category, seedKey)
	if category == nil then
		return nil
	end
	-- Category keys are matched case-insensitively and whitespace-insensitively, so both
	-- "tractorLarge" and "tractor large" resolve to the same pool entry.
	local normalized = string.lower(tostring(category)):gsub("%s", "")
	local pool = getLiveStoreVehiclePool(normalized)
	if pool == nil then
		for key, entries in pairs(IAQuestVehicleProvisioning.VEHICLE_POOL) do
			if string.lower(tostring(key)):gsub("%s", "") == normalized
				and type(entries) == "table" and #entries > 0 then
				pool = entries
				break
			end
		end
	end
	if pool == nil or #pool == 0 then
		return nil
	end
	local rand = makeSeededRandom(vehiclePickSeed(seedKey, category))
	local index = math.floor(rand() * #pool) + 1
	return pool[index]
end

local function getWallClockSec()
	if IANeighbours ~= nil then
		return IANeighbours._wallClockSec or 0
	end
	return 0
end

--- Per-RUN seed for the random demo-machine pool (R17). The old seed was "questId|stepId" only, so
--- the same quest always picked the same machine (3× Claas Arion / JD S7 in the playtest). The seed is
--- now run identity (mission start time × wall-clock at first pick) + quest/step, computed ONCE and
--- cached on the runtime (`runtime.questVehiclePickSeed`) — so it varies between runs and stays
--- reproducible for the whole run (retries/respawns pick the same machine). Persisted by
--- IAQuestSavegame so a save/reload keeps the same pick.
--- @param IAQuestRuntime|nil runtime
--- @return string seedText
function IAQuestVehicleProvisioning.runVehicleSeed(runtime)
	if runtime == nil then
		return "noruntime|" .. tostring(math.floor(getWallClockSec() * 1000))
	end
	if runtime.questVehiclePickSeed == nil then
		local base = tonumber(runtime.startedAt) or tonumber(runtime.startedAtGameHours) or 0
		local wall = math.floor(getWallClockSec() * 1000)
		runtime.questVehiclePickSeed = (base * 7919) + wall
	end
	return tostring(runtime.questVehiclePickSeed)
end

local function lower(value)
	return IAHelper_lowerString(value)
end

local function getGameVehicles()
	if g_currentMission ~= nil and g_currentMission.vehicleSystem ~= nil then
		return g_currentMission.vehicleSystem.vehicles
	end
	return nil
end

local function getVehicleByUniqueId(uniqueId)
	if uniqueId == nil or g_currentMission == nil or g_currentMission.vehicleSystem == nil then
		return nil
	end
	local byId = g_currentMission.vehicleSystem.vehicleByUniqueId
	if byId == nil then
		return nil
	end
	return byId[uniqueId] or byId[tostring(uniqueId)]
end

local function getPlayerFarmId()
	if IABorrowAccess ~= nil and type(IABorrowAccess.getPlayerFarmId) == "function" then
		local ok, id = IAsafeCall("IAQuestVehicleProvisioning.getPlayerFarmId",
			IABorrowAccess.getPlayerFarmId)
		if ok and id ~= nil then
			return tonumber(id)
		end
	end
	if g_localPlayer ~= nil and g_localPlayer.farmId ~= nil then
		return tonumber(g_localPlayer.farmId)
	end
	return nil
end

local function getVehicleOwnerFarmId(gv)
	if gv == nil then
		return nil
	end
	local owner = nil
	if IABorrowAccess ~= nil and type(IABorrowAccess.getOwnerFarmId) == "function" then
		owner = tonumber(IABorrowAccess.getOwnerFarmId(gv))
	end
	if owner == nil and type(gv.getOwnerFarmId) == "function" then
		local ok, value = IAsafeCall("IAQuestVehicleProvisioning.getVehicleOwnerFarmId",
			gv.getOwnerFarmId, gv)
		if ok then
			owner = tonumber(value)
		end
	end
	if owner == nil then
		owner = tonumber(gv.ownerFarmId)
	end
	return owner
end

local function setVehicleOwnerFarmId(gv, ownerFarmId)
	if gv == nil then
		return
	end
	if type(gv.setOwnerFarmId) == "function" then
		IAsafeCall("IAQuestVehicleProvisioning.setVehicleOwnerFarmId",
			gv.setOwnerFarmId, gv, ownerFarmId, true)
	else
		gv.ownerFarmId = ownerFarmId
	end
end

--- Canonical original-owner registry (engine vehicle uniqueId -> pre-quest owner farm id).
--- Used by the character re-home (IAQuestVehicleProvisioning:_provisionCharacter) and persisted by
--- IAQuestSavegame so a save/reload can never lose the fleet sentinel (IABorrowAccess.NPC_FARM_ID)
--- or capture the already-re-homed farm as the "previous" owner. Idempotent: the first recorded
--- owner for a uniqueId wins.
function IAQuestVehicleProvisioning.recordOriginalOwner(runtime, vehicle, ownerFarmId)
	if runtime == nil or vehicle == nil then
		return ownerFarmId
	end
	local uid = vehicle.uniqueId ~= nil and tostring(vehicle.uniqueId) or nil
	if uid == nil then
		return ownerFarmId
	end
	runtime.questVehicleOriginalOwners = runtime.questVehicleOriginalOwners or {}
	local value = tonumber(ownerFarmId)
	if value ~= nil and runtime.questVehicleOriginalOwners[uid] == nil then
		runtime.questVehicleOriginalOwners[uid] = value
	end
	return runtime.questVehicleOriginalOwners[uid]
end

--- Resolve the pre-quest owner of a vehicle: the persisted/recorded value when present, else the
--- current owner (queried and recorded). Idempotent per vehicle uniqueId, so re-provisioning after
--- a savegame reload reuses the persisted original instead of the already-re-homed owner.
function IAQuestVehicleProvisioning.resolveOriginalOwner(runtime, vehicle)
	if runtime == nil or vehicle == nil then
		return nil
	end
	local uid = vehicle.uniqueId ~= nil and tostring(vehicle.uniqueId) or nil
	if uid ~= nil then
		runtime.questVehicleOriginalOwners = runtime.questVehicleOriginalOwners or {}
		local recorded = runtime.questVehicleOriginalOwners[uid]
		if recorded ~= nil then
			return recorded
		end
	end
	return IAQuestVehicleProvisioning.recordOriginalOwner(runtime, vehicle, getVehicleOwnerFarmId(vehicle))
end

--- Restore every recorded original owner onto its live vehicle (quest-end cleanup). Idempotent:
--- the registry is cleared after the pass, so a second release is a harmless no-op.
function IAQuestVehicleProvisioning.restoreOriginalOwners(runtime)
	if runtime == nil or runtime.questVehicleOriginalOwners == nil then
		return
	end
	for uid, ownerFarmId in pairs(runtime.questVehicleOriginalOwners) do
		local gv = getVehicleByUniqueId(uid)
		if gv ~= nil and gv.isDeleted ~= true then
			local current = getVehicleOwnerFarmId(gv)
			if current ~= ownerFarmId then
				setVehicleOwnerFarmId(gv, ownerFarmId)
			end
		end
	end
	runtime.questVehicleOriginalOwners = nil
end

--- Re-apply saved original-owner entries after a savegame reload, before re-provisioning runs.
--- A non-active run gets its vehicles restored immediately (nothing will re-home them again);
--- an active run only re-records the original so provisioning re-homes from the right value.
--- Returns the entries whose vehicle is not loaded yet (retried on a later update).
function IAQuestVehicleProvisioning.restoreSavedOriginalOwners(runtime, savedEntries)
	local remaining = {}
	if runtime == nil or savedEntries == nil then
		return remaining
	end
	runtime.questVehicleOriginalOwners = runtime.questVehicleOriginalOwners or {}
	for _, entry in ipairs(savedEntries) do
		local uid = entry ~= nil and tostring(entry.uniqueId) or nil
		local ownerFarmId = entry ~= nil and tonumber(entry.ownerFarmId) or nil
		if uid == nil or ownerFarmId == nil then
			-- invalid entry: drop
		else
			local gv = getVehicleByUniqueId(uid)
			if gv == nil then
				table.insert(remaining, entry)
			else
				if runtime.questVehicleOriginalOwners[uid] == nil then
					runtime.questVehicleOriginalOwners[uid] = ownerFarmId
				end
				if runtime.status ~= "active" and gv.isDeleted ~= true then
					local current = getVehicleOwnerFarmId(gv)
					if current ~= ownerFarmId then
						setVehicleOwnerFarmId(gv, ownerFarmId)
					end
				end
			end
		end
	end
	return remaining
end

--- Best-effort type match for player-owned vehicles (store category/type, config path, or
--- self-propelled harvester specs for combine/harvester).
local function vehicleMatchesType(vehicle, vehicleType)
	if vehicle == nil then
		return false
	end
	if vehicleType == nil or vehicleType == "" then
		return true
	end
	local want = lower(vehicleType)
	local candidates = {}
	if vehicle.storeItem ~= nil then
		if vehicle.storeItem.category ~= nil then
			table.insert(candidates, vehicle.storeItem.category)
		end
		if vehicle.storeItem.type ~= nil then
			table.insert(candidates, vehicle.storeItem.type)
		end
	end
	if vehicle.typeName ~= nil then
		table.insert(candidates, vehicle.typeName)
	end
	if vehicle.configFileName ~= nil then
		table.insert(candidates, vehicle.configFileName)
	end
	for _, candidate in ipairs(candidates) do
		local c = lower(candidate)
		if c == want or c == want .. "s" or string.find(c, want, 1, true) ~= nil then
			return true
		end
	end
	if want == "combine" or want == "harvester" then
		return vehicle.spec_combine ~= nil or vehicle.spec_harvester ~= nil
	end
	return false
end

function IAQuestVehicleProvisioning.new()
	local self = setmetatable({}, IAQuestVehicleProvisioning._mt)
	return self
end

--- True when the step asks this layer to provide a vehicle.
function IAQuestVehicleProvisioning.isProvisionStep(step)
	return step ~= nil and step.type == "spawn_vehicle" and step.vehicleSource ~= nil and step.vehicleSource ~= ""
end

--- Provisioned record for a step (or nil): { source, vehicle, iaVehicle?, uniqueId? }.
function IAQuestVehicleProvisioning.getProvisioned(runtime, stepId)
	if runtime == nil or stepId == nil or runtime.questProvisionedVehicles == nil then
		return nil
	end
	return runtime.questProvisionedVehicles[stepId]
end

--- R24 M9: true when a provision record is a dealer loan (`vehicleSource="loan"`).
function IAQuestVehicleProvisioning.isLoanRecord(record)
	return record ~= nil and record.vehicle ~= nil and record.source ~= nil
		and IAHelper_lowerString(tostring(record.source)) == IAQuestVehicleProvisioning.SOURCE_LOAN
end

--- R24 M9: does a loan record answer the selector of an attach/detach step?
--- Loose on purpose: a step that names no selector matches any loan of the run, a step that asks for
--- an "attachment" matches a loan spawned as an attachment, and a typed step compares the recorded
--- vehicleType. Never a hard filter (a wrong-but-harmless match beats a stalled step).
function IAQuestVehicleProvisioning.loanUnitMatchesStep(record, step)
	if record == nil or step == nil then
		return false
	end
	local wantType = step.vehicleType
	local wantCategory = step.attachmentCategory or step.category
	if (wantType == nil or wantType == "") and (wantCategory == nil or wantCategory == "") then
		return true
	end
	local haveType = IAHelper_lowerString(tostring(record.vehicleType or ""))
	local haveCategory = IAHelper_lowerString(tostring(record.attachmentCategory or ""))
	if haveType == "" and haveCategory == "" then
		-- Record restored from a savegame has no selector metadata; accept it rather than stalling.
		return true
	end
	if wantType ~= nil and wantType ~= "" then
		local want = IAHelper_lowerString(tostring(wantType))
		if haveType == want then
			return true
		end
		-- "attachment" is the generic implement type; a loan spawned as an implement without an
		-- authored category still answers an attachment selector.
		if want == "attachment" and haveType == "attachment" then
			return true
		end
	end
	if wantCategory ~= nil and wantCategory ~= "" then
		local want = IAHelper_lowerString(tostring(wantCategory))
		if haveCategory == want or haveType == "attachment" then
			return true
		end
	end
	return false
end

--- R24 M9: the run's own quest-loan unit an attach/detach step must operate on.
--- The stock `detach_vehicle` handler resolves its target through the neighbour fleet
--- (IAQuestBorrowReturn.collectTarget → IAQuestPositionResolver.findNeighbourVehicle), and a loan
--- machine intentionally has no fleet wrapper — `IABorrowAccess.grantLoanVehicle` grants it
--- "without fleet wrapper". The detach step of andy_demo_sprayer therefore answered "target vehicle
--- not found" and never completed. This returns a minimal unit handle (engine vehicle + the flags
--- the handlers read) for the nearest PRECEDING `vehicleSource="loan"` spawn_vehicle step whose
--- record answers the selector. Never a character borrow: those records carry `iaVehicle` and are
--- already handled by the fleet path.
--- @param IAQuestRuntime runtime
--- @param table step detach_vehicle / attach_vehicle step
--- @return table|nil { vehicle, uniqueId, isBorrowedByPlayer, isQuestLoan, type, category, stepId }
function IAQuestVehicleProvisioning.findLoanUnitForStep(runtime, step)
	if runtime == nil or step == nil or runtime.definition == nil
		or runtime.questProvisionedVehicles == nil then
		return nil
	end
	local steps = runtime.definition.steps
	if type(steps) ~= "table" then
		return nil
	end
	local index = nil
	for i, candidate in ipairs(steps) do
		if candidate ~= nil and ((candidate == step)
			or (candidate.id ~= nil and step.id ~= nil and tostring(candidate.id) == tostring(step.id))) then
			index = i
			break
		end
	end
	if index == nil then
		return nil
	end
	for i = index - 1, 1, -1 do
		local previous = steps[i]
		if previous ~= nil and previous.id ~= nil then
			local record = runtime.questProvisionedVehicles[previous.id]
			if IAQuestVehicleProvisioning.isLoanRecord(record)
				and record.vehicle.isDeleted ~= true
				and IAQuestVehicleProvisioning.loanUnitMatchesStep(record, step) then
				return {
					vehicle = record.vehicle,
					uniqueId = record.uniqueId or (record.vehicle.uniqueId ~= nil
						and tostring(record.vehicle.uniqueId) or nil),
					isBorrowedByPlayer = true,
					isQuestLoan = true,
					type = record.vehicleType,
					category = record.attachmentCategory,
					stepId = previous.id,
				}
			end
		end
	end
	return nil
end

--- XmlFilenames for a loan package. Explicit authoring wins (step <vehicles>/<xmlFilename>),
--- then a random base-game pool pick per <vehicleCategory>/<vehiclePool> (step- or quest-level
--- <randomVehicle category="..."/>), then the quest giver's fleet unit (single-unit fallback).
function IAQuestVehicleProvisioning:_resolveLoanXmlFilenames(step, runtime)
	local files = {}
	if step ~= nil and type(step.vehicles) == "table" then
		for _, selector in ipairs(step.vehicles) do
			local xmlFilename = selector ~= nil and selector.xmlFilename or nil
			if xmlFilename ~= nil and xmlFilename ~= "" then
				table.insert(files, xmlFilename)
			end
		end
	end
	if #files == 0 and step ~= nil and step.xmlFilename ~= nil and step.xmlFilename ~= "" then
		table.insert(files, step.xmlFilename)
	end
	if #files == 0 and step ~= nil then
		-- Explicit step-level pool: <vehiclePool><item>…</item></vehiclePool>.
		if type(step.vehiclePool) == "table" and #step.vehiclePool > 0 then
			files = {}
			for _, xmlFilename in ipairs(step.vehiclePool) do
				if xmlFilename ~= nil and xmlFilename ~= "" then
					table.insert(files, xmlFilename)
				end
			end
		end
	end
	if #files == 0 and step ~= nil then
		local category = step.vehicleCategory
		if category == nil or category == "" then
			category = step.questRandomVehicleCategory
		end
		if category ~= nil and category ~= "" then
			-- R17: per-run seed (see runVehicleSeed) instead of the deterministic questId|stepId.
			local seedKey = tostring(runtime ~= nil and runtime.id or step.character or "quest")
				.. "|" .. tostring(step.id)
				.. "|" .. IAQuestVehicleProvisioning.runVehicleSeed(runtime)
			local picked = IAQuestVehicleProvisioning.pickVehicleFromPool(category, seedKey)
			if picked ~= nil and picked ~= "" then
				table.insert(files, picked)
				step._iaResolvedRandomVehicle = picked
			end
		end
	end
	if #files == 0 and step ~= nil and IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.findNeighbourVehicle) == "function" then
		local _, ia = IAQuestPositionResolver.findNeighbourVehicle(step.character, step.vehicleType, step.attachmentCategory or step.category, false)
		if ia ~= nil and ia.xmlFilename ~= nil and ia.xmlFilename ~= "" then
			table.insert(files, ia.xmlFilename)
		end
	end
	return files
end

--- Shop-area poses for `count` loan units (game-standard vehicle shop spawn rectangle), spaced so
--- the units do not overlap. Falls back to the map-init safe spawn when the map has no shop area.
--- Resolve the spawn poses for a loan package. A `spawn_vehicle` loan step may author its own
--- <position> selector (e.g. the giver's vehicle-capable homebase place instead of the dealer);
--- shopSpawn/vehicleDealer keep the historic dealer shop-spawn default. Multi-unit packages under a
--- custom pose are pitched along the resolved heading so they never stack on one slot.
function IAQuestVehicleProvisioning:_resolveLoanPoses(step, context, count)
	count = math.max(1, tonumber(count) or 1)
	local poses = {}
	local runtime = context ~= nil and context.questRuntime or nil
	local authoredCustomSelector = step ~= nil and step.position ~= nil and step.position.selector ~= nil
		and string.lower(tostring(step.position.selector)) ~= "shopspawn"
		and string.lower(tostring(step.position.selector)) ~= "vehicledealer"
	local customPose = nil
	if authoredCustomSelector then
		if IAQuestPositionResolver == nil or type(IAQuestPositionResolver.resolve) ~= "function" then
			return nil
		end
		local ok, resolved = IAsafeCall("IAQuestVehicleProvisioning.resolvePosition",
			IAQuestPositionResolver.resolve, IAQuestPositionResolver, step.position, context)
		if ok and resolved ~= nil and resolved.x ~= nil and resolved.z ~= nil then
			customPose = resolved
		end
		if customPose == nil then
			-- Never silently fall back to the dealer for an authored non-shop position (R23 M3):
			-- retry until the target place (e.g. the giver's homebase) resolves.
			return nil
		end
		local baseX = customPose.x or 0
		local baseY = customPose.y or 0
		local baseZ = customPose.z or 0
		local yaw = customPose.rotationY or customPose.rotation or 0
		local forwardX = math.sin(yaw)
		local forwardZ = math.cos(yaw)
		for i = 1, count do
			local pitch = (i - 1) * IAQuestVehicleProvisioning.LOAN_FALLBACK_PITCH_M
			table.insert(poses, {
				x = baseX + forwardX * pitch,
				y = baseY,
				z = baseZ + forwardZ * pitch,
				rotationY = yaw,
			})
		end
		return poses
	end
	local useShop = IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.getShopSpawnPose) == "function"
	for i = 1, count do
		local pose = nil
		if useShop then
			pose = IAQuestPositionResolver.getShopSpawnPose(i, runtime)
		end
		if pose == nil and IAMapInitJob ~= nil and type(IAMapInitJob.getSafeSpawnPosition) == "function" then
			local ok, x, y, z, rotationY = IAsafeCall("IAQuestVehicleProvisioning.getSafeSpawnPosition",
				IAMapInitJob.getSafeSpawnPosition)
			if ok and x ~= nil then
				pose = { x = x + (i - 1) * IAQuestVehicleProvisioning.LOAN_FALLBACK_PITCH_M, y = y or 0, z = z, rotationY = rotationY or 0 }
			end
		end
		if pose == nil then
			return nil
		end
		table.insert(poses, pose)
	end
	return poses
end

--- Cached id of a real, funded non-player farm used to own loan machines. The legacy NPC
--- sentinel (IABorrowAccess.NPC_FARM_ID = 99) is not a valid farm id for g_farmManager
--- (createFarm auto-assigns the next id and ignores the requested one), so a loan car owned by
--- farm 99 cannot be refuelled: the gas station bills the vehicle's owner farm and silently
--- stops pumping when that farm does not exist (R13 refuel defect).
local loanFarmId = nil

--- Ensure a real non-player farm exists in g_farmManager with enough money to pay for fuel, and
--- return its id. Falls back to the legacy sentinel only when the farm manager is unavailable.
local function ensureLoanFarmExists()
	if loanFarmId ~= nil then
		return loanFarmId
	end
	if g_farmManager == nil then
		loanFarmId = (IABorrowAccess ~= nil and IABorrowAccess.NPC_FARM_ID) or 99
		return loanFarmId
	end
	-- Reuse the first existing non-player farm.
	for id = 2, 128 do
		if g_farmManager:getFarmById(id) ~= nil then
			loanFarmId = id
			break
		end
	end
	if loanFarmId == nil then
		-- createFarm auto-assigns the next id and returns nil, so scan for the new farm.
		IAsafeCall("IAQuestVehicleProvisioning.configureLoanFarm", function()
			g_farmManager:createFarm("AIFarm", 2, "admin")
		end)
		for id = 2, 128 do
			if g_farmManager:getFarmById(id) ~= nil then
				loanFarmId = id
				break
			end
		end
	end
	if loanFarmId == nil then
		loanFarmId = (IABorrowAccess ~= nil and IABorrowAccess.NPC_FARM_ID) or 99
		return loanFarmId
	end
	-- Give the farm a fuel budget; the gas station charges the owner farm per litre.
	local farm = g_farmManager:getFarmById(loanFarmId)
	local money = farm ~= nil and tonumber(farm.money) or 0
	if money < 10000 then
		if g_currentMission ~= nil and type(g_currentMission.addMoney) == "function" and MoneyType ~= nil then
			IAsafeCall("IAQuestVehicleProvisioning.addLoanFarmMoney",
				g_currentMission.addMoney, g_currentMission, 1000000, loanFarmId, MoneyType.OTHER)
		elseif farm ~= nil then
			IAsafeCall("IAQuestVehicleProvisioning.setLoanFarmMoney", function() farm.money = 1000000 end)
		end
	end
	return loanFarmId
end

--- Owner farm of a loan machine: the quest giver's farm when it is a real, registered farm,
--- else a funded non-player farm created/ensured by ensureLoanFarmExists.
function IAQuestVehicleProvisioning:_resolveLoanFarmId(step)
	if step ~= nil and step.character ~= nil and IANeighbours ~= nil and IANeighbours.neighbours ~= nil then
		local targetId = tonumber(step.character)
		for _, neighbour in pairs(IANeighbours.neighbours) do
			if neighbour ~= nil and neighbour.farmId ~= nil
				and (targetId == nil or tonumber(neighbour.id) == targetId) then
				local requested = tonumber(neighbour.farmId)
				if g_farmManager ~= nil and g_farmManager:getFarmById(requested) ~= nil then
					return requested
				end
			end
		end
	end
	return ensureLoanFarmExists()
end

--- Release a fleet unit from the situation it is currently registered in, so a quest can hand it
--- to the player. Ends the whole situation (the neighbour NPC that was standing next to the machine
--- goes back to the situation system) — the quest then moves the vehicle and the situation is not
--- restored (documented R16 mechanism). Idempotent and nil-safe.
--- @param ia IANeighbourVehicle
--- @return boolean true when the unit was released / the stale attribute was cleared
function IAQuestVehicleProvisioning:_releaseVehicleSituation(ia)
	if ia == nil then
		return false
	end
	if IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.releaseNeighbourVehicleForQuest) == "function" then
		local ok, _, changed = IAsafeCall("IAQuestVehicleProvisioning.releaseNeighbourVehicle",
			IAQuestPositionResolver.releaseNeighbourVehicleForQuest, ia)
		return ok and changed == true
	end
	-- Fallback for a resolver without the shared release helper (kept for load-order safety).
	local sit = ia.situation
	if sit == nil then
		local neighbour = ia.neighbour
		sit = neighbour ~= nil and neighbour.activeSituation or nil
		if sit ~= nil and ia.activeSituationId ~= nil and tostring(sit.id) ~= tostring(ia.activeSituationId) then
			sit = nil
		end
	end
	if sit ~= nil and type(sit.forceExpireAndDelete) == "function" then
		IAsafeCall("IAQuestVehicleProvisioning.deleteSituation", sit.forceExpireAndDelete, sit)
		ia.activeSituationId = nil
		ia.situation = nil
		return true
	end
	-- No live situation object (e.g. after a reload): clear the stale attribute so the unit counts
	-- as free for the quest.
	if ia.activeSituationId ~= nil then
		ia.activeSituationId = nil
		ia.situation = nil
		return true
	end
	return false
end

function IAQuestVehicleProvisioning:_provisionOwn(runtime, step, context)
	local vehicles = getGameVehicles()
	if vehicles == nil then
		return false, "vehicle system unavailable"
	end
	local playerFarmId = getPlayerFarmId()
	for _, gv in pairs(vehicles) do
		if gv ~= nil and not gv.isDeleted and vehicleMatchesType(gv, step.vehicleType) then
			local ownedByPlayer = true
			if playerFarmId ~= nil and IABorrowAccess ~= nil and type(IABorrowAccess.getOwnerFarmId) == "function" then
				ownedByPlayer = tonumber(IABorrowAccess.getOwnerFarmId(gv)) == playerFarmId
			end
			if ownedByPlayer then
				runtime.questProvisionedVehicles[step.id] = { source = IAQuestVehicleProvisioning.SOURCE_OWN, vehicle = gv }
				return true
			end
		end
	end
	return false, "no owned vehicle matched " .. tostring(step.vehicleType)
end

function IAQuestVehicleProvisioning:_provisionCharacter(runtime, step, context)
	-- The character MUST come from the step/quest scope, never from an unrelated neighbour: a
	-- missing scope would let findNeighbourVehicle fall back to the first matching vehicle on the
	-- whole map (e.g. borrowing Brian's car for Mary's quest). Prefer the step's explicit
	-- <character>, then its position's <character>, then the quest giver.
	local character = step.character
	if character == nil or character == "" then
		character = step.position ~= nil and (step.position.character or step.position.characterNumber or step.position.neighbourId) or nil
	end
	if character == nil or character == "" then
		character = context ~= nil and context.character or nil
	end
	if character == nil or character == "" then
		character = runtime.definition ~= nil and runtime.definition.character or nil
	end
	if character == nil or character == "" then
		return false, "spawn_vehicle character scope missing"
	end
	local vehicleType = step.vehicleType
	local category = step.attachmentCategory or step.category
	if IAQuestPositionResolver == nil or type(IAQuestPositionResolver.findNeighbourVehicle) ~= "function" then
		return false, "position resolver unavailable"
	end
	local neighbour, ia = IAQuestPositionResolver.findNeighbourVehicle(character, vehicleType, category, true)
	-- R16 root-cause: the free lookup above only returns *usable* units (engine vehicle present).
	-- When it returns nil, the reason can be any of
	--   * the unit is held by an active situation ("he is standing next to it" / "in use"),
	--   * it is hitched to an implement / towed by another vehicle,
	--   * an AI job is still running,
	--   * the fleet wrapper lost its engine vehicle (savegame reload / failed spawn).
	-- The old code inspected only the FIRST matching wrapper and only its situation id, so a
	-- second tractor behind a plow (or an unlinked wrapper in front of the real tractor) made
	-- `prepare_tractor` retry forever (marcus_repair_marathon, 60 s timeout). Iterate over every
	-- matching unit, release what the quest layer may release, then re-run the free lookup.
	if ia == nil and type(IAQuestPositionResolver.findNeighbourVehicleCandidates) == "function" then
		local candidates = IAQuestPositionResolver.findNeighbourVehicleCandidates(character, vehicleType, category)
		local ownReserved = {}
		for _, reserved in ipairs(runtime.questReservedVehicles or {}) do
			ownReserved[reserved] = true
		end
		for _, candidate in ipairs(candidates) do
			local unit = candidate.ia
			-- Never yank a unit another active quest already reserved; this run may only release
			-- its own units (ownReserved is populated by _reserveQuestVehicles before provisioning).
			if unit ~= nil and (unit.iaQuestReserved ~= true or ownReserved[unit] == true) then
				if unit.vehicle == nil and type(unit.ensureSpawned) == "function" then
					-- Missing engine object: re-link/re-spawn the scenario unit (throttled inside).
					IAsafeCall("IAQuestVehicleProvisioning.ensureUnitSpawned", unit.ensureSpawned, unit)
				end
				if type(IAQuestPositionResolver.releaseNeighbourVehicleForQuest) == "function" then
					IAsafeCall("IAQuestVehicleProvisioning.releaseNeighbourVehicle",
						IAQuestPositionResolver.releaseNeighbourVehicleForQuest, unit)
				end
				if unit.vehicle ~= nil and IAQuestPositionResolver.isVehicleFreeForQuest(unit) then
					neighbour, ia = candidate.neighbour, unit
					IAprintDebug("IAQuestVehicleProvisioning:_provisionCharacter",
						"released fleet unit for quest hand-over", nil, unit.vehicle, nil)
					break
				end
			end
		end
		if ia == nil then
			neighbour, ia = IAQuestPositionResolver.findNeighbourVehicle(character, vehicleType, category, true)
		end
		-- R17 (marcus_return_machine): last release attempt — the unit may be blocked by a situation
		-- whose owner wrapper is stale after a reload. findReleasableNeighbourVehicle() returns such a
		-- unit; release it once more and accept it when the release reports it free.
		if ia == nil and type(IAQuestPositionResolver.findReleasableNeighbourVehicle) == "function" then
			local relNeighbour, relUnit = IAQuestPositionResolver.findReleasableNeighbourVehicle(character, vehicleType, category)
			if relUnit ~= nil then
				local free = false
				if type(IAQuestPositionResolver.releaseNeighbourVehicleForQuest) == "function" then
					local okFree, isFree = IAsafeCall("IAQuestVehicleProvisioning.releaseNeighbourVehicle",
						IAQuestPositionResolver.releaseNeighbourVehicleForQuest, relUnit)
					free = okFree and isFree == true
				end
				if not free and relUnit.vehicle == nil and type(relUnit.ensureSpawned) == "function" then
					IAsafeCall("IAQuestVehicleProvisioning.ensureUnitSpawned", relUnit.ensureSpawned, relUnit)
					free = relUnit.vehicle ~= nil
				end
				if free then
					neighbour, ia = relNeighbour, relUnit
					IAprintDebug("IAQuestVehicleProvisioning:_provisionCharacter",
						"released a blocked fleet unit for quest hand-over (situation/attachment)", nil, relUnit.vehicle, nil)
				end
			end
		end
	end
	if ia == nil then
		-- One actionable line per step (the manager retries every frame; do not spam the log).
		runtime.questProvisionFailureReported = runtime.questProvisionFailureReported or {}
		if runtime.questProvisionFailureReported[step.id] ~= true then
			runtime.questProvisionFailureReported[step.id] = true
			local candidateCount = 0
			if type(IAQuestPositionResolver.findNeighbourVehicleCandidates) == "function" then
				candidateCount = #IAQuestPositionResolver.findNeighbourVehicleCandidates(character, vehicleType, category)
			end
			IAprintConsole("IAQuestVehicleProvisioning:_provisionCharacter", string.format(
				"IAQuestVehicleProvisioning: cannot provision step '%s' of quest '%s': giver %s has no usable %s (matching fleet units: %d)",
				tostring(step.id), tostring(runtime.id), tostring(character), tostring(vehicleType or category or "vehicle"), candidateCount))
		end
		return false, "no free fleet vehicle for character " .. tostring(character)
	end
	-- Load-order gap after a savegame reload: the fleet wrapper exists but its engine vehicle is
	-- not linked yet. Do not record a provision success the step handler could never fulfil;
	-- release the booking so the next tick re-resolves it (and no owner is touched yet).
	if ia.vehicle == nil then
		ia.iaQuestReserved = false
		if runtime.questReservedVehicles ~= nil then
			for i = #runtime.questReservedVehicles, 1, -1 do
				if runtime.questReservedVehicles[i] == ia then
					table.remove(runtime.questReservedVehicles, i)
				end
			end
		end
		return false, "fleet vehicle not linked yet"
	end
	IAprintDebug("IAQuestVehicleProvisioning:_provisionCharacter", string.format("step=%s character=%s vehicleType=%s -> neighbour=%s vehicle=%s", tostring(step.id),
		tostring(character), tostring(vehicleType), tostring(neighbour and neighbour.name or "?"), tostring(ia and ia.vehicle and ia.vehicle.configFileName or "?")), nil, ia.vehicle, nil)
	local holderKey = IAQuestVehicleProvisioning.questBorrowHolderKey(runtime)
	local holdersBefore = IABorrowAccess ~= nil and type(IABorrowAccess.getBorrowHolders) == "function"
		and IABorrowAccess.getBorrowHolders(ia.vehicle) or {}
	local hadHolderApi = IABorrowAccess ~= nil and type(IABorrowAccess.acquireBorrow) == "function"
	local hadHolder = holdersBefore[tostring(holderKey or "anonymous")] == true
	local hadOtherHolder = false
	for key, held in pairs(holdersBefore) do
		if held == true and tostring(key) ~= tostring(holderKey or "anonymous") then
			hadOtherHolder = true
			break
		end
	end
	local wasBorrowed = ia.isBorrowedByPlayer == true
	local hadBorrowRecord = false
	for _, borrowed in ipairs(runtime.questBorrowedVehicles or {}) do
		if borrowed == ia then
			hadBorrowRecord = true
			break
		end
	end
	local oldBorrowedVehicles = runtime.questBorrowedVehicles
	local oldBorrowedVehicle = runtime.questBorrowedVehicle
	local oldReservedVehicles = runtime.questReservedVehicles
	local hadReservation = false
	for _, reserved in ipairs(runtime.questReservedVehicles or {}) do
		if reserved == ia then
			hadReservation = true
			break
		end
	end
	local oldIaReserved = ia.iaQuestReserved
	local oldProvisionedVehicles = runtime.questProvisionedVehicles
	local oldProvisionedRecord = oldProvisionedVehicles ~= nil and oldProvisionedVehicles[step.id] or nil
	local originalOwnerFarmId = getVehicleOwnerFarmId(ia.vehicle)
	local originalOwners = runtime.questVehicleOriginalOwners
	local originalRecordedOwner = originalOwners ~= nil and ia.vehicle.uniqueId ~= nil
		and originalOwners[tostring(ia.vehicle.uniqueId)] or nil
	local originalPose = nil
	if IAQuestBorrowReturn ~= nil and type(IAQuestBorrowReturn.getUnitWorldPose) == "function" then
		local okPose, pose = IAsafeCall("IAQuestVehicleProvisioning.getUnitWorldPose",
			IAQuestBorrowReturn.getUnitWorldPose, ia)
		if okPose then originalPose = pose end
	end
	local poseMayHaveChanged = false
	local function rollbackCharacterProvision()
		if IABorrowAccess ~= nil and not hadHolder then
			local currentHolders = type(IABorrowAccess.getBorrowHolders) == "function"
				and IABorrowAccess.getBorrowHolders(ia.vehicle) or {}
			if currentHolders[tostring(holderKey or "anonymous")] == true then
				if type(IABorrowAccess.releaseBorrow) == "function" then
					IAsafeCall("IAQuestVehicleProvisioning.releaseBorrow",
						IABorrowAccess.releaseBorrow, ia.vehicle, holderKey)
					if wasBorrowed and not hadOtherHolder
						and type(IABorrowAccess.setBorrowedForGameVehicle) == "function"
						and ia.isBorrowedByPlayer ~= true then
						IAsafeCall("IAQuestVehicleProvisioning.setBorrowedForGameVehicle",
							IABorrowAccess.setBorrowedForGameVehicle, ia.vehicle, true)
					end
				end
			elseif not hadHolderApi and not wasBorrowed and ia.isBorrowedByPlayer == true
				and type(IABorrowAccess.setBorrowedForGameVehicle) == "function" then
				IAsafeCall("IAQuestVehicleProvisioning.setBorrowedForGameVehicle",
					IABorrowAccess.setBorrowedForGameVehicle, ia.vehicle, false)
			end
		end
		if runtime.questBorrowedVehicles ~= nil and not hadBorrowRecord then
			for i = #runtime.questBorrowedVehicles, 1, -1 do
				if runtime.questBorrowedVehicles[i] == ia then
					table.remove(runtime.questBorrowedVehicles, i)
				end
			end
		end
		if oldBorrowedVehicles == nil and runtime.questBorrowedVehicles ~= nil
			and #runtime.questBorrowedVehicles == 0 then
			runtime.questBorrowedVehicles = nil
		end
		runtime.questBorrowedVehicle = oldBorrowedVehicle
		if runtime.questReservedVehicles ~= nil and not hadReservation then
			for i = #runtime.questReservedVehicles, 1, -1 do
				if runtime.questReservedVehicles[i] == ia then
					table.remove(runtime.questReservedVehicles, i)
				end
			end
		end
		if oldReservedVehicles == nil and runtime.questReservedVehicles ~= nil
			and #runtime.questReservedVehicles == 0 then
			runtime.questReservedVehicles = nil
		end
		ia.iaQuestReserved = oldIaReserved
		if runtime.questProvisionedVehicles ~= nil then
			runtime.questProvisionedVehicles[step.id] = oldProvisionedRecord
			if oldProvisionedVehicles == nil and next(runtime.questProvisionedVehicles) == nil then
				runtime.questProvisionedVehicles = nil
			end
		end
		if originalOwnerFarmId ~= nil and getVehicleOwnerFarmId(ia.vehicle) ~= originalOwnerFarmId then
			setVehicleOwnerFarmId(ia.vehicle, originalOwnerFarmId)
		end
		if originalPose ~= nil and poseMayHaveChanged
			and not (type(ia.vehicle.getIsAIActive) == "function" and ia.vehicle:getIsAIActive())
			and type(ia.mech_teleportToPose) == "function" then
			IAsafeCall("IAQuestVehicleProvisioning.prepareVehicleForTeleport",
				function() ia:mech_prepareForTeleport() end)
			IAsafeCall("IAQuestVehicleProvisioning.restoreVehiclePose",
				function() ia:mech_teleportToPose(originalPose) end)
		end
		if ia.vehicle.uniqueId ~= nil then
			local uid = tostring(ia.vehicle.uniqueId)
			if originalOwners ~= nil then
				originalOwners[uid] = originalRecordedOwner
				if next(originalOwners) == nil and runtime.questVehicleOriginalOwners ~= nil then
					runtime.questVehicleOriginalOwners = nil
				end
			elseif runtime.questVehicleOriginalOwners ~= nil then
				runtime.questVehicleOriginalOwners[uid] = nil
				if next(runtime.questVehicleOriginalOwners) == nil then
					runtime.questVehicleOriginalOwners = nil
				end
			end
		end
	end
	ia.iaQuestReserved = true
	runtime.questReservedVehicles = runtime.questReservedVehicles or {}
	local already = false
	for _, reserved in ipairs(runtime.questReservedVehicles) do
		if reserved == ia then
			already = true
			break
		end
	end
	if not already then
		table.insert(runtime.questReservedVehicles, ia)
	end

	-- `placement=field`: the story places the machine on one of the giver's fields ("he detached
	-- there, urgent appointment"). Teleport the reserved unit to the SAME deterministic field pose
	-- the collect/goto marker resolves, so marker and reality always agree. The field pose is
	-- remembered on the record for save/reload and the audit.
	local placement = step.position ~= nil and step.position.placement or nil
	if placement ~= nil and string.lower(tostring(placement)) == "field"
		and IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.resolveGiverFieldPlacement) == "function" then
		local fieldPose = IAQuestPositionResolver.resolveGiverFieldPlacement(
			character, runtime, step.position.fallbackPlaceType or "dirt_road")
		if fieldPose ~= nil and ia.vehicle ~= nil
			and not (type(ia.vehicle.getIsAIActive) == "function" and ia.vehicle:getIsAIActive()) then
			poseMayHaveChanged = true
			IAsafeCall("IAQuestVehicleProvisioning.prepareVehicleForTeleport",
				function() ia:mech_prepareForTeleport() end)
			IAsafeCall("IAQuestVehicleProvisioning.moveVehicleToField",
				function() ia:mech_teleportToPose(fieldPose) end)
			IAprintDebug("IAQuestVehicleProvisioning:_provisionCharacter",
				string.format("step=%s placed giver vehicle uid=%s on a field at (%.1f, %.1f)",
					tostring(step.id), tostring(ia.uniqueId), tonumber(fieldPose.x), tonumber(fieldPose.z)),
				nil, ia.vehicle, nil)
		end
	end

	-- R13 refuel defect: character-borrowed fleet vehicles are spawned with the NPC sentinel
	-- farm (IABorrowAccess.NPC_FARM_ID = 99) which does not exist in g_farmManager. The fuel
	-- station bills the vehicle's owner farm and silently stops pumping when that farm does not
	-- exist, so a refuel step on a borrowed car (john_refuel_car, kyle_car_pickup_refuel) can
	-- never be satisfied. Re-home the borrowed unit to a real, existing, funded non-player farm
	-- (the same mechanism used for loan machines) and remember the previous owner in the persisted
	-- original-owner registry so the fleet sentinel is restored when the run is released — even
	-- after a savegame reload, when the already-re-homed owner would otherwise be mistaken for it.
	local previousOwnerFarmId = IAQuestVehicleProvisioning.resolveOriginalOwner(runtime, ia.vehicle)

	local farmId = self:_resolveLoanFarmId(step)
	local playerFarmId = getPlayerFarmId()
	if farmId == nil or (playerFarmId ~= nil and tonumber(farmId) == tonumber(playerFarmId)) then
		farmId = ensureLoanFarmExists()
	end
	if ia.vehicle ~= nil and farmId ~= nil and previousOwnerFarmId ~= nil and tonumber(previousOwnerFarmId) ~= tonumber(farmId) then
		if type(ia.vehicle.setOwnerFarmId) == "function" then
			IAsafeCall("IAQuestVehicleProvisioning.setVehicleOwnerFarmId",
				ia.vehicle.setOwnerFarmId, ia.vehicle, farmId)
		else
			ia.vehicle.ownerFarmId = farmId
		end
	end

	if ia.vehicle ~= nil and IAQuestBorrowReturn ~= nil
		and type(IAQuestBorrowReturn.registerBorrowedUnit) == "function" then
		local borrowed, reason = IAQuestBorrowReturn.registerBorrowedUnit(runtime, ia)
		if borrowed ~= true then
			rollbackCharacterProvision()
			return false, "cannot borrow character vehicle for step " .. tostring(step.id) .. ": " .. tostring(reason)
		end
	elseif ia.vehicle ~= nil then
		-- R17: reference-counted borrow. The run holds the unit under its quest holder key, so
		-- cancel/fail/reset can release exactly its own borrows (and a unit another owner still
		-- needs stays borrowed).
		if IABorrowAccess == nil then
			rollbackCharacterProvision()
			return false, "borrow access system unavailable for character vehicle step " .. tostring(step.id)
		end
		if type(IABorrowAccess.acquireBorrow) == "function" then
			local borrowed, reason = IABorrowAccess.acquireBorrow(ia.vehicle, holderKey)
			if borrowed ~= true then
				rollbackCharacterProvision()
				return false, "cannot borrow character vehicle for step " .. tostring(step.id) .. ": " .. tostring(reason)
			end
		elseif type(IABorrowAccess.setBorrowedForGameVehicle) == "function" then
			local borrowed, reason = IABorrowAccess.setBorrowedForGameVehicle(ia.vehicle, true)
			if borrowed ~= true then
				rollbackCharacterProvision()
				return false, "cannot borrow character vehicle for step " .. tostring(step.id) .. ": " .. tostring(reason)
			end
		else
			rollbackCharacterProvision()
			return false, "no borrow method available for character vehicle step " .. tostring(step.id)
		end
	end
	runtime.questProvisionedVehicles[step.id] = {
		source = IAQuestVehicleProvisioning.SOURCE_CHARACTER,
		vehicle = ia.vehicle,
		iaVehicle = ia,
		neighbour = neighbour,
		previousOwnerFarmId = previousOwnerFarmId,
		questFarmId = farmId,
		placement = placement,
	}
	-- A header-convoy quest needs its exact paired trailer borrowed before the hitch step starts.
	local requiresPairedTrailer = false
	for _, questStep in ipairs(runtime.definition ~= nil and runtime.definition.steps or {}) do
		if questStep ~= nil and lower(tostring(questStep.type or "")) == "attach_vehicle"
			and lower(tostring(questStep.attachmentCategory or questStep.category or "")) == "cuttertrailers" then
			requiresPairedTrailer = true
			break
		end
	end
	if lower(tostring(category or "")) == "header / cutter" and requiresPairedTrailer then
		if IAQuestBorrowReturn == nil or type(IAQuestBorrowReturn.collectTarget) ~= "function"
			or type(IAQuestBorrowReturn.registerBorrowedUnit) ~= "function" then
			rollbackCharacterProvision()
			return false, "paired header trailer borrow services unavailable"
		end
		local trailer = IAQuestBorrowReturn.collectTarget(runtime, {
			character = character,
			attachmentCategory = "cutterTrailers",
		})
		if trailer == nil then
			rollbackCharacterProvision()
			return false, "paired cutter trailer not found for header step " .. tostring(step.id)
		end
		local borrowed, reason = IAQuestBorrowReturn.registerBorrowedUnit(runtime, trailer)
		if borrowed ~= true then
			rollbackCharacterProvision()
			return false, "cannot borrow paired cutter trailer for header step " .. tostring(step.id) .. ": " .. tostring(reason)
		end
	end
	return ia.vehicle ~= nil
end

function IAQuestVehicleProvisioning:_provisionLoan(runtime, step, context)
	if g_currentMission == nil or VehicleLoadingData == nil then
		return false, "vehicle loading unavailable"
	end
	local xmlFilenames = self:_resolveLoanXmlFilenames(step, runtime)
	if #xmlFilenames == 0 then
		return false, "loan vehicle xmlFilename unresolved"
	end
	-- Guard against a spawn loop when the package persistently fails to load.
	runtime.questLoanAttempts = runtime.questLoanAttempts or {}
	local attempts = runtime.questLoanAttempts[step.id] or 0
	if attempts >= IAQuestVehicleProvisioning.MAX_LOAN_ATTEMPTS then
		return false, "loan spawn attempts exhausted"
	end

	local poses = self:_resolveLoanPoses(step, context, #xmlFilenames)
	if poses == nil then
		-- Pose resolution (including an authored non-shop position that is not ready yet) is
		-- retried without consuming the bounded load-attempt budget.
		return false, "loan spawn pose unresolved"
	end
	runtime.questLoanAttempts[step.id] = attempts + 1
	local farmId = self:_resolveLoanFarmId(step)

	runtime.questLoanPending = runtime.questLoanPending or {}
	local pending = { remaining = #xmlFilenames, vehicles = {}, startedAt = getWallClockSec() }
	runtime.questLoanPending[step.id] = pending

	local function finishPending()
		if pending.cancelled then
			return
		end
		if pending.remaining > 0 then
			return
		end
		-- release() may have torn the run down while the package was still loading.
		if runtime.questLoanPending ~= nil then
			runtime.questLoanPending[step.id] = nil
		end
		if #pending.vehicles == 0 then
			IAprintDebug("IAQuestVehicleProvisioning:_provisionLoan()", "loan package produced no vehicles", nil, nil, nil)
			return
		end
		runtime.questProvisionedVehicles = runtime.questProvisionedVehicles or {}
		runtime.questProvisionedVehicles[step.id] = {
			source = IAQuestVehicleProvisioning.SOURCE_LOAN,
			vehicle = pending.vehicles[1],
			vehicles = pending.vehicles,
			uniqueId = pending.vehicles[1] ~= nil and pending.vehicles[1].uniqueId or nil,
			-- R24 M9: the authored selector of the loan package. A later attach/detach step has to
			-- identify this unit even though a loan has no fleet wrapper (see findLoanUnitForStep).
			vehicleType = step.vehicleType,
			attachmentCategory = step.attachmentCategory or step.category,
			randomVehicleCategory = step.questRandomVehicleCategory,
			xmlFilename = step._iaResolvedRandomVehicle or step.xmlFilename,
		}
		IAprintDebug("IAQuestVehicleProvisioning:_provisionLoan()", "loan package ready (" .. tostring(#pending.vehicles) .. " units)", nil, pending.vehicles[1], nil)
	end

	for index, xmlFilename in ipairs(xmlFilenames) do
		local data = VehicleLoadingData.new()
		if data == nil then
			pending.cancelled = true
			runtime.questLoanPending[step.id] = nil
			return false, "VehicleLoadingData.new() failed"
		end
		local pose = poses[index]
		data:setFilename(xmlFilename)
		data:setPosition(pose.x, pose.y or 0, pose.z)
		data:setRotation(0, pose.rotationY or 0, 0)
		data:setOwnerFarmId(farmId)

		local asyncCallback = function(_, vehicleList, loadingState)
			if pending.cancelled or runtime.status ~= "active" then
				pending.cancelled = true
				-- The engine already created the package entries before this callback fired; a
				-- cancelled/inactive run must not leak them at the spawn area (and must not let a
				-- timeout retry register them later).
				for _, v in ipairs(vehicleList or {}) do
					if v ~= nil and v.isDeleted ~= true and type(v.delete) == "function" then
						IAsafeCall("IAQuestVehicleProvisioning.deleteVehicle", v.delete, v)
					end
				end
				return
			end
			pending.remaining = pending.remaining - 1
			local okState = VehicleLoadingState == nil or loadingState == VehicleLoadingState.OK
			if not okState or vehicleList == nil or vehicleList[1] == nil then
				IAprintDebug("IAQuestVehicleProvisioning:_provisionLoan()", "loan unit spawn failed xml=" .. tostring(xmlFilename), nil, nil, nil)
				finishPending()
				return
			end
			local gv = vehicleList[1]
			gv.iaQuestLoanId = runtime.id
			if IABorrowAccess ~= nil and type(IABorrowAccess.grantLoanVehicle) == "function" then
				IAsafeCall("IAQuestVehicleProvisioning.grantLoanVehicle",
					IABorrowAccess.grantLoanVehicle, gv)
			end
			runtime.questLoanVehicleIds = runtime.questLoanVehicleIds or {}
			table.insert(runtime.questLoanVehicleIds, tostring(gv.uniqueId))
			table.insert(pending.vehicles, gv)
			IAprintDebug("IAQuestVehicleProvisioning:_provisionLoan()", "loan unit spawned xml=" .. tostring(xmlFilename) .. " uid=" .. tostring(gv.uniqueId), nil, gv, nil)
			finishPending()
		end
		data:load(asyncCallback)
	end

	return false, "loan spawn pending"
end

--- Provision the vehicle for a spawn_vehicle step. Idempotent per step.
--- @return boolean provided, string|nil reason
function IAQuestVehicleProvisioning:provision(runtime, step, context)
	if runtime == nil or step == nil then
		return false, "missing runtime or step"
	end
	if runtime.questProvisionedVehicles == nil then
		runtime.questProvisionedVehicles = {}
	end
	if runtime.questProvisionedVehicles[step.id] ~= nil then
		return true
	end
	-- A loan stores its in-flight spawn descriptor (a table) here; any non-nil entry means
	-- the package is already loading and must not be spawned again. A descriptor that never
	-- saw its load callbacks fire within the timeout is cancelled and re-armed for a retry.
	if runtime.questLoanPending ~= nil and runtime.questLoanPending[step.id] ~= nil then
		local pending = runtime.questLoanPending[step.id]
		local startedAt = tonumber(pending and pending.startedAt) or getWallClockSec()
		if (getWallClockSec() - startedAt) >= IAQuestVehicleProvisioning.LOAN_SPAWN_TIMEOUT_SEC then
			pending.cancelled = true
			runtime.questLoanPending[step.id] = nil
		else
			return false, "loan spawn pending"
		end
	end
	local source = lower(step.vehicleSource)
	if source == IAQuestVehicleProvisioning.SOURCE_OWN then
		return self:_provisionOwn(runtime, step, context)
	elseif source == IAQuestVehicleProvisioning.SOURCE_CHARACTER then
		local provided, reason = self:_provisionCharacter(runtime, step, context)
		if not provided then
			-- R17: keep the reason on the runtime so the failure is observable (test evidence) instead
			-- of only living in one print line.
			runtime.questProvisionFailureReason = runtime.questProvisionFailureReason or {}
			runtime.questProvisionFailureReason[step.id] = tostring(reason)
		end
		if not provided and runtime.status == "active" then
			-- A force-started run (or a fleet unit that vanished mid-run) must not hang on the
			-- step forever: fail it with the provisioning reason instead of leaving a dead quest.
			runtime.questCharacterProvisionFirstAt = runtime.questCharacterProvisionFirstAt or {}
			local firstAt = runtime.questCharacterProvisionFirstAt[step.id] or getWallClockSec()
			runtime.questCharacterProvisionFirstAt[step.id] = firstAt
			if (getWallClockSec() - firstAt) >= IAQuestVehicleProvisioning.CHARACTER_PROVISION_TIMEOUT_SEC then
				if IANeighbours ~= nil and IANeighbours.questManager ~= nil
					and type(IANeighbours.questManager.failQuestUnavailable) == "function" then
					IAsafeCall("IAQuestVehicleProvisioning.failUnavailableQuest",
						IANeighbours.questManager.failQuestUnavailable, IANeighbours.questManager, runtime,
						"no usable fleet vehicle for step '" .. tostring(step.id) .. "': " .. tostring(reason))
				end
			end
		end
		return provided, reason
	elseif source == IAQuestVehicleProvisioning.SOURCE_LOAN then
		return self:_provisionLoan(runtime, step, context)
	end
	return false, "unknown vehicleSource: " .. tostring(step.vehicleSource)
end

--- Clean up every engine-side unit this layer provided for the runtime (loan despawn,
--- character borrow is returned by the manager's borrow cleanup).
function IAQuestVehicleProvisioning:release(runtime)
	if runtime == nil then
		return
	end
	if runtime.questDemoVehicleLingerUntil ~= nil then
		-- R24 M9: the deferred cleanup of a demo-machine run fires at the end of the documented
		-- linger window (IAQuestManager.QUEST_DEMO_VEHICLE_LINGER_SEC), not right after the park step.
		IAprintDebug("IAQuestVehicleProvisioning:release",
			"quest " .. tostring(runtime.id) .. " despawns its demo machine at the end of the linger window",
			nil, nil, nil)
	end
	local loanIds = runtime.questLoanVehicleIds
	if loanIds ~= nil then
		for _, uniqueId in ipairs(loanIds) do
			local gv = getVehicleByUniqueId(uniqueId)
			if gv ~= nil then
				if IABorrowAccess ~= nil and type(IABorrowAccess.revokeLoanVehicle) == "function" then
					IAsafeCall("IAQuestVehicleProvisioning.revokeLoanVehicle",
						IABorrowAccess.revokeLoanVehicle, gv)
				end
				if IABorrowAccess ~= nil and type(IABorrowAccess.ejectPlayerFromVehicleTree) == "function" then
					IAsafeCall("IAQuestVehicleProvisioning.ejectPlayerFromVehicle",
						IABorrowAccess.ejectPlayerFromVehicleTree, gv)
					IAprintDebug("IAQuestVehicleProvisioning:release",
						"ejected player before loan delete uid=" .. tostring(gv.uniqueId), nil, gv, nil)
				end
				IAsafeCall("IAQuestVehicleProvisioning.restoreVehicleAfterBorrow", function()
					gv:delete()
				end)
			end
		end
		runtime.questLoanVehicleIds = nil
	end
	-- Cancel every in-flight loan spawn before dropping its descriptor: the async load callbacks
	-- can still fire after the run ended and must not touch the cleared runtime tables.
	if runtime.questLoanPending ~= nil then
		for _, pending in pairs(runtime.questLoanPending) do
			if pending ~= nil then
				pending.cancelled = true
			end
		end
	end
	runtime.questLoanPending = nil
	runtime.questLoanAttempts = nil
	-- Restore the original owner farm of every temporarily re-homed unit (character borrow) so the
	-- general borrow system (isFleetNpcVehicle / borrow protection / sell gates) sees the same owner
	-- as before the quest started. Uses the persisted original-owner registry, which survives a
	-- save/reload; the pass clears the registry, so a double release is harmless.
	IAQuestVehicleProvisioning.restoreOriginalOwners(runtime)
	runtime.questProvisionedVehicles = nil
end

--- First loan vehicle still present for the runtime (used by the deferred cleanup distance check).
function IAQuestVehicleProvisioning.getFirstLoanVehicle(runtime)
	if runtime == nil or runtime.questLoanVehicleIds == nil then
		return nil
	end
	for _, uniqueId in ipairs(runtime.questLoanVehicleIds) do
		local gv = getVehicleByUniqueId(uniqueId)
		if gv ~= nil then
			return gv
		end
	end
	return nil
end

--- Re-attach loan vehicles restored from a savegame. Re-grants access for an active run and
--- removes loans of finished runs, so reloading cannot leave orphaned loans on the map.
--- Returns the ids that are not loaded yet (retried on a later update).
function IAQuestVehicleProvisioning.restoreLoans(runtime, savedIds)
	local remaining = {}
	if runtime == nil or savedIds == nil then
		return remaining
	end
	for _, uniqueId in ipairs(savedIds) do
		local gv = getVehicleByUniqueId(uniqueId)
		if gv == nil then
			table.insert(remaining, uniqueId)
		elseif runtime.status == "active" then
			gv.iaQuestLoanId = runtime.id
			if IABorrowAccess ~= nil and type(IABorrowAccess.grantLoanVehicle) == "function" then
				IAsafeCall("IAQuestVehicleProvisioning.grantLoanVehicle",
					IABorrowAccess.grantLoanVehicle, gv)
			end
			runtime.questLoanVehicleIds = runtime.questLoanVehicleIds or {}
			table.insert(runtime.questLoanVehicleIds, uniqueId)
			-- Re-create the provisioned record so the loan step is not spawned a second time.
			if runtime.questProvisionedVehicles == nil then
				runtime.questProvisionedVehicles = {}
			end
			if runtime.definition ~= nil and runtime.definition.steps ~= nil then
				for _, step in ipairs(runtime.definition.steps) do
					if IAQuestVehicleProvisioning.isProvisionStep(step)
						and IAHelper_lowerString(step.vehicleSource) == IAQuestVehicleProvisioning.SOURCE_LOAN
						and runtime.questProvisionedVehicles[step.id] == nil then
						runtime.questProvisionedVehicles[step.id] = { source = IAQuestVehicleProvisioning.SOURCE_LOAN, vehicle = gv, vehicles = { gv }, uniqueId = uniqueId }
						break
					end
				end
			end
		else
			if IABorrowAccess ~= nil and type(IABorrowAccess.revokeLoanVehicle) == "function" then
				IAsafeCall("IAQuestVehicleProvisioning.revokeLoanVehicle",
					IABorrowAccess.revokeLoanVehicle, gv)
			end
			if IABorrowAccess ~= nil and type(IABorrowAccess.ejectPlayerFromVehicleTree) == "function" then
				IAsafeCall("IAQuestVehicleProvisioning.ejectPlayerFromVehicle",
					IABorrowAccess.ejectPlayerFromVehicleTree, gv)
				IAprintDebug("IAQuestVehicleProvisioning.restoreLoans",
					"ejected player before orphan loan delete uid=" .. tostring(gv.uniqueId), nil, gv, nil)
			end
			IAsafeCall("IAQuestVehicleProvisioning.restoreVehicleAfterBorrow", function()
				gv:delete()
			end)
		end
	end
	return remaining
end

return IAQuestVehicleProvisioning
