--
-- Fields of Stories — general-purpose animated map hotspot for mission target positions.
-- Subclasses MapHotspot and uses base-game overlay atlases (default: "mapHotspots.circle",
-- the same animated red circle as vanilla field mission markers).
--

IATargetMapHotspot = {}
local IATargetMapHotspot_mt = Class(IATargetMapHotspot, MapHotspot)

--- Default mission-red color (same as vanilla field mission circles).
IATargetMapHotspot.DEFAULT_COLOR = {0.5089, 0.016, 0.016, 1}

--- Default overlay atlas slice id (engine pre-registered "mapHotspots" atlas).
IATargetMapHotspot.DEFAULT_OVERLAY_ID = "mapHotspots.circle"

--- On-map marker size (GUI pixels) used when the hotspot is first created.
IATargetMapHotspot.MAP_MARKER_SIZE_PX = 88
--- Minimum on-map marker size (GUI pixels) the zoom-based scaling may not go below.
IATargetMapHotspot.MIN_MAP_MARKER_SIZE_PX = 64
--- Solid center dot size as a fraction of the ring size (turns the thin ring into a bold target).
IATargetMapHotspot.CENTER_DOT_RATIO = 0.38

--- Create a new target map hotspot.
--- @param worldX   number   World X position
--- @param worldZ   number   World Z position
--- @param radius   number|nil  World-space radius in meters (default 50)
--- @param overlayId string|nil Overlay atlas slice id (default "mapHotspots.circle")
--- @param color    table|nil   {r, g, b, a} (default mission red)
--- @param label    string|nil  optional text label rendered under the marker (e.g. "Loan car")
--- @return table|nil new MapHotspot instance, or nil if engine overlay is unavailable
function IATargetMapHotspot.new(worldX, worldZ, radius, overlayId, color, label)
    if MapHotspot == nil or g_overlayManager == nil or g_currentMission == nil then
        return nil
    end
    if worldX == nil or worldZ == nil then
        return nil
    end

    local self = MapHotspot.new(IATargetMapHotspot_mt)
    local w, h = getNormalizedScreenValues(IATargetMapHotspot.MAP_MARKER_SIZE_PX, IATargetMapHotspot.MAP_MARKER_SIZE_PX)
    self.width = w
    self.height = h
    self.label = label

    local sliceId = overlayId or IATargetMapHotspot.DEFAULT_OVERLAY_ID
    self.circle = g_overlayManager:createOverlay(sliceId, 0, 0, w, h)
    if self.circle == nil then
        if self.delete ~= nil then
            IAsafeCall("IATargetMapHotspot.delete", function() self:delete() end)
        end
        return nil
    end

    local col = color or IATargetMapHotspot.DEFAULT_COLOR
    self.circle:setColor(unpack(col))

    -- Bold solid center dot: the base "circle" slice is a thin ring, so a filled center
    -- makes the destination readable even at a glance.
    if g_plainColorSliceId ~= nil then
        local cw = w * IATargetMapHotspot.CENTER_DOT_RATIO
        local ch = h * IATargetMapHotspot.CENTER_DOT_RATIO
        self.center = g_overlayManager:createOverlay(g_plainColorSliceId, 0, 0, cw, ch)
        if self.center ~= nil then
            self.center:setColor(unpack(col))
        end
    end

    self.worldRadius = radius or 50
    self.forceNoRotation = true
    self:setWorldPosition(worldX, worldZ)
    return self
end

--- Update the rendered text label (nil clears it).
function IATargetMapHotspot:setLabel(label)
    self.label = label
end

function IATargetMapHotspot:delete()
    IATargetMapHotspot:superClass().delete(self)
    if self.circle ~= nil then
        self.circle:delete()
        self.circle = nil
    end
    if self.center ~= nil then
        self.center:delete()
        self.center = nil
    end
end

--- Auto-scale the circle radius based on current map zoom level.
--- Called by the engine each frame while visible on the map.
function IATargetMapHotspot:postUpdate(dt)
    if g_currentMission == nil or g_currentMission.hud == nil then
        return
    end
    local ingameMap = g_currentMission.hud:getIngameMap()
    if ingameMap == nil or ingameMap.layout == nil then
        return
    end
    local mapW, mapH = ingameMap.layout:getMapSize()
    local w = self.worldRadius / ingameMap.worldSizeX * mapW
    local h = self.worldRadius / ingameMap.worldSizeZ * mapH
    -- Keep the marker readable at every zoom level instead of collapsing into a dot.
    local minW, minH = getNormalizedScreenValues(IATargetMapHotspot.MIN_MAP_MARKER_SIZE_PX, IATargetMapHotspot.MIN_MAP_MARKER_SIZE_PX)
    w = math.max(w, minW)
    h = math.max(h, minH)
    if self.circle ~= nil then
        self.circle:setDimension(w, h)
    end
    if self.center ~= nil then
        self.center:setDimension(w * IATargetMapHotspot.CENTER_DOT_RATIO, h * IATargetMapHotspot.CENTER_DOT_RATIO)
    end
end

function IATargetMapHotspot:getWidth()
    return self.circle == nil and 0 or self.circle.width
end

function IATargetMapHotspot:getHeight()
    return self.circle == nil and 0 or self.circle.height
end

function IATargetMapHotspot:getDimension()
    if self.circle == nil then
        return 0, 0
    else
        return self.circle.width, self.circle.height
    end
end

function IATargetMapHotspot:setScale(scale) end

function IATargetMapHotspot:getCategory()
    return MapHotspot.CATEGORY_MISSION
end

function IATargetMapHotspot:getIsPersistent()
    return false
end

function IATargetMapHotspot:getRenderLast()
    return false
end

function IATargetMapHotspot:render(x, y, rotation, small)
    local circle = self.circle
    if circle ~= nil then
        circle:setPosition(x, y)
        circle:setColor(nil, nil, nil, IngameMap.alpha)
        circle:render()
    end

    local center = self.center
    if center ~= nil then
        local cw = center.width or 0
        local ch = center.height or 0
        local bw = circle ~= nil and circle.width or 0
        local bh = circle ~= nil and circle.height or 0
        center:setPosition(x + (bw - cw) * 0.5, y + (bh - ch) * 0.5)
        center:setColor(nil, nil, nil, IngameMap.alpha)
        center:render()
    end

    -- Optional text label under the marker (e.g. "Leihwagen" / "Loan car"). Rendered in screen
    -- space below the ring; keep the same alpha as the ring so it fades with the map UI.
    if self.label ~= nil and self.label ~= "" and renderText ~= nil then
        local fontSize = small and 0.011 or 0.013
        local bh = circle ~= nil and circle.height or self.height or 0
        setTextAlignment(RenderText.ALIGN_CENTER)
        setTextColor(1, 1, 1, IngameMap.alpha or 1)
        renderText(x, y + bh * 0.5 + fontSize * 1.4, fontSize, self.label)
        setTextColor(1, 1, 1, 1)
    end
end
