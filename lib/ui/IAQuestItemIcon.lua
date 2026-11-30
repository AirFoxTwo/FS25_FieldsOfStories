-- IAQuestItemIcon.lua
-- Fields of Stories — grab-point markers for quest items.
-- Spawns a flat, non-physics billboard marker (the base game's pulsing glow marker) centred on the
-- item's collision body, so the player can spot the exact item to grab. The marker is a child of the
-- item's body node, so it follows the item and is deleted with it; it is hidden as soon as the item
-- is actually picked up.

IAQuestItemIcon = {}
IAQuestItemIcon._mt = Class(IAQuestItemIcon)

--- Default marker i3d: a base-game additive glow billboard (always faces the camera, gently pulses).
IAQuestItemIcon.DEFAULT_MARKER_FILENAME = "$data/shared/assets/marker/markerIconExclamationMark.i3d"
--- Default height (m) above the body node origin (the collision centre) to place the marker.
--- 0 centres the billboard exactly on the item's collision centre.
IAQuestItemIcon.DEFAULT_HEIGHT_M = 0
--- Uniform scale applied to the billboard marker (about a quarter of the authored size).
IAQuestItemIcon.DEFAULT_SCALE = 0.1875
--- Singleton instance (lazily created from provisioning).
IAQuestItemIcon.instance = nil

--- @return table the shared marker manager (created on first use)
function IAQuestItemIcon.ensure()
	if IAQuestItemIcon.instance == nil then
		IAQuestItemIcon.instance = IAQuestItemIcon.new()
	end
	return IAQuestItemIcon.instance
end

function IAQuestItemIcon.new()
	local self = setmetatable({}, IAQuestItemIcon._mt)
	return self
end

--- Depth-first search for the first SHAPE node in a subtree. Billboard marker i3ds wrap their
--- render shape in a transform group (often next to a point light); we only want the shape, so the
--- item body never gains extra collision or a stray light.
local function findFirstShape(node)
	if node == nil then
		return nil
	end
	if getHasClassId(node, ClassIds.SHAPE) then
		return node
	end
	local numChildren = getNumOfChildren(node)
	for i = 0, numChildren - 1 do
		local found = findFirstShape(getChildAt(node, i))
		if found ~= nil then
			return found
		end
	end
	return nil
end

--- Attach a flat, non-physics billboard marker to the item body node. The first SHAPE in the marker
--- i3d is linked under the body node and positioned at the requested height. Returns the marker node.
--- @param bodyNode entityId item collision body node
--- @param heightM number|nil metres above bodyNode origin (default DEFAULT_HEIGHT_M)
--- @param resolvedMarkerPath string|nil already-resolved i3d path (default DEFAULT_MARKER_FILENAME)
function IAQuestItemIcon:attach(bodyNode, heightM, resolvedMarkerPath)
	if bodyNode == nil or bodyNode == 0 or g_i3DManager == nil then
		return nil
	end
	local path = resolvedMarkerPath
	if path == nil or path == "" then
		path = IAQuestItemIcon.DEFAULT_MARKER_FILENAME
	end
	local mRoot = g_i3DManager:loadSharedI3DFile(path, false, false)
	if mRoot == nil or mRoot == 0 then
		return nil
	end

	local markerNode = findFirstShape(getChildAt(mRoot, 0))
	if markerNode == nil then
		delete(mRoot)
		return nil
	end

	link(bodyNode, markerNode)
	setTranslation(markerNode, 0, heightM or IAQuestItemIcon.DEFAULT_HEIGHT_M, 0)
	setScale(markerNode, IAQuestItemIcon.DEFAULT_SCALE, IAQuestItemIcon.DEFAULT_SCALE, IAQuestItemIcon.DEFAULT_SCALE)
	-- Start hidden; the per-frame sync in IAQuestItemProvisioning shows it once the player is on
	-- foot and near the item.
	setVisibility(markerNode, false)
	delete(mRoot)
	return markerNode
end

--- Set the marker's visibility.
function IAQuestItemIcon:setVisible(markerNode, visible)
	if markerNode ~= nil and markerNode ~= 0 and entityExists(markerNode) then
		setVisibility(markerNode, visible == true)
	end
end

--- Hide a previously attached marker (e.g. once the item has been picked up).
function IAQuestItemIcon:hide(markerNode)
	self:setVisible(markerNode, false)
end
