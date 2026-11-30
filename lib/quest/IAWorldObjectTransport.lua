--
-- FS25 - InteractiveNeighbours - World Object Transport
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 02.10.2026
-- @Version: 1.0.0.0
-- "Dismantle & rebuild" transport quests (Variante A): a currently static map object (bench, street
-- lamp, ...) is dismantled in place with a keybind -- the static node is hidden and a movable "prop"
-- item spawns exactly where the object stood. The player transports the prop to the target and
-- installs it there with the same keybind: the prop is removed and the static node is re-shown
-- (moved to the target pose). No MP sync needed (IANeighbours.BlockMod blocks the mod in multiplayer).
--
-- This module only reacts to the keybind while a dismantle_world_object / install_world_object step
-- is the current step of an active quest. The step handlers in IAQuestStepHandlers read
-- runtime.iaWorldObjectDismantled / runtime.iaWorldObjectInstalled to fulfil the step.

IAWorldObjectTransport = {}
IAWorldObjectTransport._mt = Class(IAWorldObjectTransport)

IAWorldObjectTransport.DEFAULT_RANGE_M = 12
-- A failed object resolution must not be repeated every frame: the per-frame marker/hotspot sync
-- calls findObjectNode() and a failed resolution would otherwise rescan the whole map reference
-- data (and spam the log) 60x/second. Failed resolutions are retried at most once per this many
-- real seconds. Player keybind presses always force an immediate retry.
IAWorldObjectTransport.RESOLVE_RETRY_SEC = 2
--- R17: scene-graph nodes visited per frame while discovering the dismantle target. The old
--- implementation walked the ENTIRE map scene graph synchronously (once per candidate entry), which
--- froze the game for a long time right after quest start. The walk is now incremental and the
--- quest exposes a "loading/initializing" state while it runs.
IAWorldObjectTransport.SCAN_NODES_PER_FRAME = 3000

local function getWallClockSec()
	if IANeighbours ~= nil and (IANeighbours._wallClockSec or 0) > 0 then
		return IANeighbours._wallClockSec
	end
	if g_time ~= nil then
		return (tonumber(g_time) or 0) / 1000
	end
	return 0
end

function IAWorldObjectTransport.new(owner)
	local self = setmetatable({}, IAWorldObjectTransport._mt)
	self.owner = owner
	-- R17 async discovery state (see _advanceRuntimeNodeScan).
	self._runtimeNodeScan = nil
	return self
end

--- R17: expose the quest's world-object discovery state ("idle"|"loading"|"ready"|"failed") so the
--- HUD/manager can show a loading state instead of freezing the main thread.
--- @return string state, string|nil detail
function IAWorldObjectTransport:getInitState(runtime)
	if runtime == nil then
		return "idle", nil
	end
	if runtime.iaWorldObjectInitState ~= nil then
		return runtime.iaWorldObjectInitState, runtime.iaWorldObjectInitDetail
	end
	if runtime.iaWorldObjectTargets ~= nil then
		return "ready", nil
	end
	return "idle", nil
end

--- True while the dismantle target discovery is still running in the background.
function IAWorldObjectTransport:isInitializing(runtime)
	local state = self:getInitState(runtime)
	return state == "loading"
end

--- Record + log a discovery-state transition once per change (never per frame).
function IAWorldObjectTransport:_setInitState(runtime, state, detail)
	if runtime == nil then
		return
	end
	if runtime.iaWorldObjectInitState == state and runtime.iaWorldObjectInitDetail == detail then
		return
	end
	runtime.iaWorldObjectInitState = state
	runtime.iaWorldObjectInitDetail = detail
	runtime.iaWorldObjectInitChangedAt = getWallClockSec()
	IAprintDebug("IAWorldObjectTransport:_setInitState", string.format("worldObjectTransport: quest '%s' world-object discovery -> %s%s",
		tostring(runtime.id), tostring(state), detail ~= nil and (" (" .. tostring(detail) .. ")") or ""))
end

--- Drop the cached scene-graph scan (new map / savegame load / quest end).
function IAWorldObjectTransport:invalidateRuntimeNodeScan()
	self._runtimeNodeScan = nil
end

