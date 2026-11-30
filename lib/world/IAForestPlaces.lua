--
-- IAForestPlaces.lua — world/places scan for real forests, plus a usable spot inside them.
--
-- Owns everything the `forest` position selector needs (moved out of
-- `lib/quest/IAQuestPositionResolver.lua`, where a world/places concern did not belong — see
-- docs/architecture.md §1: world, places and farmland live in `lib/world/`):
--
--   * getChunks(options)  — 50 m cell grid over the map, tree density per cell through the engine
--                           tree broadphase, water / border / slope filters, deterministic
--                           ordering, per-session cache and scan statistics.
--   * findSpot(chunk)     — a concrete, *usable* spawn/deliver pose inside a chunk: flat enough,
--                           really among trees, away from the map border (not merely the cell
--                           centre; the centre is the documented last-resort fallback).
--   * describeScan(stats) — one-line human-readable verdict (`iaForestCheck`, tests, debug logs).
--   * invalidateCache()   — drop the cached scan.
--
-- Everything is nil-safe and pcall-guarded: a runtime/map without the tree or terrain API returns
-- `nil, reason` (or skips that single filter) instead of throwing.
--

IAForestPlaces = IAForestPlaces or {}

-- ── Tunables ────────────────────────────────────────────────────────────────────────────────

--- Side length (m) of one forest cell. A cell is the query window for the tree count, i.e. "how
--- many trees stand in a 50 m x 50 m area".
IAForestPlaces.CELL_SIZE_M = 50

