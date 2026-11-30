-- IAQuestWorldMarker.lua
-- Fields of Stories — 3D world markers for quest targets.
-- Owns the low-level mesh lifecycle (async i3d load, reparent, tint, position, release) so
-- IAQuestManager only drives when/where a quest marker is shown.

IAQuestWorldMarker = {}
IAQuestWorldMarker._mt = Class(IAQuestWorldMarker)

IAQuestWorldMarker.FILENAME = "$data/handTools/shared/treeCutters/chainsawRingSelector.i3d"
IAQuestWorldMarker.GROUND_OFFSET = 0.15
IAQuestWorldMarker.COLOR = {0.4, 0.6, 0.4}
IAQuestWorldMarker.DEFAULT_STYLE = "groundRing"
IAQuestWorldMarker.STYLES = {
	groundRing = {
		filename = IAQuestWorldMarker.FILENAME,
		groundOffset = IAQuestWorldMarker.GROUND_OFFSET,
	},
	downwardArrow = {
		filename = "data/questMarkers/field_survey_down_arrow.i3d",
		groundOffset = 0,
	},
}

--- Singleton instance (lazily created from IAQuestManager).
IAQuestWorldMarker.instance = nil

--- @return table the shared marker manager (created on first use)
function IAQuestWorldMarker.ensure()
	if IAQuestWorldMarker.instance == nil then
		IAQuestWorldMarker.instance = IAQuestWorldMarker.new()
	end
	return IAQuestWorldMarker.instance
end

function IAQuestWorldMarker.new()
	local self = setmetatable({}, IAQuestWorldMarker._mt)
	self.markers = {}
	self._activeKeys = {}
	return self
end

function IAQuestWorldMarker:getStyle(style)
	if IAQuestWorldMarker.STYLES[style] ~= nil then
		return style, IAQuestWorldMarker.STYLES[style]
	end
	return IAQuestWorldMarker.DEFAULT_STYLE, IAQuestWorldMarker.STYLES[IAQuestWorldMarker.DEFAULT_STYLE]
end

function IAQuestWorldMarker:_releaseSharedFile(marker)
	if marker.sharedFileReleased == true then
		return
	end
	if marker.loadRequestId ~= nil and g_i3DManager ~= nil
		and type(g_i3DManager.releaseSharedI3DFile) == "function" then
		IAsafeCall("IAQuestWorldMarker.releaseSharedFile",
			g_i3DManager.releaseSharedI3DFile, g_i3DManager, marker.loadRequestId)
		marker.sharedFileReleased = true
	end
end

--- Async-load callback (engine signature: function(callbackObject, nodeId, failedReason, args)).
--- Reparents and pre-tints the display mesh. The legacy ring is rotated/scaled; the arrow stays
--- Y-up at authored size with its tip pivot at the target, and its yaw is camera-facing in sync().
function IAQuestWorldMarker:_onLoaded(marker)
	return function(callbackObject, nodeId, failedReason)
		if marker == nil or marker.released or marker.nodeId ~= nil then
			if nodeId ~= nil and nodeId ~= 0 then
				delete(nodeId)
			end
			if marker ~= nil and marker.released then
				self:_releaseSharedFile(marker)
			end
			return
		end
		if nodeId == nil or nodeId == 0 then
			marker.loaded = false
			self:_releaseSharedFile(marker)
			return
		end
		local node = getChildAt(nodeId, 0)
		if node == nil or node == 0 then
			delete(nodeId)
			marker.loaded = false
			self:_releaseSharedFile(marker)
			return
		end
		link(getRootNode(), node)
		if marker.style == "groundRing" then
			-- The ring circle lives in the node's YZ plane (normal = local X, like the chainsaw
			-- selector); rotate +90° about Z so the normal points up and the ring lies flat (XZ).
			setRotation(node, 0, 0, math.pi * 0.5)
		end
		if marker.style == "groundRing" then
			local color = IAQuestWorldMarker.COLOR
			setShaderParameter(node, "colorScale", color[1], color[2], color[3], 1, false)
		end
		setVisibility(node, false)
		delete(nodeId)
		marker.nodeId = node
		marker.loaded = true
	end
end