--- Incremental scene-graph walk. Returns true once the list is complete; otherwise visits at most
--- `budget` nodes and returns false so the caller can yield this frame.
--- @param number|nil budget node budget for this call
--- @return boolean complete
function IAWorldObjectTransport:_advanceRuntimeNodeScan(budget)
	local scan = self._runtimeNodeScan
	if scan == nil then
		local root = IAMapInitJob ~= nil and type(IAMapInitJob.getMapRootNode) == "function"
			and IAMapInitJob.getMapRootNode() or nil
		if root == nil or not entityExists(root) then
			return false
		end
		scan = {
			root = root,
			list = {},
			stack = { { node = root, path = {}, childIndex = 0, visited = false } },
			complete = false,
		}
		self._runtimeNodeScan = scan
	end
	if scan.complete then
		return true
	end
	local visited = 0
	budget = math.max(1, tonumber(budget) or IAWorldObjectTransport.SCAN_NODES_PER_FRAME)
	while #scan.stack > 0 and visited < budget do
		local frame = scan.stack[#scan.stack]
		local node = frame.node
		if not frame.visited then
			frame.visited = true
			visited = visited + 1
			if node ~= nil and entityExists(node) then
				local name = getName and getName(node) or ""
				local tx, ty, tz = getTranslation(node)
				if tx ~= nil and tz ~= nil then
					local rx, ry, rz = getRotation(node)
					table.insert(scan.list, {
						nodeId = node,
						name = (name and name ~= "") and name or "",
						localTranslation = { x = tx, y = ty or 0, z = tz },
						localRotationDeg = (rx ~= nil and ry ~= nil and rz ~= nil)
							and { x = math.deg(rx), y = math.deg(ry), z = math.deg(rz) } or nil,
						hierarchyPath = frame.path,
					})
				end
			end
		end
		local childCount = (node ~= nil and entityExists(node)) and getNumOfChildren(node) or 0
		if frame.childIndex < childCount then
			local index = frame.childIndex
			frame.childIndex = frame.childIndex + 1
			local childPath = {}
			for _, idx in ipairs(frame.path) do
				childPath[#childPath + 1] = idx
			end
			childPath[#childPath + 1] = index
			table.insert(scan.stack, { node = getChildAt(node, index), path = childPath, childIndex = 0, visited = false })
		else
			table.remove(scan.stack)
		end
	end
	if #scan.stack == 0 then
		scan.complete = true
		scan.stack = nil
	end
	return scan.complete
end

function IAWorldObjectTransport:isWorldObjectStep(step)
	return step ~= nil and (step.type == "dismantle_world_object" or step.type == "install_world_object")
end

--- The current world-object step of an active quest, or nil.
function IAWorldObjectTransport:getCurrentWorldObjectStep()
	local owner = self.owner
	if owner == nil or owner.runtimes == nil then
		return nil
	end
	for _, runtime in ipairs(owner.runtimes) do
		if runtime ~= nil and runtime.status == "active" and type(runtime.getCurrentStep) == "function" then
			local step = runtime:getCurrentStep()
			if self:isWorldObjectStep(step) then
				return runtime, step
			end
		end
	end
	return nil
end

function IAWorldObjectTransport:getPlayerPosition()
	if g_currentMission ~= nil and g_currentMission.player ~= nil
		and g_currentMission.player.rootNode ~= nil and g_currentMission.player.rootNode ~= 0 then
		local x, y, z = getWorldTranslation(g_currentMission.player.rootNode)
		return x, y, z
	end
	if g_localPlayer ~= nil and type(g_localPlayer.getPosition) == "function" then
		local ok, x, y, z = IAsafeCall("IAWorldObjectTransport.getPlayerPosition",
			g_localPlayer.getPosition, g_localPlayer)
		if ok and x ~= nil then
			return x, y or 0, z
		end
	end
	return nil, nil, nil
end

function IAWorldObjectTransport:distanceTo(x, z)
	local px, _, pz = self:getPlayerPosition()
	if px == nil or x == nil then
		return nil
	end
	local dx = x - px
	local dz = z - pz
	return math.sqrt(dx * dx + dz * dz)
end

function IAWorldObjectTransport:getStepThreshold(step)
	return tonumber(step ~= nil and step.goalDistanceThreshold) or IAWorldObjectTransport.DEFAULT_RANGE_M
end

--- Last-resort resolution for a map ReferenceNode (identified by its i3d referenceFilename) when the
--- primary matcher (IAMapInitJob.findRuntimeNodeForXmlEntry) could not map it: ReferenceNodes often
--- have no I3D #name, so their entry only carries the referenced i3d path. Match the filename
--- basename (path/extension stripped) against the already-collected live node names and pick the
--- one closest to the reference world position.
function IAWorldObjectTransport:resolveReferenceNodeByFilename(runtimeNodes, chosen)
	if runtimeNodes == nil or chosen == nil then
		return nil
	end
	local refKey = chosen.referenceFilename
	if (refKey == nil or refKey == "") and chosen.nodeName ~= nil then
		refKey = chosen.nodeName
	end
	if refKey == nil or refKey == "" then
		return nil
	end
	local fileKey = string.lower(tostring(refKey))
	fileKey = fileKey:gsub("\\", "/")
	fileKey = fileKey:match("([^/]+)$") or fileKey
	fileKey = fileKey:gsub("%.i3d$", "")
	fileKey = fileKey:gsub("_visual$", "")
	-- Base-game props sometimes misspell "light" as "ligh" (e.g. publicLigh01.i3d). Compare on a
	-- canonical form so the filename basename matches the runtime node name (publicLight01).
	fileKey = fileKey:gsub("light", "ligh")
	if fileKey == "" then
		return nil
	end

	local bestId, bestDistSq = nil, math.huge
	for _, r in ipairs(runtimeNodes) do
		if r ~= nil and r.nodeId ~= nil and r.name ~= nil then
			local rn = string.lower(tostring(r.name))
			rn = rn:gsub("_visual$", "")
			rn = rn:gsub("light", "ligh")
			if rn == fileKey and entityExists(r.nodeId) then
				local wx, _, wz = getWorldTranslation(r.nodeId)
				if wx ~= nil and wz ~= nil then
					local dx = wx - chosen.position.x
					local dz = wz - chosen.position.z
					local dSq = dx * dx + dz * dz
					if dSq < bestDistSq then
						bestDistSq = dSq
						bestId = r.nodeId
					end
				end
			end
		end
	end
	return bestId
end

--- Collect matching map-I3D reference entries for a step. Shadow/LOD/visual sub-shapes are skipped
--- (they are not the object instance and their XML position often floats above the real prop), and
--- real ReferenceNode instances (with a referenceFilename) are preferred because they map to a
--- loaded i3d and can be resolved to a live scene node.
--- @return table entries, table refEntries
function IAWorldObjectTransport:collectMatchingEntries(step, target)
	local entries = {}
	local refEntries = {}
	if IAMapInitJob == nil or type(IAMapInitJob.getAllMapNodesWithTransform) ~= "function" then
		return entries, refEntries
	end
	local ok, list = IAsafeCall("IAWorldObjectTransport.getMapNodes",
		IAMapInitJob.getAllMapNodesWithTransform, IAMapInitJob, {})
	if not ok or type(list) ~= "table" then
		return entries, refEntries
	end
	for _, e in ipairs(list) do
		if type(e) == "table" and e.position ~= nil and e.position.x ~= nil then
			local refFile = e.referenceFilename
			local hay = (refFile ~= nil and refFile ~= "" and tostring(refFile))
				or (e.referenceId ~= nil and tostring(e.referenceId))
				or (e.nodeName ~= nil and tostring(e.nodeName))
				or (e.name ~= nil and tostring(e.name)) or ""
			if string.find(string.lower(hay), target, 1, true) ~= nil then
				local nm = string.lower(tostring(e.nodeName or e.name or ""))
				local isSubPart = string.find(nm, "shadow", 1, true) ~= nil
					or string.find(nm, "lod", 1, true) ~= nil
					or string.find(nm, "_vis", 1, true) ~= nil
				if not isSubPart then
					table.insert(entries, e)
					if refFile ~= nil and refFile ~= "" then
						table.insert(refEntries, e)
					end
				end
			end
		end
	end
	if #refEntries > 0 then
		entries = refEntries
	end
	return entries, refEntries
end

--- Resolve a chosen map-I3D entry to a live scene node and build the object record. The record uses
--- the live node's world pose whenever it resolves, so markers/keys sit exactly on the object.
function IAWorldObjectTransport:resolveEntryToObject(chosen, target, runtimeNodes)
	local runtimeNodeId = nil
	if IAMapInitJob ~= nil and type(IAMapInitJob.getMapRootNode) == "function" then
		local root = IAMapInitJob.getMapRootNode()
		if root ~= nil and entityExists(root) then
			if type(IAMapInitJob.findRuntimeNodeForXmlEntry) == "function" then
				-- R17: reuse the incrementally collected node list (the old code rebuilt the whole
				-- scene-graph list once PER candidate entry — the freeze the playtest reported).
				local nodes = runtimeNodes
				if nodes == nil and type(IAMapInitJob.collectRuntimeMapNodes) == "function" then
					nodes = IAMapInitJob.collectRuntimeMapNodes(root)
				end
				if nodes ~= nil then
					local ok, resolved = IAsafeCall("IAWorldObjectTransport.findRuntimeNode",
						IAMapInitJob.findRuntimeNodeForXmlEntry, chosen, nodes, nil)
					if ok and resolved ~= nil and resolved ~= 0 then
						runtimeNodeId = resolved
					else
						runtimeNodeId = self:resolveReferenceNodeByFilename(nodes, chosen)
					end
				end
			end
		end
	end

	local object = {
		nodeId = runtimeNodeId,
		mapRefNodeId = chosen.nodeId or chosen.id,
		x = chosen.position.x,
		y = chosen.position.y or 0,
		z = chosen.position.z,
		rotationY = (chosen.rotation ~= nil and chosen.rotation.y) or 0,
		name = chosen.name or chosen.nodeName or chosen.referenceFilename or target,
		referenceFilename = chosen.referenceFilename,
		referenceId = chosen.referenceId,
	}
	if runtimeNodeId ~= nil and runtimeNodeId ~= 0 and entityExists(runtimeNodeId) then
		local wx, wy, wz = getWorldTranslation(runtimeNodeId)
		if wx ~= nil then
			object.x, object.y, object.z = wx, wy or 0, wz
		end
		local _, ry, _ = getRotation(runtimeNodeId)
		if ry ~= nil then
			object.rotationY = ry
		end
		if getName ~= nil then
			local rn = getName(runtimeNodeId)
			if rn ~= nil and rn ~= "" then
				object.name = rn
			end
		end
	end
	return object
end

--- Resolve the static map object referenced by the step to a LIVE scene node + world pose.
--- The quest references the object by its map-I3D identity, not a runtime scene name: the match
--- target (<worldObjectRef>, fallback <worldObjectName>) is compared against the map I3D reference
--- data (referenceFilename = the i3d path behind the node, referenceId, nodeName) via
--- IAMapInitJob.getAllMapNodesWithTransform(). The chosen entry is then mapped to the live engine
--- node with IAMapInitJob.findRuntimeNodeForXmlEntry() so the static node can actually be hidden.
--- Selection (works on dynamic maps, no fixed coordinates required):
---   1. <worldObjectX>/<worldObjectZ>  -> matching entry closest to that world position (optional pin)
---   2. <worldObjectExactName>         -> unique exact match on referenceFilename/nodeName (optional pin)
---   3. fallback                       -> a random matching entry (cached, so the marker stays stable)
--- The resolved object is cached on the runtime so the marker and the dismantle keybind always
--- point at the same object.
--- Runtime RNG (LCG) for the random object order/count. Seeded from the run's start time + step id
--- so a reload keeps the same selection while every new run can pick a different count.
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

local function hashString(value)
	local hash = 5381
	local text = tostring(value or "")
	for index = 1, #text do
		hash = (hash * 33 + string.byte(text, index)) % 2147483647
	end
	return hash
end

--- Number of objects this dismantle step asks for. <amountMin>/<amountMax> makes it random per run
--- (R16: 1-4 benches); a fixed <amount> (or nothing) keeps the historical single object.
--- Resolved once and cached on the runtime so marker, count and savegame agree.
--- @return number count
function IAWorldObjectTransport:getDismantleCount(runtime, step)
	local minCount = math.max(1, math.floor(tonumber(step ~= nil and step.amountMin) or tonumber(step ~= nil and step.amount) or 1))
	local maxCount = math.max(minCount, math.floor(tonumber(step ~= nil and step.amountMax) or tonumber(step ~= nil and step.amount) or minCount))
	if runtime == nil or step == nil then
		return minCount
	end
	runtime.iaWorldObjectDismantleCounts = runtime.iaWorldObjectDismantleCounts or {}
	local key = tostring(step.id)
	local cached = tonumber(runtime.iaWorldObjectDismantleCounts[key])
	if cached ~= nil and cached >= 1 then
		return cached
	end
	local count = minCount
	if maxCount > minCount then
		-- Prefer the mission-time start (differs for every run) over the in-game hour, which can be
		-- identical for two runs started at the same clock time (tests) and would freeze the count.
		local seedBase = tonumber(runtime.startedAt) or tonumber(runtime.startedAtGameHours) or getWallClockSec()
		local rng = makeSeededRandom((seedBase * 1013) + hashString(key))
		count = minCount + math.floor(rng() * (maxCount - minCount + 1))
		if count > maxCount then
			count = maxCount
		end
	end
	runtime.iaWorldObjectDismantleCounts[key] = count
	IAprintDebug("IAWorldObjectTransport:getDismantleCount", string.format("worldObjectTransport: dismantle step '%s' asks for %d object(s) this run", key, count))
	return count
end

--- Resolve every matching object of a step to live scene nodes and cache the result on the runtime.
--- The old implementation cached exactly one object, so a quest could only ever dismantle one bench.
--- The list is ordered by a run-stable shuffle, so the player works through different benches on
--- each run while the order stays fixed for this run (marker <-> keybind agree).
--- @return table|nil objects list (cached), nil while the map reference data is still loading
function IAWorldObjectTransport:_resolveObjectTargets(runtime, step)
	if runtime ~= nil and runtime.iaWorldObjectTargets ~= nil
		and step ~= nil and runtime.iaWorldObjectTargets.stepId == step.id then
		return runtime.iaWorldObjectTargets.objects
	end

	local now = getWallClockSec()
	local resolveState = runtime ~= nil and runtime.iaWorldObjectResolveState or nil
	-- Negative cache: a previous resolution for the same step failed and is still fresh, so the
	-- per-frame sync must not rescan.
	if step ~= nil and resolveState ~= nil and resolveState.found == false and resolveState.stepId == step.id
		and resolveState.attemptedAt ~= nil and (now - resolveState.attemptedAt) < IAWorldObjectTransport.RESOLVE_RETRY_SEC then
		return nil
	end

	-- The map i3d reference data parses asynchronously after load. While it is still loading (or
	-- unavailable) every scan returns zero entries, so skip the expensive scan + logging and just
	-- advance the async parse with a bounded step budget. This keeps the data becoming ready even
	-- when no other per-frame code advances it, without rescanning every frame.
	if IAMapInitJob ~= nil and type(IAMapInitJob.isMapReferenceDataReady) == "function"
		and not IAMapInitJob.isMapReferenceDataReady() then
		if type(IAMapInitJob._advanceMapReferenceLoad) == "function" then
			IAsafeCall("IAWorldObjectTransport.advanceMapReferenceLoad",
				IAMapInitJob._advanceMapReferenceLoad, 200)
		end
		self:_setInitState(runtime, "loading", "map reference data")
		return nil
	end

	local target = (step ~= nil and (step.worldObjectRef or step.worldObjectName)) or nil
	if target == nil or tostring(target) == "" then
		if resolveState == nil or resolveState.found ~= false then
			IAprintDebug("IAWorldObjectTransport:_resolveObjectTargets", "worldObjectTransport: step has no worldObjectRef/worldObjectName")
		end
		if runtime ~= nil then
			runtime.iaWorldObjectResolveState = { stepId = step ~= nil and step.id, found = false, attemptedAt = now }
		end
		return nil
	end
	target = string.lower(tostring(target))

	-- Collect concrete map-I3D references whose i3d path/reference matches (shadow/LOD sub-shapes
	-- are skipped, real ReferenceNode instances are preferred).
	local entries = self:collectMatchingEntries(step, target)

	if #entries == 0 then
		if resolveState == nil or resolveState.found ~= false then
			IAprintDebug("IAWorldObjectTransport:_resolveObjectTargets", string.format("worldObjectTransport: no map I3D reference matched '%s'", target))
		end
		self:_setInitState(runtime, "failed", "no matching map object")
		if runtime ~= nil then
			runtime.iaWorldObjectResolveState = { stepId = step.id, found = false, attemptedAt = now }
		end
		return nil
	end

	-- Deterministic order: map-node id (stable across scans) so reloads and frames agree.
	table.sort(entries, function(a, b)
		return (a.nodeId or 0) < (b.nodeId or 0)
	end)

	-- Optional exact (full) match on the i3d path or node name.
	local exactName = step ~= nil and step.worldObjectExactName or nil
	if exactName ~= nil and tostring(exactName) ~= "" then
		local want = string.lower(tostring(exactName))
		local exactEntries = {}
		for _, e in ipairs(entries) do
			local refFile = e.referenceFilename
			local nodeName = e.nodeName or e.name
			if (refFile ~= nil and string.lower(tostring(refFile)) == want)
				or (nodeName ~= nil and string.lower(tostring(nodeName)) == want) then
				table.insert(exactEntries, e)
			end
		end
		if #exactEntries > 0 then
			entries = exactEntries
		end
	end

	-- Quest pin (<worldObjectX>/<worldObjectZ>) keeps the closest entry first. Otherwise a seeded
	-- Fisher-Yates shuffle gives each run a different walk order while staying stable per run.
	local pinX = tonumber(step ~= nil and step.worldObjectX)
	local pinZ = tonumber(step ~= nil and step.worldObjectZ)
	if pinX ~= nil and pinZ ~= nil then
		table.sort(entries, function(a, b)
			local dxA, dzA = a.position.x - pinX, a.position.z - pinZ
			local dxB, dzB = b.position.x - pinX, b.position.z - pinZ
			return (dxA * dxA + dzA * dzA) < (dxB * dxB + dzB * dzB)
		end)
	else
		-- Pick a random anchor object (varies per run) and order the candidates by distance to it.
		-- A 1-4 object run therefore works through a nearby cluster instead of scattering the player
		-- across the whole map (the single-object case behaves like the old random pick).
		local seedBase = tonumber(runtime ~= nil and runtime.startedAt)
			or tonumber(runtime ~= nil and runtime.startedAtGameHours) or getWallClockSec()
		local rng = makeSeededRandom((seedBase * 7919) + hashString(step ~= nil and step.id or "step"))
		local anchorIndex = 1 + math.floor(rng() * #entries)
		if anchorIndex > #entries then
			anchorIndex = #entries
		end
		local anchor = entries[anchorIndex]
		local anchorX, anchorZ = anchor.position.x, anchor.position.z
		table.sort(entries, function(a, b)
			local dxA, dzA = a.position.x - anchorX, a.position.z - anchorZ
			local dxB, dzB = b.position.x - anchorX, b.position.z - anchorZ
			local distA, distB = dxA * dxA + dzA * dzA, dxB * dxB + dzB * dzB
			if distA == distB then
				return (a.nodeId or 0) < (b.nodeId or 0)
			end
			return distA < distB
		end)
	end

	-- Map the entries to live engine scene nodes. The primary matcher
	-- (IAMapInitJob.findRuntimeNodeForXmlEntry) uses the real map-I3D reference data; ReferenceNodes
	-- without a #name fall back to filename basename matching.
	-- R17: the scene-graph list is built incrementally over frames (SCAN_NODES_PER_FRAME per call);
	-- until it is complete the quest reports a "loading" state instead of blocking the main thread.
	if not self:_advanceRuntimeNodeScan() then
		self:_setInitState(runtime, "loading", "scene graph")
		return nil
	end
	local runtimeNodes = self._runtimeNodeScan ~= nil and self._runtimeNodeScan.list or nil
	self:_setInitState(runtime, "ready")
	local objects = {}
	local unresolved = 0
	local seenNodeIds = {}
	for _, chosen in ipairs(entries) do
		local object = self:resolveEntryToObject(chosen, target, runtimeNodes)
		if object ~= nil and object.nodeId ~= nil and object.x ~= nil and object.z ~= nil
			and not seenNodeIds[object.nodeId] then
			seenNodeIds[object.nodeId] = true
			table.insert(objects, object)
		elseif object == nil or object.nodeId == nil then
			unresolved = unresolved + 1
		end
	end

	if #objects == 0 then
		if resolveState == nil or resolveState.found ~= false then
			IAprintConsole("IAWorldObjectTransport:_resolveObjectTargets", string.format("worldObjectTransport: matched '%s' but could not resolve it to a scene node", target))
		end
		self:_setInitState(runtime, "failed", "object not mappable to a scene node")
		if runtime ~= nil then
			runtime.iaWorldObjectResolveState = { stepId = step.id, found = false, attemptedAt = now }
		end
		return nil
	end

	if runtime ~= nil then
		runtime.iaWorldObjectTargets = { stepId = step.id, objects = objects }
		runtime.iaWorldObjectResolveState = { stepId = step.id, found = true, attemptedAt = now }
		IAprintDebug("IAWorldObjectTransport:_resolveObjectTargets", string.format("worldObjectTransport: %d candidate(s) resolved for '%s' (%d not mappable), first at (%.1f, %.1f)",
			#objects, target, unresolved, objects[1].x or 0, objects[1].z or 0))
	end
	return objects
end

--- Node ids already dismantled for this run.
local function buildDismantledNodeIdSet(runtime)
	local set = {}
	for _, record in ipairs(runtime ~= nil and runtime.iaWorldObjectsDismantled or {}) do
		if record ~= nil and record.nodeId ~= nil then
			set[record.nodeId] = true
		end
	end
	return set
end

--- Next object to dismantle (marker + keybind target): the first resolved object of the step that
--- is not dismantled yet. Returns the single-object record shape used everywhere else.
function IAWorldObjectTransport:findObjectNode(runtime, step)
	-- Installed/not-yet-released single record: keep the historical meaning for callers that ask
	-- for "the object of this run" while the target list cannot be resolved yet (e.g. save reload).
	if runtime ~= nil and runtime.iaWorldObject ~= nil and runtime.iaWorldObject.nodeId ~= nil
		and runtime.iaWorldObjectInstalled ~= true then
		local dismantled = buildDismantledNodeIdSet(runtime)
		if not dismantled[runtime.iaWorldObject.nodeId] then
			local live = runtime.iaWorldObjectTarget
			if live ~= nil and live.nodeId == runtime.iaWorldObject.nodeId then
				return live
			end
			local pose = runtime.iaWorldObject.pose
			if pose ~= nil and pose.x ~= nil and pose.z ~= nil then
				return { nodeId = runtime.iaWorldObject.nodeId, x = pose.x, y = pose.y, z = pose.z, rotationY = pose.rotationY }
			end
			return runtime.iaWorldObject
		end
	end

	local objects = self:_resolveObjectTargets(runtime, step)
	if objects == nil then
		-- Fall back to the last cached pose (marker stays stable while map data is unavailable).
		local cached = runtime ~= nil and runtime.iaWorldObjectTarget or nil
		if cached ~= nil and cached.x ~= nil and cached.z ~= nil then
			return cached
		end
		return nil
	end

	local dismantled = buildDismantledNodeIdSet(runtime)
	for _, object in ipairs(objects) do
		if object.nodeId ~= nil and not dismantled[object.nodeId] then
			if runtime ~= nil then
				runtime.iaWorldObjectTarget = object
			end
			return object
		end
	end
	return nil
end

--- Hide the static node and spawn the movable prop in its place.
function IAWorldObjectTransport:dismantleObject(runtime, step, object)
	local pose = { x = object.x, y = object.y or 0, z = object.z, rotationY = object.rotationY or 0 }
	if IAHelper ~= nil and type(IAHelper.iaSetNodeSubtreeVisible) == "function" then
		IAHelper.iaSetNodeSubtreeVisible(object.nodeId, false)
	elseif setVisibility ~= nil then
		IAsafeCall("IAWorldObjectTransport.hideObject", setVisibility, object.nodeId, false)
	end
	if iaSetNodeSubtreeCollision ~= nil then
		iaSetNodeSubtreeCollision(object.nodeId, false)
	end

	local item = nil
	if self.owner ~= nil and self.owner.itemProvisioning ~= nil and type(self.owner.itemProvisioning.provisionPropAtPose) == "function" then
		-- Prefer the dismantled object's own i3d as the prop visual, so the transported item looks
		-- like the exact lamp that was dismantled (falls back to the step's <propFilename>).
		local visualOverride = object.referenceFilename
		item = self.owner.itemProvisioning:provisionPropAtPose(runtime, step, pose, visualOverride)
	end
	if item == nil then
		if IAHelper ~= nil and type(IAHelper.iaSetNodeSubtreeVisible) == "function" then
			IAHelper.iaSetNodeSubtreeVisible(object.nodeId, true)
		elseif setVisibility ~= nil then
			IAsafeCall("IAWorldObjectTransport.showObject", setVisibility, object.nodeId, true)
		end
		if iaSetNodeSubtreeCollision ~= nil then
			iaSetNodeSubtreeCollision(object.nodeId, true)
		end
		return false, "movable prop spawn failed"
	end

	-- R16 multi-object dismantle: keep a list of every object removed in this run (persisted as a
	-- list in the savegame). `iaWorldObject` stays the last record for the install flow / legacy
	-- readers; `iaWorldObjectDismantled` only becomes true once the run's random count is reached.
	local record = {
		nodeId = object.nodeId,
		pose = pose,
		spawnStepId = step.id,
		name = object.name,
		referenceFilename = object.referenceFilename,
	}
	runtime.iaWorldObjectsDismantled = runtime.iaWorldObjectsDismantled or {}
	table.insert(runtime.iaWorldObjectsDismantled, record)
	runtime.iaWorldObject = record
	runtime.iaWorldObjectTarget = object
	runtime.iaWorldObjectInstalled = false

	local required = self:getDismantleCount(runtime, step)
	local objects = runtime.iaWorldObjectTargets ~= nil and runtime.iaWorldObjectTargets.objects or nil
	if objects ~= nil and #objects > 0 then
		required = math.min(required, #objects)
	end
	runtime.iaWorldObjectsDismantleRequired = required
	runtime.iaWorldObjectDismantled = (#runtime.iaWorldObjectsDismantled >= required)
	IAprintDebug("IAWorldObjectTransport:dismantleObject", string.format("worldObjectTransport: dismantled '%s' (node %d), prop spawned (%d/%d)",
		tostring(object.name), object.nodeId, #runtime.iaWorldObjectsDismantled, required))
	return true
end

--- Hide the static node and spawn the movable prop in its place. Acts ONLY on the object the quest
--- resolved (the one the 3D world marker points at); the player must stand next to it.
--- With <amountMin>/<amountMax> the step stays open until that many objects were dismantled; every
--- press targets the next remaining object (findObjectNode skips already dismantled nodes).
function IAWorldObjectTransport:tryDismantle(runtime, step)
	local required = self:getDismantleCount(runtime, step)
	local objects = runtime.iaWorldObjectTargets ~= nil and runtime.iaWorldObjectTargets.objects or nil
	if objects ~= nil and #objects > 0 then
		required = math.min(required, #objects)
	end
	if runtime.iaWorldObjectsDismantled ~= nil and #runtime.iaWorldObjectsDismantled >= required then
		return false, "already dismantled"
	end
	local object = self:findObjectNode(runtime, step)
	if object == nil then
		return false, "static object not found"
	end
	if object.nodeId == nil or object.nodeId == 0 then
		return false, "static object not resolvable to a scene node"
	end
	local dist = self:distanceTo(object.x, object.z)
	local threshold = self:getStepThreshold(step)
	if dist == nil or dist > threshold then
		return false, string.format("too far from object (%.1fm > %.0fm)", tostring(dist), threshold)
	end
	return self:dismantleObject(runtime, step, object)
end

--- Remove the transported prop and re-show the static node (moved to the install target pose).
function IAWorldObjectTransport:tryInstall(runtime, step, context)
	if runtime.iaWorldObjectDismantled ~= true then
		return false, "nothing dismantled"
	end
	if runtime.iaWorldObjectInstalled == true then
		return false, "already installed"
	end
	local record = runtime.iaWorldObject
	if record == nil or record.nodeId == nil then
		return false, "no dismantle record"
	end

	local target = record.pose
	if step ~= nil and step.position ~= nil and step.position.selector ~= nil
		and self.owner ~= nil and self.owner.positionResolver ~= nil then
		local resolveContext = context or {}
		resolveContext.questRuntime = runtime
		resolveContext.questStepId = step.id
		local ok, resolved = IAsafeCall("IAWorldObjectTransport.resolveStepPosition",
			self.owner.positionResolver.resolve, self.owner.positionResolver, step.position, resolveContext)
		if ok and resolved ~= nil and resolved.x ~= nil and resolved.z ~= nil then
			target = resolved
		end
	end

	local dist = self:distanceTo(target.x, target.z)
	local threshold = self:getStepThreshold(step)
	if dist == nil or dist > threshold then
		return false, string.format("too far from install target (%.1fm > %.0fm)", tostring(dist), threshold)
	end

	if self.owner ~= nil and self.owner.itemProvisioning ~= nil and type(self.owner.itemProvisioning.releaseStep) == "function" then
		self.owner.itemProvisioning:releaseStep(runtime, record.spawnStepId)
	end

	local nodeId = record.nodeId
	if nodeId ~= nil and nodeId ~= 0 then
		if target ~= nil and target.x ~= nil and setWorldTranslation ~= nil then
			IAsafeCall("IAWorldObjectTransport.setObjectPosition",
				setWorldTranslation, nodeId, target.x, target.y or 0, target.z)
		end
		if target ~= nil and target.rotationY ~= nil and setWorldRotation ~= nil then
			IAsafeCall("IAWorldObjectTransport.setObjectRotation",
				setWorldRotation, nodeId, 0, target.rotationY, 0)
		end
		if IAHelper ~= nil and type(IAHelper.iaSetNodeSubtreeVisible) == "function" then
			IAHelper.iaSetNodeSubtreeVisible(nodeId, true)
		elseif setVisibility ~= nil then
			IAsafeCall("IAWorldObjectTransport.showObject", setVisibility, nodeId, true)
		end
		if iaSetNodeSubtreeCollision ~= nil then
			iaSetNodeSubtreeCollision(nodeId, true)
		end
	end

	runtime.iaWorldObjectInstalled = true
	runtime.iaWorldObject = nil
	-- The re-installed object is restored: nothing left for release() to keep hidden/restore.
	runtime.iaWorldObjectsDismantled = nil
	runtime.iaWorldObjectDismantled = nil
	IAprintDebug("IAWorldObjectTransport:tryInstall", "worldObjectTransport: object installed")
	return true
end

--- Keybind entry point (called from IANeighbours when the dismantle keybind is pressed).
function IAWorldObjectTransport:handleKeybind(context)
	local runtime, step = self:getCurrentWorldObjectStep()
	if runtime == nil or step == nil then
		return false, "no active world-object step"
	end
	if step.type == "dismantle_world_object" then
		return self:tryDismantle(runtime, step)
	elseif step.type == "install_world_object" then
		return self:tryInstall(runtime, step, context)
	end
	return false, "unknown step"
end

--- True when the quest definition still contains an install_world_object step. A dismantle quest
--- without one is a "remove & trash" run: the static object is meant to disappear permanently once
--- the run is completed (it was disposed of), instead of being re-installed somewhere.
function IAWorldObjectTransport:hasInstallStep(runtime)
	local steps = runtime ~= nil and runtime.definition ~= nil and runtime.definition.steps or nil
	if steps ~= nil then
		for _, candidate in ipairs(steps) do
			if candidate ~= nil and candidate.type == "install_world_object" then
				return true
			end
		end
	end
	return false
end

--- Roll back any dangling dismantle state when the quest ends/resets without being installed.
-- finishState distinguishes a completed "remove & trash" run (keep the static node hidden) from a
-- reset/failed run (restore the object so the world is not left without it).
function IAWorldObjectTransport:release(runtime, finishState)
	if runtime == nil then
		return
	end
	local records = runtime.iaWorldObjectsDismantled
	-- Backwards-compatible single-record runtime (a run saved by an older build).
	if (records == nil or #records == 0) and runtime.iaWorldObject ~= nil and runtime.iaWorldObject.nodeId ~= nil
		and runtime.iaWorldObjectDismantled == true and runtime.iaWorldObjectInstalled ~= true then
		records = { runtime.iaWorldObject }
	end
	local target = runtime.iaWorldObjectTarget
	if records ~= nil and #records > 0 and runtime.iaWorldObjectInstalled ~= true then
		local disposed = finishState == "completed" and not self:hasInstallStep(runtime)
		if disposed then
			-- Persist the removal so a savegame reload keeps the static nodes hidden (the map
			-- reload always re-shows them). Restored by restorePendingDismantle() on load.
			-- R16: a list, because one run can remove 1-4 objects.
			local removed = {}
			for _, record in ipairs(records) do
				if record ~= nil and record.nodeId ~= nil then
					table.insert(removed, {
						spawnStepId = record.spawnStepId,
						pose = record.pose,
						name = record.name,
						referenceFilename = record.referenceFilename,
					})
				end
			end
			local first = removed[1]
			runtime.iaWorldObjectRemoved = {
				objects = removed,
				spawnStepId = first ~= nil and first.spawnStepId or (target ~= nil and records[1].spawnStepId) or nil,
				pose = first ~= nil and first.pose or nil,
				name = first ~= nil and first.name or (target ~= nil and target.name or nil),
				referenceFilename = first ~= nil and first.referenceFilename or (target ~= nil and target.referenceFilename or nil),
			}
		else
			runtime.iaWorldObjectRemoved = nil
			for _, record in ipairs(records) do
				if record ~= nil and record.nodeId ~= nil then
					if IAHelper ~= nil and type(IAHelper.iaSetNodeSubtreeVisible) == "function" then
						IAHelper.iaSetNodeSubtreeVisible(record.nodeId, true)
					elseif setVisibility ~= nil then
						IAsafeCall("IAWorldObjectTransport.restoreObjectVisibility",
							setVisibility, record.nodeId, true)
					end
					if iaSetNodeSubtreeCollision ~= nil then
						iaSetNodeSubtreeCollision(record.nodeId, true)
					end
				end
			end
		end
	end
	-- Release the spawned props once per spawn step (all records of a multi-object run share it).
	local releasedSteps = {}
	if self.owner ~= nil and self.owner.itemProvisioning ~= nil and type(self.owner.itemProvisioning.releaseStep) == "function" then
		for _, record in ipairs(records or {}) do
			local stepId = record ~= nil and record.spawnStepId or nil
			if stepId ~= nil and not releasedSteps[stepId] then
				releasedSteps[stepId] = true
				self.owner.itemProvisioning:releaseStep(runtime, stepId)
			end
		end
		if runtime.iaWorldObject ~= nil and runtime.iaWorldObject.spawnStepId ~= nil
			and not releasedSteps[runtime.iaWorldObject.spawnStepId] then
			releasedSteps[runtime.iaWorldObject.spawnStepId] = true
			self.owner.itemProvisioning:releaseStep(runtime, runtime.iaWorldObject.spawnStepId)
		end
	end
	runtime.iaWorldObject = nil
	runtime.iaWorldObjectTarget = nil
	runtime.iaWorldObjectTargets = nil
	runtime.iaWorldObjectsDismantled = nil
	runtime.iaWorldObjectsDismantleRequired = nil
	runtime.iaWorldObjectDismantleCounts = nil
	runtime.iaWorldObjectResolveState = nil
	runtime.iaWorldObjectInitState = nil
	runtime.iaWorldObjectInitDetail = nil
	runtime.iaWorldObjectDismantled = nil
	runtime.iaWorldObjectInstalled = nil
end

--- Restore a dismantled/removed world object after a savegame reload. The map always reloads static
--- nodes visible and runtime-spawned props are not saved, so the saved state (runtime.iaWorldObjectRestore)
--- re-resolves the same static node, hides it again and — for a still-active dismantle quest — re-spawns
--- the movable prop at the original dismantle pose. Called every frame from IAQuestManager until the
--- map reference data is ready and the restore has run.
--- @return boolean true when nothing is left to restore (or already restored)
function IAWorldObjectTransport:restorePendingDismantle(runtime)
	local saved = runtime ~= nil and runtime.iaWorldObjectRestore or nil
	if saved == nil or saved.spawnStepId == nil then
		return true
	end
	-- Find the dismantle step in the definition: its worldObjectName/ref drive the matching.
	local dismantleStep = nil
	local steps = runtime.definition ~= nil and runtime.definition.steps or nil
	if steps ~= nil then
		for _, candidate in ipairs(steps) do
			if candidate ~= nil and candidate.id == saved.spawnStepId then
				dismantleStep = candidate
				break
			end
		end
	end
	if dismantleStep == nil then
		runtime.iaWorldObjectRestore = nil
		return true
	end

	-- Saved records: R16 persists a list (1-4 objects); an older save has a single pose.
	local savedObjects = saved.objects
	if type(savedObjects) ~= "table" or #savedObjects == 0 then
		savedObjects = { {
			spawnStepId = saved.spawnStepId,
			pose = saved.pose,
			name = saved.name,
			referenceFilename = saved.referenceFilename,
		} }
	end
	local firstPose = savedObjects[1] ~= nil and savedObjects[1].pose or nil

	-- Pin the resolution order to the first saved world position so the same objects are restored,
	-- then match every saved record to its closest resolved node.
	local pinned = {
		id = dismantleStep.id,
		type = dismantleStep.type,
		worldObjectRef = dismantleStep.worldObjectRef,
		worldObjectName = dismantleStep.worldObjectName,
		worldObjectExactName = dismantleStep.worldObjectExactName,
		worldObjectX = firstPose ~= nil and firstPose.x or nil,
		worldObjectZ = firstPose ~= nil and firstPose.z or nil,
	}
	local objects = self:_resolveObjectTargets(runtime, pinned)
	if objects == nil or #objects == 0 then
		-- Map reference data is still loading (or the object is not resolvable yet): retry next frame.
		return false
	end

	local restored = {}
	local usedNodeIds = {}
	for _, savedRecord in ipairs(savedObjects) do
		local savedPose = savedRecord.pose or {}
		local best, bestDist = nil, math.huge
		for _, object in ipairs(objects) do
			if object.nodeId ~= nil and not usedNodeIds[object.nodeId] and object.x ~= nil and object.z ~= nil then
				if savedPose.x == nil or savedPose.z == nil then
					best = object
					break
				end
				local dx = object.x - savedPose.x
				local dz = object.z - savedPose.z
				local dist = dx * dx + dz * dz
				if dist < bestDist then
					best, bestDist = object, dist
				end
			end
		end
		if best == nil then
			return false
		end
		usedNodeIds[best.nodeId] = true
		-- The map reload re-showed the static node: hide it again and remove its static collision.
		if IAHelper ~= nil and type(IAHelper.iaSetNodeSubtreeVisible) == "function" then
			IAHelper.iaSetNodeSubtreeVisible(best.nodeId, false)
		elseif setVisibility ~= nil then
			IAsafeCall("IAWorldObjectTransport.hideObject", setVisibility, best.nodeId, false)
		end
		if iaSetNodeSubtreeCollision ~= nil then
			iaSetNodeSubtreeCollision(best.nodeId, false)
		end
		table.insert(restored, {
			nodeId = best.nodeId,
			pose = { x = best.x, y = best.y or 0, z = best.z, rotationY = best.rotationY or 0 },
			spawnStepId = savedRecord.spawnStepId or saved.spawnStepId,
			name = savedRecord.name or best.name,
			referenceFilename = savedRecord.referenceFilename or best.referenceFilename,
			object = best,
		})
	end

	if saved.spawnProp ~= false then
		-- Re-spawn one movable prop per dismantled object so the quest can resume at the delivery
		-- step (they all land in the same item record and deliver_to_trash checks every one).
		runtime.iaWorldObjectsDismantled = {}
		for _, record in ipairs(restored) do
			local item = nil
			if self.owner ~= nil and self.owner.itemProvisioning ~= nil then
				item = self.owner.itemProvisioning:provisionPropAtPose(runtime, dismantleStep, record.pose, record.referenceFilename)
			end
			local stored = {
				nodeId = record.nodeId, pose = record.pose, spawnStepId = record.spawnStepId,
				name = record.name, referenceFilename = record.referenceFilename,
			}
			table.insert(runtime.iaWorldObjectsDismantled, stored)
			IAprintConsole("IAWorldObjectTransport:restorePendingDismantle", string.format("worldObjectTransport: restored dismantled '%s' (node %d), prop %s",
				tostring(record.name), record.nodeId, item ~= nil and "re-spawned" or "re-spawn failed"))
		end
		runtime.iaWorldObject = runtime.iaWorldObjectsDismantled[#runtime.iaWorldObjectsDismantled]
		runtime.iaWorldObjectTarget = restored[#restored].object
		runtime.iaWorldObjectInstalled = false
		local required = self:getDismantleCount(runtime, dismantleStep)
		required = math.min(required, #runtime.iaWorldObjectTargets.objects)
		runtime.iaWorldObjectsDismantleRequired = required
		runtime.iaWorldObjectDismantled = (#runtime.iaWorldObjectsDismantled >= required)
		-- The prop cannot be restored onto the trailer it was loaded on, so rewind the active run
		-- to the step right after the dismantle step: the spawn_placeable step re-creates the trash
		-- container (which is likewise not persisted) and then the player is asked to pick the prop
		-- up again instead of a stale "deliver it" objective. A partially dismantled multi-object
		-- run stays on the dismantle step (more objects are still standing).
		if runtime.iaWorldObjectDismantled == true then
			self:rewindToStepAfterDismantle(runtime, saved.spawnStepId)
		end
	else
		-- Completed "remove & trash" run: keep the removal persisted for the next save.
		runtime.iaWorldObjectRemoved = {
			objects = {},
			spawnStepId = saved.spawnStepId,
			pose = restored[1] ~= nil and restored[1].pose or saved.pose,
			name = restored[1] ~= nil and restored[1].name or saved.name,
			referenceFilename = restored[1] ~= nil and restored[1].referenceFilename or saved.referenceFilename,
		}
		for _, record in ipairs(restored) do
			table.insert(runtime.iaWorldObjectRemoved.objects, {
				spawnStepId = record.spawnStepId, pose = record.pose,
				name = record.name, referenceFilename = record.referenceFilename,
			})
		end
		runtime.iaWorldObjectDismantled = true
		IAprintDebug("IAWorldObjectTransport:restorePendingDismantle", string.format("worldObjectTransport: restored %d removed object(s) hidden", #restored))
	end
	runtime.iaWorldObjectRestore = nil
	return true
end

--- Rewind an active run to the step immediately after the dismantle step. Used after a savegame
--- reload: the transported prop re-spawns at the dismantle pose (it cannot be restored onto a
--- trailer), so the objective must go back to "pick it up". Steps after the dismantle step are
--- reset to pending and the next step is made current (a spawn_placeable step re-provisions its
--- container automatically and then advances to the pickup step).
function IAWorldObjectTransport:rewindToStepAfterDismantle(runtime, dismantleStepId)
	local steps = runtime ~= nil and runtime.definition ~= nil and runtime.definition.steps or nil
	if steps == nil or runtime.status ~= "active" then
		return
	end
	local dismantleIndex = nil
	for index, candidate in ipairs(steps) do
		if candidate ~= nil and candidate.id == dismantleStepId then
			dismantleIndex = index
			break
		end
	end
	if dismantleIndex == nil or dismantleIndex >= #steps then
		return
	end
	local nextIndex = dismantleIndex + 1
	local nextStep = steps[nextIndex]
	if nextStep == nil then
		return
	end
	if runtime.stepStates == nil then
		runtime.stepStates = {}
	end
	runtime.stepStates[dismantleStepId] = "completed"
	for index = nextIndex, #steps do
		local candidate = steps[index]
		if candidate ~= nil and candidate.id ~= nil then
			runtime.stepStates[candidate.id] = "pending"
		end
	end
	runtime.currentStepIndex = nextIndex
	runtime.currentStepId = nextStep.id
	runtime.stepStates[nextStep.id] = "active"
	runtime.status = "active"
end