--- Trees required in one CELL_SIZE_M x CELL_SIZE_M cell for it to count as forest.
--- 30 (user instruction: "for defining places for quests in the woods, use the iaForestCheck with a
--- threshold of 30"). Reference from mapUS (2048 m): the densest 50 m cell holds 49 trees, mean
--- 8.2 trees/cell, 1140 of 1600 cells carry at least one tree — so 30 is reachable on a normal
--- wooded map while still demanding a real stand rather than a lone tree row.
IAForestPlaces.MIN_TREES = 30

--- Vertical half extent (m) of the tree query box, measured QUERY_HEIGHT_OFFSET_M above the
--- sampled terrain height: tall enough to cut every trunk, low enough to stay a cheap query.
--- Verified against the map inventory (mapUS: 13198 colliders seen vs. 13039 tree instances).
IAForestPlaces.QUERY_HALF_HEIGHT_M = 6
IAForestPlaces.QUERY_HEIGHT_OFFSET_M = 2

--- A cell counts as water when its terrain lies more than this below a water plane's level (m).
IAForestPlaces.WATER_TOLERANCE_M = 0.5

--- Minimum distance (m) every part of a candidate cell must keep from the map border.
--- STRICTER READING (documented decision): the WHOLE CELL must lie inside
--- `bounds - MIN_BORDER_DISTANCE_M`, not just its centre, so a spawn/deliver point derived from the
--- cell can never sit near the edge of the world. 150 m is comfortably outside the trimmed outer
--- band of the FS maps (map boundaries, decorative border forest, water ring) while still leaving
--- 1156 of 1600 cells usable on a 2048 m map (see docs/architecture.md §15).
IAForestPlaces.MIN_BORDER_DISTANCE_M = 150

--- Slope filter: SLOPE_GRID x SLOPE_GRID terrain heights, sampled every
--- (2 * SLOPE_SAMPLE_HALF_EXTENT_M / (SLOPE_GRID - 1)) m around the candidate point, i.e. 5 x 5
--- samples every 5 m over a 20 m x 20 m footprint (≈ the ground a tractor + trailer, or a load
--- waiting to be picked up, occupies).
IAForestPlaces.SLOPE_GRID = 5
IAForestPlaces.SLOPE_SAMPLE_HALF_EXTENT_M = 10

--- Reject a cell/spot when `max(height) - min(height)` over that footprint exceeds this many metres.
--- 3.0 m across 20 m is a 15 % grade ≈ 8.5°: a normal forest floor (rolling, ≤ 5 % ≈ 1 m) passes
--- with a wide margin, while a hillside (≥ 15 % — where a parked trailer slides, implements tilt and
--- a placed pallet visibly floats) is rejected. Exposed in `stats.maxSlopeHeightDelta` so the value
--- can be tuned against real measurements.
IAForestPlaces.MAX_HEIGHT_DELTA_M = 3.0

-- ── Documented fallback (maps with no cell at MIN_TREES) ─────────────────────────────────────
-- When NO cell reaches MIN_TREES, the scan returns the FALLBACK_TOP_N densest cells (treeCount desc,
-- then x, then z — deterministic) instead of nil, so a `forest` step is never left without a target.
-- A fallback cell still has to hold FALLBACK_MIN_TREES trees; only when even that is impossible (a
-- nearly treeless map) does the scan fall back to the densest cells that hold any tree at all
-- (`fallback = "densest-weak"`). Both cases are reported in `stats.thresholdMet` / `stats.fallback`.
IAForestPlaces.FALLBACK_TOP_N = 5
IAForestPlaces.FALLBACK_MIN_TREES = 10

-- ── Spot search (findSpot) ───────────────────────────────────────────────────────────────────
--- SPOT_GRID x SPOT_GRID candidate points per chunk, placed at i/(SPOT_GRID+1) of the cell on each
--- axis: 5 x 5 points, 8.3 m apart, at least 8.3 m away from the cell edge.
IAForestPlaces.SPOT_GRID = 5
--- Half size (m) of the local tree probe box around a candidate point (25 m x 25 m window): a spot
--- only qualifies when trees actually stand around it, not just somewhere in the chunk.
IAForestPlaces.SPOT_PROBE_HALF_SIZE_M = 12.5
--- Trees required in that probe box for a candidate to count as "among trees".
--- mapUS reference: 8.2 trees / 2500 m² mean → ~2 expected in a 25 m x 25 m box, so 2 keeps sparse
--- wooded cells usable while a candidate in a clearing/field inside the cell still fails.
IAForestPlaces.SPOT_MIN_TREES = 2

-- ── Module state ────────────────────────────────────────────────────────────────────────────

--- Cached default scan: { key = mapId|savegameDirectory|terrainSize, signature, chunks, stats }.
IAForestPlaces._scanCache = nil
--- Reasons already logged once (never once per frame).
local warnedOnce = {}

local function warnOnce(source, key, message)
	local cacheKey = tostring(source) .. "|" .. tostring(key)
	if warnedOnce[cacheKey] == true then
		return
	end
	warnedOnce[cacheKey] = true
	if type(IAprintDebug) == "function" then
		IAprintDebug(source, message, nil, nil, nil)
	end
end

local function debugLog(source, message)
	if type(IAprintDebug) == "function" then
		IAprintDebug(source, message, nil, nil, nil)
	end
end

-- ── Engine access helpers (all nil-safe / pcall-guarded) ────────────────────────────────────

--- Overlap-callback target for the tree query. Tolerates both engine conventions
--- (`target:overlapCollectorCallback(nodeId)`, which is what IADebugDraw.lua relies on, and
--- `target.overlapCollectorCallback(nodeId)`); only the hit count is needed here.
--- @return table collector with a `count` field
local function newOverlapCollector()
	local bucket = { count = 0 }
	bucket.overlapCollectorCallback = function(a, b)
		local nodeId = b ~= nil and b or a
		if type(nodeId) == "number" then
			bucket.count = bucket.count + 1
		end
		return true
	end
	return bucket
end

--- True when the engine exposes the terrain height API.
--- @return boolean
local function hasTerrainHeightApi()
	return g_terrainNode ~= nil and type(getTerrainHeightAtWorldPos) == "function"
end

--- Terrain height at a world position (nil when the terrain API is unavailable).
--- @param number x
--- @param number z
--- @return number|nil y
local function getTerrainY(x, z)
	if not hasTerrainHeightApi() then
		return nil
	end
	local ok, terrainY = IAsafeCall("IAForestPlaces.getTerrainHeight",
		getTerrainHeightAtWorldPos, g_terrainNode, x, 0, z)
	if ok and type(terrainY) == "number" then
		return terrainY
	end
	return nil
end

--- Map size in metres (`g_currentMission.terrainSize`, engine `getTerrainSize()`, default 2048).
--- Named `getMapTerrainSize` on purpose: a local named `getTerrainSize` would shadow the engine
--- global used for the fallback lookup.
--- @return number
local function getMapTerrainSize()
	local mission = g_currentMission
	local size = mission ~= nil and tonumber(mission.terrainSize) or nil
	if size == nil and type(getTerrainSize) == "function" then
		local ok, value = IAsafeCall("IAForestPlaces.getTerrainSize", getTerrainSize)
		if ok then
			size = tonumber(value)
		end
	end
	if size == nil or size <= 0 then
		size = 2048
	end
	return size
end

--- World rectangle of the map terrain. FS maps are centred on the world origin (a 2 km map spans
--- -1024..+1024), so a grid must start at the bounds' minimum, never at 0. Prefers the mod's own
--- `getTerrainBoundsRect()` (IAHelper.lua:957, mission.mapWidth/mapHeight + terrain root node
--- translation) and falls back to the terrain size around the origin.
--- @return table bounds { minX, maxX, minZ, maxZ }
local function getBounds()
	if type(getTerrainBoundsRect) == "function" then
		local ok, bounds = IAsafeCall("IAForestPlaces.getTerrainBoundsRect", getTerrainBoundsRect)
		if ok and type(bounds) == "table" and bounds.minX ~= nil and bounds.maxX ~= nil
			and bounds.minZ ~= nil and bounds.maxZ ~= nil then
			return bounds
		end
	end
	local half = getMapTerrainSize() * 0.5
	return { minX = -half, maxX = half, minZ = -half, maxZ = half }
end

--- Count the trees whose colliders intersect the given world box.
--- @param number minX
--- @param number maxX
--- @param number minZ
--- @param number maxZ
--- @param number|nil terrainY ground height at the box centre
--- @return number|nil count, string|nil reason
local function countTreesInBox(minX, maxX, minZ, maxZ, terrainY)
	if type(overlapBox) ~= "function" then
		return nil, "overlapBox unavailable"
	end
	if CollisionFlag == nil or CollisionFlag.TREE == nil then
		return nil, "CollisionFlag.TREE unavailable"
	end
	local halfX = math.max(1, (maxX - minX) * 0.5)
	local halfZ = math.max(1, (maxZ - minZ) * 0.5)
	local halfY = IAForestPlaces.QUERY_HALF_HEIGHT_M
	local cx = (minX + maxX) * 0.5
	local cz = (minZ + maxZ) * 0.5
	local cy = (tonumber(terrainY) or 0) + IAForestPlaces.QUERY_HEIGHT_OFFSET_M
	local collector = newOverlapCollector()
	local ok = IAsafeCall("IAForestPlaces.hasTreeOverlap", overlapBox, cx, cy, cz, 0, 0, 0, halfX, halfY, halfZ,
		"overlapCollectorCallback", collector, CollisionFlag.TREE)
	if not ok then
		return nil, "tree overlap query failed"
	end
	return collector.count or 0
end

--- Water planes of the map's shallow-water simulation as world spheres.
--- @return table planes list of { x, y, z, r }
--- @return boolean available false when the runtime exposes no water planes
local function collectWaterPlanes()
	local planes = {}
	local mission = g_currentMission
	local simulation = mission ~= nil and mission.shallowWaterSimulation or nil
	local raw = simulation ~= nil and simulation.waterPlanes or nil
	if type(raw) ~= "table" or type(getShapeWorldBoundingSphere) ~= "function" then
		return planes, false
	end
	for _, entry in pairs(raw) do
		local node = nil
		if type(entry) == "number" then
			node = entry
		elseif type(entry) == "table" then
			node = tonumber(entry.node or entry.planeNode or entry.rootNode or entry.nodeId)
		end
		if node ~= nil and node ~= 0 then
			local ok, x, y, z, r = IAsafeCall("IAForestPlaces.getTreeBounds",
				getShapeWorldBoundingSphere, node)
			if ok and type(x) == "number" and type(y) == "number" and type(z) == "number"
				and type(r) == "number" and r > 0 then
				table.insert(planes, { x = x, y = y, z = z, r = r })
			end
		end
	end
	return planes, #planes > 0
end

--- True when the sampled point lies inside a water plane and its terrain is below that level.
--- @param table planes
--- @param number x
--- @param number z
--- @param number|nil terrainY
--- @return boolean
local function isUnderWater(planes, x, z, terrainY)
	if type(planes) ~= "table" or terrainY == nil then
		return false
	end
	local tolerance = IAForestPlaces.WATER_TOLERANCE_M
	for _, plane in ipairs(planes) do
		if terrainY < (plane.y or 0) - tolerance then
			local dx = x - plane.x
			local dz = z - plane.z
			if dx * dx + dz * dz <= (plane.r or 0) * (plane.r or 0) then
				return true
			end
		end
	end
	return false
end

--- Distance (m) from a world point to the nearest map border edge.
--- @param table bounds { minX, maxX, minZ, maxZ }
--- @param number x
--- @param number z
--- @return number|nil
local function borderDistance(bounds, x, z)
	if type(bounds) ~= "table" or x == nil or z == nil then
		return nil
	end
	local d = math.min(x - bounds.minX, bounds.maxX - x, z - bounds.minZ, bounds.maxZ - z)
	if type(d) ~= "number" then
		return nil
	end
	return math.max(0, d)
end

--- Slope of the terrain around a point: SLOPE_GRID x SLOPE_GRID heights over a 20 m footprint.
--- Returns `delta = max(height) - min(height)` and the equivalent gradient in degrees
--- (`atan(delta / footprint)`) so both a plain height-delta rule and a degree rule can be applied.
--- Fail-soft: returns nil when the terrain height API is unavailable or a sample fails.
--- @param number x
--- @param number z
--- @return number|nil heightDelta
--- @return number|nil gradientDeg
local function measureSlope(x, z)
	if not hasTerrainHeightApi() then
		return nil, nil
	end
	local grid = math.max(2, math.floor(tonumber(IAForestPlaces.SLOPE_GRID) or 5))
	local half = math.max(1, tonumber(IAForestPlaces.SLOPE_SAMPLE_HALF_EXTENT_M) or 10)
	local step = (2 * half) / (grid - 1)
	local minH, maxH = nil, nil
	for ix = 0, grid - 1 do
		local sx = x - half + ix * step
		for iz = 0, grid - 1 do
			local sz = z - half + iz * step
			local h = getTerrainY(sx, sz)
			if h == nil then
				return nil, nil
			end
			if minH == nil or h < minH then
				minH = h
			end
			if maxH == nil or h > maxH then
				maxH = h
			end
		end
	end
	if minH == nil or maxH == nil then
		return nil, nil
	end
	local delta = maxH - minH
	local gradientDeg = 0
	local span = 2 * half
	if span > 0 and delta > 0 then
		gradientDeg = math.deg(math.atan(delta / span))
	end
	return delta, gradientDeg
end

--- Apply the documented slope rule: reject when the height delta over the footprint exceeds
--- `maxHeightDeltaM` (default MAX_HEIGHT_DELTA_M) and/or the gradient exceeds `maxSlopeDeg`.
--- `delta == nil` (no terrain API / a failed sample) never rejects — the check is skipped.
--- @param number|nil delta
--- @param number|nil gradientDeg
--- @param number|nil maxHeightDeltaM
--- @param number|nil maxSlopeDeg
--- @return boolean tooSteep
--- @return string|nil rule "height" | "deg"
local function isTooSteep(delta, gradientDeg, maxHeightDeltaM, maxSlopeDeg)
	if delta == nil then
		return false, nil
	end
	if maxHeightDeltaM ~= nil and delta > maxHeightDeltaM then
		return true, "height"
	end
	if maxSlopeDeg ~= nil and gradientDeg ~= nil and gradientDeg > maxSlopeDeg then
		return true, "deg"
	end
	return false, nil
end

--- Deterministic density ordering, shared by the threshold list and the fallback:
--- most trees first, then by cell position (x, then z). The same map therefore always yields the
--- same chunk order (no `pairs()` iteration, no random tie-break).
local function cellDensityBefore(a, b)
	if a.treeCount ~= b.treeCount then
		return a.treeCount > b.treeCount
	end
	if a.x ~= b.x then
		return a.x < b.x
	end
	return a.z < b.z
end

-- ── Options / cache keys ────────────────────────────────────────────────────────────────────

--- Effective option set of one scan (defaults applied) plus a cache signature.
--- @param table|nil options { minTrees, cellSize, maxChunks, minBorderDistanceM, maxSlopeDeg,
---   fallbackTopN, fallbackMinTrees, refresh }
--- @return table opts
local function normalizeOptions(options)
	local src = type(options) == "table" and options or {}
	local opts = {}
	opts.minTrees = math.max(1, math.floor(tonumber(src.minTrees) or IAForestPlaces.MIN_TREES))
	opts.cellSize = tonumber(src.cellSize) or IAForestPlaces.CELL_SIZE_M
	if opts.cellSize <= 0 then
		opts.cellSize = IAForestPlaces.CELL_SIZE_M
	end
	opts.maxChunks = tonumber(src.maxChunks or src.fallbackTopN)
	if opts.maxChunks ~= nil and opts.maxChunks < 1 then
		opts.maxChunks = 1
	end
	opts.minBorderDistanceM = tonumber(src.minBorderDistanceM) or IAForestPlaces.MIN_BORDER_DISTANCE_M
	if opts.minBorderDistanceM < 0 then
		opts.minBorderDistanceM = 0
	end
	opts.maxSlopeDeg = tonumber(src.maxSlopeDeg)
	-- Never stricter than the threshold being tested (a debug scan with minTrees=5 must not degrade
	-- against 10 trees).
	opts.fallbackMinTrees = math.min(opts.minTrees, math.max(1,
		math.floor(tonumber(src.fallbackMinTrees) or IAForestPlaces.FALLBACK_MIN_TREES)))
	opts.fallbackTopN = math.max(1, math.floor(opts.maxChunks or IAForestPlaces.FALLBACK_TOP_N))
	opts.refresh = src.refresh == true
	opts.isDefault = src.minTrees == nil and src.cellSize == nil and src.maxChunks == nil
		and src.minBorderDistanceM == nil and src.maxSlopeDeg == nil and src.fallbackTopN == nil
		and src.fallbackMinTrees == nil
	opts.signature = string.format("%d|%.3f|%s|%.3f|%s|%d", opts.minTrees, opts.cellSize,
		tostring(opts.maxChunks), opts.minBorderDistanceM, tostring(opts.maxSlopeDeg),
		opts.fallbackMinTrees)
	return opts
end

--- Session key of the scan cache: a different map / savegame / map size rescans.
--- @return string
local function scanCacheKey()
	local mission = g_currentMission
	local info = mission ~= nil and mission.missionInfo or nil
	local mapId = info ~= nil and tostring(info.mapId or "") or ""
	local savegame = info ~= nil and tostring(info.savegameDirectory or "") or ""
	return mapId .. "|" .. savegame .. "|" .. tostring(getMapTerrainSize())
end

-- ── Scan ────────────────────────────────────────────────────────────────────────────────────

--- Scan one map rectangle for forest cells (the actual work behind getChunks).
--- @param table opts normalized options
--- @return table|nil chunks
--- @return string|nil reason
--- @return table|nil stats
local function scanCells(opts)
	local terrainSize = getMapTerrainSize()
	local bounds = getBounds()
	local border = opts.minBorderDistanceM
	local stats = {
		cellSize = opts.cellSize,
		minTrees = opts.minTrees,
		terrainSize = terrainSize,
		minX = bounds.minX,
		maxX = bounds.maxX,
		minZ = bounds.minZ,
		maxZ = bounds.maxZ,
		cellsScanned = 0,
		cellsSkippedNoTerrain = 0,
		cellsSkippedWater = 0,
		cellsSkippedBorder = 0,
		cellsSkippedSlope = 0,
		cellsTotal = 0,
		slopeChecked = 0,
		slopeUnknown = 0,
		maxSlopeHeightDelta = nil,
		maxSlopeDeg = nil,
		elapsedMs = 0,
		waterFilter = false,
		slopeFilter = false,
		slopeFallback = false,
		borderFilter = true,
		minBorderDistanceM = border,
		maxHeightDeltaM = IAForestPlaces.MAX_HEIGHT_DELTA_M,
		slopeRuleMaxDeg = opts.maxSlopeDeg,
	}
	-- Fail soft before doing any work: without the tree query there is no forest to find.
	if type(overlapBox) ~= "function" or CollisionFlag == nil or CollisionFlag.TREE == nil then
		return nil, "no tree query API (overlapBox / CollisionFlag.TREE missing)", stats
	end
	-- Border filter: the WHOLE CELL must stay `border` metres away from every map edge.
	local innerMinX = bounds.minX + border
	local innerMaxX = bounds.maxX - border
	local innerMinZ = bounds.minZ + border
	local innerMaxZ = bounds.maxZ - border
	if innerMaxX <= innerMinX or innerMaxZ <= innerMinZ then
		return nil, "map too small for a " .. tostring(border) .. " m border margin", stats
	end
	stats.slopeFilter = hasTerrainHeightApi()
	if not stats.slopeFilter then
		-- Fail-soft (documented): without terrain heights the slope filter cannot run; skip it with
		-- ONE warning instead of rejecting every cell.
		warnOnce("IAForestPlaces:scanCells()", "slope:noleights",
			"slope filter skipped: no terrain height API (getTerrainHeightAtWorldPos / g_terrainNode)")
	end
	local startedMs = g_time ~= nil and tonumber(g_time) or nil
	local planes, waterAvailable = collectWaterPlanes()
	stats.waterFilter = waterAvailable
	local cellSize = opts.cellSize
	local half = cellSize * 0.5
	local maxDelta = IAForestPlaces.MAX_HEIGHT_DELTA_M
	-- Every scanned cell that holds at least one tree. Kept so the fallback can pick the densest
	-- ones when none reaches `minTrees`. Bounded by the grid size (1600 cells on 2 km).
	local cells = {}
	local steepCells = {}
	local treeSum = 0
	-- Whole cells only: a cell can therefore never reach past the map border.
	local cellsX = math.floor((bounds.maxX - bounds.minX) / cellSize)
	local cellsZ = math.floor((bounds.maxZ - bounds.minZ) / cellSize)
	stats.cellsTotal = cellsX * cellsZ
	for cellX = 0, cellsX - 1 do
		local minX = bounds.minX + cellX * cellSize
		local maxX = minX + cellSize
		for cellZ = 0, cellsZ - 1 do
			local minZ = bounds.minZ + cellZ * cellSize
			local maxZ = minZ + cellSize
			local cx = minX + half
			local cz = minZ + half
			-- 1) border exclusion (cheapest, and it keeps every later terrain sample inside the map)
			if minX < innerMinX - 0.001 or maxX > innerMaxX + 0.001
				or minZ < innerMinZ - 0.001 or maxZ > innerMaxZ + 0.001 then
				stats.cellsSkippedBorder = stats.cellsSkippedBorder + 1
			else
				local terrainY = getTerrainY(cx, cz)
				if terrainY == nil then
					stats.cellsSkippedNoTerrain = stats.cellsSkippedNoTerrain + 1
				elseif isUnderWater(planes, cx, cz, terrainY) then
					stats.cellsSkippedWater = stats.cellsSkippedWater + 1
				else
					stats.cellsScanned = stats.cellsScanned + 1
					local treeCount = countTreesInBox(minX, maxX, minZ, maxZ, terrainY)
					if treeCount ~= nil and treeCount > 0 then
						-- Counted before the slope filter on purpose: `treesSeen` is "how many trees
						-- this map has in wooded cells", not "how many survived the filters".
						treeSum = treeSum + treeCount
						-- 2) slope filter: only cells that actually carry trees are worth sampling.
						local delta, gradientDeg = nil, nil
						if stats.slopeFilter then
							delta, gradientDeg = measureSlope(cx, cz)
							if delta == nil then
								stats.slopeUnknown = stats.slopeUnknown + 1
							else
								stats.slopeChecked = stats.slopeChecked + 1
								if stats.maxSlopeHeightDelta == nil or delta > stats.maxSlopeHeightDelta then
									stats.maxSlopeHeightDelta = delta
								end
								if gradientDeg ~= nil
									and (stats.maxSlopeDeg == nil or gradientDeg > stats.maxSlopeDeg) then
									stats.maxSlopeDeg = gradientDeg
								end
							end
						end
						local tooSteep = isTooSteep(delta, gradientDeg, maxDelta, opts.maxSlopeDeg)
						local cell = {
							x = cx,
							y = terrainY,
							z = cz,
							treeCount = treeCount,
							cellSize = cellSize,
							minX = minX,
							maxX = maxX,
							minZ = minZ,
							maxZ = maxZ,
							borderDistance = borderDistance(bounds, cx, cz),
							slopeHeightDelta = delta,
							slopeDeg = gradientDeg,
						}
						if tooSteep then
							stats.cellsSkippedSlope = stats.cellsSkippedSlope + 1
							-- Kept apart: only used as the documented last resort when NOTHING passes
							-- the slope filter on an otherwise wooded map (see below). The flag is
							-- carried on the chunk so callers can see it was a steep-cell fallback.
							cell.slopeFallback = true
							steepCells[#steepCells + 1] = cell
						else
							cells[#cells + 1] = cell
						end
					end
				end
			end
		end
	end
	-- Documented last resort: on a wooded map where EVERY cell is steeper than MAX_HEIGHT_DELTA_M,
	-- failing here would leave a `forest` step without a target. Hand out those (steep) cells with
	-- the normal densest-cell degradation and make it visible in the stats/log.
	if #cells == 0 and #steepCells > 0 then
		stats.slopeFallback = true
		debugLog("IAForestPlaces:scanCells()", "no wooded cell passes the slope filter (max height delta "
			.. string.format("%.1f", tonumber(stats.maxSlopeHeightDelta) or 0) .. " m > "
			.. string.format("%.1f", maxDelta) .. " m); using the densest steep cells instead")
		for index = 1, #steepCells do
			cells[#cells + 1] = steepCells[index]
		end
	end
	-- Deterministic ordering (density desc, then x, then z) drives BOTH the threshold list and the
	-- fallback, so the same map always yields the same chunks in the same order.
	table.sort(cells, cellDensityBefore)
	local chunks = {}
	for index = 1, #cells do
		if cells[index].treeCount < opts.minTrees then
			break
		end
		cells[index].aboveThreshold = true
		cells[index].fallback = "none"
		chunks[#chunks + 1] = cells[index]
	end
	local thresholdMet = #chunks > 0
	local fallback = "none"
	local pool = {}
	if not thresholdMet and #cells > 0 then
		-- Documented degradation: no cell reaches MIN_TREES on this map. Hand out the densest cells
		-- instead of nil, so a `forest` step always has a target. The threshold is NOT lowered —
		-- `aboveThreshold = false` and `stats.fallback` keep the difference visible.
		fallback = "densest"
		for index = 1, #cells do
			if cells[index].treeCount < opts.fallbackMinTrees then
				break
			end
			pool[#pool + 1] = cells[index]
		end
		if #pool == 0 then
			-- Trees exist but never FALLBACK_MIN_TREES of them together: still return the densest
			-- cells (any tree beats "no target"), but say so plainly.
			fallback = "densest-weak"
			pool = cells
		end
		for index = 1, math.min(opts.fallbackTopN, #pool) do
			pool[index].aboveThreshold = false
			pool[index].fallback = fallback
			chunks[#chunks + 1] = pool[index]
		end
	end
	if opts.maxChunks ~= nil and #chunks > opts.maxChunks then
		for index = #chunks, opts.maxChunks + 1, -1 do
			chunks[index] = nil
		end
	end
	stats.thresholdMet = thresholdMet
	stats.fallback = fallback
	stats.fallbackTopN = opts.fallbackTopN
	stats.fallbackMinTrees = opts.fallbackMinTrees
	stats.chunksAboveThreshold = thresholdMet and #chunks or 0
	stats.cellsWithTrees = #cells
	stats.maxTreeCount = 0
	stats.bestCellX = nil
	stats.bestCellZ = nil
	if #cells > 0 then
		stats.maxTreeCount = cells[1].treeCount
		stats.bestCellX = cells[1].x
		stats.bestCellZ = cells[1].z
	end
	stats.meanTreeCount = stats.cellsScanned > 0 and (treeSum / stats.cellsScanned) or 0
	stats.topCells = {}
	for index = 1, math.min(opts.fallbackTopN, #cells) do
		stats.topCells[index] = {
			x = cells[index].x,
			z = cells[index].z,
			treeCount = cells[index].treeCount,
			slopeHeightDelta = cells[index].slopeHeightDelta,
			borderDistance = cells[index].borderDistance,
		}
	end
	if startedMs ~= nil and g_time ~= nil then
		stats.elapsedMs = math.max(0, (tonumber(g_time) or startedMs) - startedMs)
	end
	stats.treesSeen = treeSum
	if #chunks == 0 then
		-- The scan ran, but the map holds no tree at all (or every wooded cell was filtered out):
		-- nothing to degrade to, fail soft.
		local message = "no trees found on this map (" .. tostring(stats.cellsScanned)
			.. " cells scanned, threshold " .. tostring(opts.minTrees)
			.. ", rejected(border)=" .. tostring(stats.cellsSkippedBorder)
			.. ", rejected(slope)=" .. tostring(stats.cellsSkippedSlope) .. ")"
		warnOnce("IAForestPlaces:scanCells()", "forest:notrees:" .. tostring(opts.minTrees), message)
		return nil, message, stats
	end
	if not thresholdMet then
		-- Logged through IAprintDebug on every scan (a scan runs once per map/session: the result is
		-- cached, and a debug/test rescan is explicit) so `iaForestCheck` and the test log always show
		-- WHICH rule replaced the threshold. Calling it directly instead of warnOnce keeps the
		-- evidence visible even when a quest already scanned the map earlier in the session.
		debugLog("IAForestPlaces:scanCells()", "threshold=" .. tostring(opts.minTrees) .. " trees/"
			.. tostring(cellSize) .. "m cell NOT met on this map (seen " .. tostring(treeSum)
			.. " trees in " .. tostring(stats.cellsScanned) .. " cells, mean "
			.. string.format("%.1f", stats.meanTreeCount) .. ", max " .. tostring(stats.maxTreeCount)
			.. " at (" .. string.format("%.0f", cells[1].x) .. ", "
			.. string.format("%.0f", cells[1].z) .. ")); fallback=" .. tostring(fallback)
			.. " (top " .. tostring(math.min(opts.fallbackTopN, #chunks)) .. " densest cells), "
			.. "rejected(border)=" .. tostring(stats.cellsSkippedBorder)
			.. " rejected(slope)=" .. tostring(stats.cellsSkippedSlope))
	end
	return chunks, nil, stats
end

--- Forest chunks of the current map, cached per map/session (trees only change through play, and
--- resolving a `forest` selector runs every frame while the step is current). A scan that ran and
--- found nothing is cached as a negative result (reason only), so a tree-less map does not re-run
--- the full scan on every frame.
---
--- @param table|nil options { minTrees, cellSize, maxChunks, minBorderDistanceM, maxSlopeDeg, refresh }
--- @return table|nil chunks list of { x, y, z, treeCount, cellSize, minX, maxX, minZ, maxZ,
---   borderDistance, slopeHeightDelta, slopeDeg, aboveThreshold, fallback } — plus
---   `slopeFallback = true` on chunks that only survived as the all-cells-too-steep last resort
--- @return table|string stats scan statistics on success, the failure reason otherwise
function IAForestPlaces.getChunks(options)
	local opts = normalizeOptions(options)
	local key = scanCacheKey()
	local cache = IAForestPlaces._scanCache
	if opts.refresh ~= true and cache ~= nil and cache.key == key
		and cache.signature == opts.signature then
		if cache.negative == true then
			-- The scan already ran on this map and found nothing: answer from the cache instead of
			-- re-running a full scan on every frame (invalidateCache() retries).
			return nil, cache.reason
		end
		if cache.chunks ~= nil then
			return cache.chunks, cache.stats
		end
	end
	local chunks, reason, stats = scanCells(opts)
	if chunks == nil then
		if opts.isDefault and stats ~= nil and (tonumber(stats.cellsScanned) or 0) > 0 then
			IAForestPlaces._scanCache = { key = key, signature = opts.signature, negative = true,
				reason = reason, stats = stats }
		end
		return nil, reason
	end
	-- Only the default scan is cached: a debug scan with custom thresholds must not be served to
	-- the quest selector (and vice versa).
	if opts.isDefault then
		IAForestPlaces._scanCache = { key = key, signature = opts.signature, chunks = chunks, stats = stats }
	end
	return chunks, stats
end

--- Drop the cached forest scan (console command / after heavy logging work).
function IAForestPlaces.invalidateCache()
	IAForestPlaces._scanCache = nil
end

--- One-line, human-readable verdict of a forest scan, for `iaForestCheck` and debug logs.
--- Makes the threshold AND all three filters visible without the caller formatting anything, e.g.
--- "threshold=30 met=yes rejected(border)=444 rejected(slope)=12 cells=1144 trees=9871 mean=8.6
--- max=49 border=150m maxSlope=2.1m fallback=none best=(-99,451)".
--- @param table|nil stats second return value of getChunks
--- @return string
function IAForestPlaces.describeScan(stats)
	if type(stats) ~= "table" then
		return "threshold=? met=? fallback=?"
	end
	local text = "threshold=" .. tostring(stats.minTrees or IAForestPlaces.MIN_TREES)
		.. " met=" .. (stats.thresholdMet == true and "yes" or "no")
		.. " rejected(border)=" .. tostring(stats.cellsSkippedBorder or 0)
		.. " rejected(slope)=" .. tostring(stats.cellsSkippedSlope or 0)
		.. " cells=" .. tostring(stats.cellsScanned or 0)
		.. " trees=" .. tostring(stats.treesSeen or 0)
		.. " mean=" .. string.format("%.1f", tonumber(stats.meanTreeCount) or 0)
		.. " max=" .. tostring(stats.maxTreeCount or 0)
		.. " border=" .. string.format("%.0f", tonumber(stats.minBorderDistanceM) or 0) .. "m"
		.. " maxSlope=" .. string.format("%.1f", tonumber(stats.maxSlopeHeightDelta) or 0) .. "m"
		.. " fallback=" .. tostring(stats.fallback or "none")
		.. (stats.slopeFallback == true and " slopeFallback=yes" or "")
	if tonumber(stats.bestCellX) ~= nil then
		text = text .. string.format(" best=(%.0f,%.0f)", stats.bestCellX, tonumber(stats.bestCellZ) or 0)
	end
	return text
end

-- ── Spot search: "an area in the chunk where we can spawn or deliver items" ─────────────────

--- Effective spot-search options.
--- @param table|nil options { grid, probeHalfSizeM, minSpotTrees, maxHeightDeltaM, maxSlopeDeg }
--- @return table opts
local function normalizeSpotOptions(options)
	local src = type(options) == "table" and options or {}
	local opts = {}
	opts.grid = math.max(1, math.floor(tonumber(src.grid) or IAForestPlaces.SPOT_GRID))
	opts.probeHalfSizeM = math.max(1, tonumber(src.probeHalfSizeM) or IAForestPlaces.SPOT_PROBE_HALF_SIZE_M)
	opts.minSpotTrees = math.max(0, math.floor(tonumber(src.minSpotTrees) or IAForestPlaces.SPOT_MIN_TREES))
	opts.maxHeightDeltaM = tonumber(src.maxHeightDeltaM) or IAForestPlaces.MAX_HEIGHT_DELTA_M
	opts.maxSlopeDeg = tonumber(src.maxSlopeDeg)
	opts.key = string.format("%d|%.3f|%d|%.3f|%s", opts.grid, opts.probeHalfSizeM,
		opts.minSpotTrees, opts.maxHeightDeltaM, tostring(opts.maxSlopeDeg))
	return opts
end

--- Deterministic spot ordering: flattest first, then densest, then x, then z.
--- Deltas are rounded to 1 cm so "equally flat" candidates really tie; unknown deltas sort last.
local function spotBefore(a, b)
	local function flatness(candidate)
		if candidate.slopeHeightDelta == nil then
			return math.huge
		end
		return math.floor(candidate.slopeHeightDelta * 100 + 0.5) / 100
	end
	local fa, fb = flatness(a), flatness(b)
	if fa ~= fb then
		return fa < fb
	end
	local ta = tonumber(a.treeCount) or 0
	local tb = tonumber(b.treeCount) or 0
	if ta ~= tb then
		return ta > tb
	end
	if a.x ~= b.x then
		return a.x < b.x
	end
	return a.z < b.z
end

--- Find a concrete, usable spawn/deliver pose inside a forest chunk.
---
--- Steps:
---  1. Lay a SPOT_GRID x SPOT_GRID candidate grid over the cell (5 x 5 points, 8.3 m apart, at
---     least 8.3 m from the cell edge; the 20 m slope footprint may straddle the edge — harmless,
---     the border filter already keeps the whole cell 150 m away from the map edge).
---  2. Per candidate: terrain height (must exist), the SAME slope rule as the chunk filter
---     (measureSlope + isTooSteep) and a local tree probe (countTreesInBox with a smaller
---     SPOT_PROBE_HALF_SIZE_M box) so the point really stands among trees, not in a clearing.
---  3. Deterministic pick: flattest first, then densest, then x, then z.
---  4. Documented fallback: no candidate qualifies -> the cell centre (logged once per chunk), so a
---     step never ends without a target.
---
--- Results are cached on the chunk (`chunk._spotCache`), so per-frame selector resolution stays a
--- table lookup. The heading is left at 0; the caller applies `<rotationY>`.
---
--- @param table chunk entry from getChunks
--- @param table|nil options { grid, probeHalfSizeM, minSpotTrees, maxHeightDeltaM, maxSlopeDeg }
--- @return table|nil pose { x, y, z, treeCount, localTreeCount, slopeHeightDelta, borderDistance,
---   onCellCentre, cellSize, cellMinX, cellMinZ }
--- @return table|string|nil info { treeCount, slopeHeightDelta, borderDistance, fallback } or a reason
function IAForestPlaces.findSpot(chunk, options)
	if type(chunk) ~= "table" then
		return nil, "chunk is nil"
	end
	local opts = normalizeSpotOptions(options)
	local cached = chunk._spotCache
	if cached ~= nil and cached.key == opts.key and cached.pose ~= nil then
		return cached.pose, cached.info
	end
	local bounds = getBounds()
	local cellSize = tonumber(chunk.cellSize) or IAForestPlaces.CELL_SIZE_M
	local minX = tonumber(chunk.minX)
	local minZ = tonumber(chunk.minZ)
	if minX == nil or minZ == nil then
		minX = (tonumber(chunk.x) or 0) - cellSize * 0.5
		minZ = (tonumber(chunk.z) or 0) - cellSize * 0.5
	end
	local candidates = {}
	local grid = opts.grid
	local step = cellSize / (grid + 1)
	for ix = 1, grid do
		local x = minX + step * ix
		for iz = 1, grid do
			local z = minZ + step * iz
			local terrainY = getTerrainY(x, z)
			if terrainY ~= nil then
				local delta, gradientDeg = measureSlope(x, z)
				local tooSteep = isTooSteep(delta, gradientDeg, opts.maxHeightDeltaM, opts.maxSlopeDeg)
				if not tooSteep then
					local probe = opts.probeHalfSizeM
					local treeCount = countTreesInBox(x - probe, x + probe, z - probe, z + probe, terrainY)
					-- A missing tree API must not reject every spot (fail-soft): unknown = cannot judge.
					if treeCount == nil or treeCount >= opts.minSpotTrees then
						candidates[#candidates + 1] = {
							x = x,
							y = terrainY,
							z = z,
							treeCount = treeCount,
							slopeHeightDelta = delta,
							slopeDeg = gradientDeg,
							borderDistance = borderDistance(bounds, x, z),
						}
					end
				end
			end
		end
	end
	table.sort(candidates, spotBefore)
	local chosen = candidates[1]
	local onCellCentre = false
	if chosen == nil then
		-- Documented fallback: keep a target even when the whole cell is too steep / treeless in the
		-- probe boxes. Logged once per chunk (never once per frame).
		onCellCentre = true
		local cx = tonumber(chunk.x)
		local cz = tonumber(chunk.z)
		local cy = tonumber(chunk.y)
		if cx == nil or cz == nil then
			return nil, "chunk has no position"
		end
		if cy == nil then
			cy = getTerrainY(cx, cz)
		end
		if cy == nil then
			return nil, "no terrain height for the chunk centre"
		end
		if chunk._spotCentreLogged ~= true then
			chunk._spotCentreLogged = true
			debugLog("IAForestPlaces:findSpot()", "no usable spot inside the chunk at ("
				.. string.format("%.0f", cx) .. ", " .. string.format("%.0f", cz)
				.. ") — falling back to the cell centre (slope delta "
				.. string.format("%.1f", tonumber(chunk.slopeHeightDelta) or 0) .. " m)")
		end
		chosen = {
			x = cx,
			y = cy,
			z = cz,
			treeCount = chunk.treeCount,
			slopeHeightDelta = chunk.slopeHeightDelta,
			slopeDeg = chunk.slopeDeg,
			borderDistance = chunk.borderDistance or borderDistance(bounds, cx, cz),
		}
	end
	local pose = {
		x = chosen.x,
		y = chosen.y,
		z = chosen.z,
		-- both keys so callers using either convention agree; the caller overrides with <rotationY>
		rotationX = 0,
		rotationY = 0,
		rotationZ = 0,
		rotation = 0,
		-- the chunk's own density (what "forest" was measured with) …
		treeCount = chunk.treeCount,
		-- … plus the local probe count around the point actually handed out
		localTreeCount = chosen.treeCount,
		cellSize = cellSize,
		cellMinX = minX,
		cellMinZ = minZ,
		slopeHeightDelta = chosen.slopeHeightDelta,
		slopeDeg = chosen.slopeDeg,
		borderDistance = chosen.borderDistance,
		onCellCentre = onCellCentre,
	}
	local info = {
		treeCount = chosen.treeCount,
		slopeHeightDelta = chosen.slopeHeightDelta,
		borderDistance = chosen.borderDistance,
		fallback = onCellCentre and "centre" or "none",
	}
	chunk._spotCache = { key = opts.key, pose = pose, info = info }
	return pose, info
end

return IAForestPlaces