--- Lazily load a marker mesh for one key. Style changes release the previous node/reference.
function IAQuestWorldMarker:getOrCreate(key, style)
	local resolvedStyle, styleConfig = self:getStyle(style)
	local marker = self.markers[key]
	if marker ~= nil and marker.style == resolvedStyle then
		return marker
	end
	if marker ~= nil then
		self:release(key)
	end
	if g_i3DManager == nil or type(g_i3DManager.loadSharedI3DFileAsync) ~= "function" then
		return nil
	end
	marker = {
		nodeId = nil,
		loaded = false,
		loadRequestId = nil,
		released = false,
		sharedFileReleased = false,
		style = resolvedStyle,
	}
	self.markers[key] = marker
	-- Resolve "$data/..." to a full path the streaming loader understands (the loader itself
	-- does not expand the "$data" alias, so it must be resolved here like the engine does).
	local filename = styleConfig.filename
	if Utils ~= nil and type(Utils.getFilename) == "function" then
		filename = Utils.getFilename(filename, (IANeighbours ~= nil and IANeighbours.dir) or nil)
	end
	marker.loadRequestId = g_i3DManager:loadSharedI3DFileAsync(filename, false, false, self:_onLoaded(marker), marker, nil)
	return marker
end

--- Position/show a marker at a target pose. Creates the mesh on first use.
function IAQuestWorldMarker:sync(key, pose, radius, shouldShow, style)
	local marker = self:getOrCreate(key, style)
	if marker == nil or marker.nodeId == nil then
		-- Marker is still loading (or loading failed); nothing to position yet.
		return
	end
	local _, styleConfig = self:getStyle(marker.style)
	local y = pose.y or 0
	if (y == nil or y == 0) and g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
		y = getTerrainHeightAtWorldPos(g_terrainNode, pose.x, 0, pose.z)
	end
	y = (y or 0) + styleConfig.groundOffset

	if marker.style == "groundRing" then
		setScale(marker.nodeId, 1, radius * 2, radius * 2)
	end
	if marker.style == "downwardArrow" then
		local yaw = nil
		if g_cameraManager ~= nil and type(g_cameraManager.getActiveCamera) == "function"
			and getWorldTranslation ~= nil then
			local okCamera, camera = IAsafeCall("IAQuestWorldMarker.getActiveCamera",
				g_cameraManager.getActiveCamera, g_cameraManager)
			if okCamera and camera ~= nil and camera ~= 0 then
				local okPosition, cameraX, _, cameraZ = IAsafeCall("IAQuestWorldMarker.getCameraPosition",
					getWorldTranslation, camera)
				if okPosition and tonumber(cameraX) ~= nil and tonumber(cameraZ) ~= nil then
					local dirX, dirZ = cameraX - pose.x, cameraZ - pose.z
					if dirX * dirX + dirZ * dirZ > 1e-8 then
						if MathUtil ~= nil and type(MathUtil.getYRotationFromDirection) == "function" then
							local okYaw, cameraYaw = IAsafeCall("IAQuestWorldMarker.getCameraYaw",
								MathUtil.getYRotationFromDirection, dirX, dirZ)
							if okYaw and tonumber(cameraYaw) ~= nil then
								yaw = cameraYaw
							end
						end
						if yaw == nil and type(math.atan2) == "function" then
							yaw = math.atan2(dirX, dirZ)
						end
					end
				end
			end
		end
		if yaw ~= nil then
			marker.yaw = yaw
		else
			yaw = marker.yaw or 0
		end
		setRotation(marker.nodeId, 0, yaw, 0)
	end
	setTranslation(marker.nodeId, pose.x, y, pose.z)
	setVisibility(marker.nodeId, shouldShow)
end

--- Hide a marker (e.g. no resolvable target this frame).
function IAQuestWorldMarker:hide(key)
	local marker = self.markers[key]
	if marker ~= nil and marker.nodeId ~= nil then
		setVisibility(marker.nodeId, false)
	end
end

--- Remove and delete one marker (node + shared file reference).
function IAQuestWorldMarker:release(key)
	local marker = self.markers[key]
	if marker == nil then
		return
	end
	self.markers[key] = nil
	marker.released = true
	if marker.nodeId ~= nil and marker.nodeId ~= 0 then
		delete(marker.nodeId)
		marker.nodeId = nil
	end
	if marker.loaded then
		self:_releaseSharedFile(marker)
	end
end

--- Begin a prune pass: reset the reused active-key set (no per-frame allocation).
function IAQuestWorldMarker:beginPrune()
	for key in pairs(self._activeKeys) do
		self._activeKeys[key] = nil
	end
end

--- Mark a key as still in use during the current prune pass.
function IAQuestWorldMarker:markActive(key)
	self._activeKeys[key] = true
end

--- Release every marker not marked during the prune pass (e.g. the runtime list was replaced on load).
function IAQuestWorldMarker:finishPrune()
	for key in pairs(self.markers) do
		if self._activeKeys[key] == nil then
			self:release(key)
		end
	end
end
