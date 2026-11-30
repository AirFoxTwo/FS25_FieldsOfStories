--
-- Map init dialog ("Settings" entry of the phone shell, formerly SHIFT+F3).
--
-- Map places are placed and removed exclusively in the construction menu (ConstructionFoSGUI +
-- IAPlaceablePlacementDetector). This dialog keeps the character overview (Story tab) and the
-- character/general maintenance tools and only opens the construction menu for placement work.
--
IAMapInitDialogGUI = {}
IAMapInitDialogGUI.modInstance = nil
IAMapInitDialogGUI.dialog = nil
IAMapInitDialogGUI.selectedCharacterIndex = 1
-- Active dialog tab: "story" (character relationships) or "settings" (character + cleanup tools).
IAMapInitDialogGUI.activeTab = "story"

--- In-game HUD notification of this dialog.
function IAMapInitDialogGUI.showMapInitOkNotification(text)
	if text == nil then
		return
	end
	local s = tostring(text)
	if s == "" then
		return
	end
	IAsafeCall("IAMapInitDialogGUI.showNotification", function()
		if g_currentMission ~= nil and g_currentMission.addIngameNotification ~= nil and FSBaseMission ~= nil and FSBaseMission.INGAME_NOTIFICATION_OK ~= nil then
			g_currentMission:addIngameNotification(FSBaseMission.INGAME_NOTIFICATION_OK, s)
		end
	end)
end

--- Set button color: green when the state is good, default dark otherwise.
function IAMapInitDialogGUI.setButtonColor(button, countGood)
	if button == nil or button.setImageColor == nil then
		return
	end
	if g_gui == nil or GuiUtils == nil or GuiOverlay == nil then
		return
	end
	local preset = countGood and (g_gui.presets and g_gui.presets["fs25_colorGreen"]) or (g_gui.presets and g_gui.presets["fs25_colorMainDark_90"])
	if preset == nil then
		return
	end
	local colorArray = GuiUtils.getColorArray(preset)
	if colorArray then
		button:setImageColor(GuiOverlay.STATE_NORMAL, unpack(colorArray))
		button:setImageColor(GuiOverlay.STATE_HIGHLIGHTED, unpack(colorArray))
		button:setImageColor(GuiOverlay.STATE_FOCUSED, unpack(colorArray))
	end
end

local function iaSafeText(v)
	if v == nil then
		return "-"
	end
	local s = tostring(v)
	s = s:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
	if s == "" then
		return "-"
	end
	return s
end

local function iaBasenameNoExt(path)
	if path == nil then
		return nil
	end
	local s = tostring(path)
	s = s:gsub("\\", "/")
	local base = s:match("([^/]+)$") or s
	base = base:gsub("%.xml$", "")
	return base
end

--- Resolve a situation id to a human-readable name (from loaded situation configs).
-- Uses IASituationConfig.intent as the "name" (fallback: type).
function IAMapInitDialogGUI.getSituationDisplayNameById(situationId)
	if situationId == nil then
		return nil
	end
	local sid = tostring(situationId)
	IAMapInitDialogGUI._situationNameById = IAMapInitDialogGUI._situationNameById or {}
	local cached = IAMapInitDialogGUI._situationNameById[sid]
	if cached ~= nil then
		return cached
	end

	local configs = IANeighbours and IANeighbours.situationConfigs or nil
	local best = nil
	if configs ~= nil then
		for _, cfg in ipairs(configs) do
			if cfg ~= nil and cfg.id ~= nil and tostring(cfg.id) == sid then
				best = cfg.intent or cfg.type or cfg.id
				break
			end
		end
	end
	if best == nil or tostring(best) == "" then
		best = sid
	end
	best = tostring(best)
	IAMapInitDialogGUI._situationNameById[sid] = best
	return best
end

--- Display label for one IA vehicle entry (same rules as the vehicles list).
function IAMapInitDialogGUI.getDisplayNameForIaVehicle(v)
	if v == nil then
		return nil
	end
	local label = nil
	if v.vehicle ~= nil and v.vehicle.getName ~= nil then
		local ok, name = IAsafeCall("IAMapInitDialogGUI.getVehicleName",
			v.vehicle.getName, v.vehicle)
		if ok and name ~= nil and tostring(name) ~= "" then
			label = tostring(name)
		end
	end
	if label == nil then
		local typeStr = v.type ~= nil and tostring(v.type) or nil
		local catStr = v.category ~= nil and tostring(v.category) or nil
		local xmlBase = iaBasenameNoExt(v.xmlFilename)
		label = xmlBase or typeStr or catStr or v.uniqueId or v.externalId
	end
	if label == nil then
		return nil
	end
	return iaSafeText(label)
end

--- Locate the loaded IASituationConfig for a situation id (used to enrich schedule rows with intent/type/fieldwork).
function IAMapInitDialogGUI.getSituationConfigById(situationId)
	if situationId == nil then
		return nil
	end
	local sid = tostring(situationId)
	local configs = IANeighbours and IANeighbours.situationConfigs or nil
	if configs == nil then
		return nil
	end
	for _, cfg in ipairs(configs) do
		if cfg ~= nil and cfg.id ~= nil and tostring(cfg.id) == sid then
			return cfg
		end
	end
	return nil
end

--- Resolve a fruit type index (number) to its uppercase fruit type name (e.g. "WHEAT").
local function iaResolveFruitTypeName(idx)
	if idx == nil then
		return nil
	end
	local n = tonumber(idx)
	if n == nil then
		return nil
	end
	if g_fruitTypeManager == nil or g_fruitTypeManager.getFruitTypeByIndex == nil then
		return tostring(n)
	end
	local ok, ft = IAsafeCall("IAMapInitDialogGUI.getFruitTypeByIndex",
		g_fruitTypeManager.getFruitTypeByIndex, g_fruitTypeManager, n)
	if not ok or ft == nil then
		return tostring(n)
	end
	return ft.name or tostring(n)
end

--- Format neighbour vehicles as a bullet-ish text list.
function IAMapInitDialogGUI.formatVehiclesList(neighbour)
	local vehicles = neighbour and neighbour.vehicles or nil
	if vehicles == nil or next(vehicles) == nil then
		return "-"
	end

	-- vehicles is a map keyed by uniqueId, not an array (so ipairs/# won't work).
	local list = {}
	for _, v in pairs(vehicles) do
		if v ~= nil then
			list[#list + 1] = v
		end
	end
	table.sort(list, function(a, b)
		local ka = a and (a.uniqueId or a.externalId or a.xmlFilename or "") or ""
		local kb = b and (b.uniqueId or b.externalId or b.xmlFilename or "") or ""
		return tostring(ka) < tostring(kb)
	end)

	local lines = {}
	for _, v in ipairs(list) do
		if v ~= nil then
			local label = IAMapInitDialogGUI.getDisplayNameForIaVehicle(v)
			if label ~= nil and label ~= "" then
				lines[#lines + 1] = "- " .. label
			end
		end
	end
	if #lines == 0 then
		return "-"
	end
	return table.concat(lines, "\n")
end

--- Format current situation info in a user-friendly way.
function IAMapInitDialogGUI.formatCurrentSituation(neighbour)
	if neighbour == nil then
		return "-"
	end
	local s = neighbour.activeSituation
	local id = neighbour.activeSituationId
	if s == nil and id == nil then
		return "-"
	end
	local sid = (s ~= nil and s.id ~= nil) and s.id or id
	local disp = IAMapInitDialogGUI.getSituationDisplayNameById(sid)

	-- Localized format string for place label
	local iaAtPlaceFmt = (g_i18n and g_i18n.getText) and g_i18n:getText("gui_mapinit_detail_at_place_fmt") or nil
	if iaAtPlaceFmt == nil or iaAtPlaceFmt == "" or iaAtPlaceFmt == "gui_mapinit_detail_at_place_fmt" then
		iaAtPlaceFmt = "at %s"
	end

	-- Collect human-readable parts
	local parts = {}
	parts[#parts + 1] = disp  -- e.g. "Harvest wheat"

	if s ~= nil then
		-- Place info (name/type) when available
		if s.place ~= nil then
			local ptype = nil
			if s.place.getSemanticType ~= nil then
				local ok, sem = IAsafeCall("IAMapInitDialogGUI.getPlaceSemanticType",
					s.place.getSemanticType, s.place)
				if ok then ptype = sem end
			end
			if ptype == nil or tostring(ptype) == "" then
				ptype = s.place.type
			end
			if ptype ~= nil and tostring(ptype) ~= "" then
				-- Translate place type
				local l10nKey = "gui_mapinit_place_type_" .. tostring(ptype)
				local placeLabel = (g_i18n and g_i18n.getText) and g_i18n:getText(l10nKey) or nil
				if placeLabel == nil or placeLabel == "" or placeLabel == l10nKey then
					placeLabel = tostring(ptype)
				end
				parts[#parts + 1] = string.format(iaAtPlaceFmt, placeLabel)
			end
		end

		local function addVeh(prefix, iaVeh)
			if iaVeh == nil then return end
			local lbl = IAMapInitDialogGUI.getDisplayNameForIaVehicle(iaVeh)
			if lbl ~= nil and lbl ~= "" then
				parts[#parts + 1] = prefix .. ": " .. lbl
			end
		end
		addVeh("Vehicle", s.vehicle)
		addVeh("Back attachment", s.attachmentBack)
		addVeh("Front attachment", s.attachmentFront)
	end

	if #parts == 0 then
		return disp
	end
	return table.concat(parts, "\n")
end

--- Format the neighbour's planned fieldwork schedule for today in a readable form.
function IAMapInitDialogGUI.formatFieldworkSchedule(neighbour)
	if neighbour == nil then
		return "-"
	end
	local lines = {}

	-- Header: schedule day, daily contract call window, ring counters.
	local headerParts = {}
	-- The scheduler owns situationSchedule*; fieldworkSchedule* is a legacy daily
	-- queue retained for old saves and debug tooling. Prefer the current schedule,
	-- falling back only when loading data that predates the situation schedule.
	local scheduleYear = neighbour.situationScheduleYear or neighbour.fieldworkScheduleYear
	local scheduleMonth = neighbour.situationScheduleMonth or neighbour.fieldworkScheduleMonth
	local scheduleDay = neighbour.situationScheduleDayInPeriod or neighbour.fieldworkScheduleDayInPeriod
	if scheduleYear ~= nil and scheduleMonth ~= nil and scheduleDay ~= nil
	then
		headerParts[#headerParts + 1] = string.format("Day %s-%s-%s",
			tostring(scheduleYear),
			tostring(scheduleMonth),
			tostring(scheduleDay))
	else
		headerParts[#headerParts + 1] = "Day -"
	end
	if neighbour.callPlayerHour ~= nil and neighbour.callPlayerMinute ~= nil then
		headerParts[#headerParts + 1] = string.format("Call at %02d:%02d",
			tonumber(neighbour.callPlayerHour) or 0,
			tonumber(neighbour.callPlayerMinute) or 0)
	else
		headerParts[#headerParts + 1] = "Call time -"
	end
	local openCount = tonumber(neighbour.contractCallRingOpensCount) or 0
	local maxOpens = (IAGameLoopHelper ~= nil and IAGameLoopHelper.CONTRACT_CALL_MAX_RING_OPENS_PER_DAY) or 0
	headerParts[#headerParts + 1] = string.format("Rings: %d / %d", openCount, maxOpens)
	local answered = neighbour.contractCallRingAnsweredToday == true
	headerParts[#headerParts + 1] = answered and "Answered today" or "Not answered yet"
	local fallbackKey = (neighbour.contractFallbackToAiFiredForScheduleKey ~= nil and tostring(neighbour.contractFallbackToAiFiredForScheduleKey) ~= "") and true or false
	headerParts[#headerParts + 1] = fallbackKey and "AI fallback: yes" or "AI fallback: no"
	lines[#lines + 1] = table.concat(headerParts, "  |  ")

	local tasks = neighbour.situationScheduleTasks
	if type(tasks) ~= "table" then
		tasks = neighbour.fieldworkScheduleTasks
	end
	if tasks == nil or #tasks == 0 then
		lines[#lines + 1] = "(No fieldwork planned for today)"
		return table.concat(lines, "\n")
	end

	for i, row in ipairs(tasks) do
		if row ~= nil then
			local status
			if row.acceptedByPlayer == true then
				status = "Player"
			elseif row.contractEnabled == true then
				status = "Contract"
			else
				status = "AI"
			end
			local fid = row.farmlandId ~= nil and tostring(row.farmlandId) or "-"
			local sid = row.situationId ~= nil and tostring(row.situationId) or "-"
			local cfg = IAMapInitDialogGUI.getSituationConfigById(sid)
			local intent = (cfg ~= nil and (cfg.intent or cfg.type)) or sid
			local job = (cfg ~= nil and cfg.fieldwork ~= nil and tostring(cfg.fieldwork) ~= "") and tostring(cfg.fieldwork) or nil

			local parts = { string.format("%d. [%s]", i, status) }
			parts[#parts + 1] = iaSafeText(intent)
			if job ~= nil then
				parts[#parts + 1] = "(" .. iaSafeText(job) .. ")"
			end
			parts[#parts + 1] = "on field " .. fid
			if row.seedFruitTypeIndex ~= nil then
				local seedName = iaResolveFruitTypeName(row.seedFruitTypeIndex)
				if seedName ~= nil and seedName ~= "" then
					parts[#parts + 1] = "- " .. iaSafeText(seedName)
				end
			end
			lines[#lines + 1] = table.concat(parts, " ")
		end
	end
	return table.concat(lines, "\n")
end

--- Set the character selector (wraps around like the prev/next buttons).
function IAMapInitDialogGUI:setSelectedCharacterIndex(newIndex)
	local count = (IANeighbours ~= nil) and #IANeighbours.getNeighboursInCharacterOrder() or 0
	if count <= 0 then
		self.selectedCharacterIndex = 1
		return
	end
	local idx = tonumber(newIndex) or 1
	if idx < 1 then
		idx = count
	elseif idx > count then
		idx = 1
	end
	self.selectedCharacterIndex = idx
end

--- Points required to reach the next relationship level at a given level.
function IAMapInitDialogGUI.getRelationshipThreshold(level)
	local lv = tonumber(level) or 1
	if lv < 1 then
		lv = 1
	end
	return 500 * lv
end

--- Localized relationship type label (Known, Friend, Family, …).
function IAMapInitDialogGUI.getRelationshipDisplayText(neighbour)
	if neighbour == nil or neighbour.relationship == nil then
		return "-"
	end
	local rel = tostring(neighbour.relationship):gsub("^%s+", ""):gsub("%s+$", "")
	if rel == "" then
		return "-"
	end
	local key = "gui_relationship_" .. string.lower(rel):gsub("%s+", "_")
	if g_i18n ~= nil and g_i18n.getText ~= nil then
		local text = g_i18n:getText(key)
		if text ~= nil and text ~= "" and text ~= key then
			return text
		end
	end
	return rel
end

--- Apply character portrait to a story-tab Bitmap (slice atlas or direct DDS fallback).
function IAMapInitDialogGUI.setStoryCharacterPortrait(bitmap, neighbour)
	if bitmap == nil then
		return
	end
	if IANeighbours ~= nil and IANeighbours.registerCharacterPortraitTextures ~= nil then
		IANeighbours.registerCharacterPortraitTextures()
	end
	if neighbour ~= nil and neighbour.id ~= nil and IANeighbours ~= nil and IANeighbours.getCharacterPortraitSliceId ~= nil then
		local sliceId = IANeighbours.getCharacterPortraitSliceId(neighbour.id)
		if sliceId ~= nil and g_overlayManager ~= nil and g_overlayManager.getSliceInfoById ~= nil then
			local slice = g_overlayManager:getSliceInfoById(sliceId)
			if slice ~= nil and bitmap.setImageSlice ~= nil then
				bitmap:setImageSlice(nil, sliceId)
				return
			end
		end
	end
	if neighbour ~= nil and neighbour._characterPortraitImagePathForMap ~= nil and bitmap.setImageFilename ~= nil then
		local path = neighbour:_characterPortraitImagePathForMap()
		if path ~= nil and path ~= "" then
			bitmap:setImageFilename(path)
		end
	end
end

--- Highlight the selected entry in the story-tab character list (green = selected).
function IAMapInitDialogGUI:updateStoryCharacterListHighlight()
	local box = self:getDescendantById("storyCharacterListBox")
	if box == nil or box.elements == nil then
		return
	end
	local selectedIdx = tonumber(self.selectedCharacterIndex) or 1
	for _, el in ipairs(box.elements) do
		if el ~= nil and el.characterIndex ~= nil then
			IAMapInitDialogGUI.setButtonColor(el, el.characterIndex == selectedIdx)
		end
	end
end

--- Build the scrollable story-tab character list from neighbours (one button per character).
function IAMapInitDialogGUI:populateStoryCharacterList()
	local container = self:getDescendantById("storyCharacterListBox")
	local template = self:getDescendantById("storyCharacterButtonTemplate")
	if container == nil or template == nil then
		return
	end
	if template.setVisible ~= nil then
		template:setVisible(false)
	end
	if container.elements ~= nil and container.removeElement ~= nil then
		while #container.elements > 1 do
			container:removeElement(container.elements[#container.elements])
		end
	end
	local neighbours = IANeighbours.getNeighboursInCharacterOrder()
	local selectedIdx = tonumber(self.selectedCharacterIndex) or 1
	for i, n in ipairs(neighbours) do
		local clone = template:clone(container, false, false)
		clone.characterIndex = i
		if clone.setText ~= nil then
			clone:setText(iaSafeText(n.name))
		end
		IAMapInitDialogGUI.setButtonColor(clone, i == selectedIdx)
		if clone.setVisible ~= nil then
			clone:setVisible(true)
		end
	end
	if container.invalidateLayout ~= nil then
		container:invalidateLayout()
	end
	local scroll = self:getDescendantById("storyCharacterListScrollingLayout")
	if scroll ~= nil and scroll.invalidateLayout ~= nil then
		scroll:invalidateLayout()
	end
	self:refreshScrollBoxHeight("storyCharacterListBox", "storyCharacterListScrollingLayout", false, 12, 6)
end

--- Refresh story-tab right panel: portrait, relationship, level, points progress bar.
function IAMapInitDialogGUI:updateStoryCharacterDetailsUI()
	local list = IANeighbours.getNeighboursInCharacterOrder()
	local count = list and #list or 0
	local idx = tonumber(self.selectedCharacterIndex) or 1
	local function set(id, txt)
		local el = self:getDescendantById(id)
		if el ~= nil and el.setText ~= nil then
			el:setText(txt)
		end
	end
	local bg = self:getDescendantById("storyRelationshipProgressBg")
	local fill = self:getDescendantById("storyRelationshipProgressFill")
	local function setProgressFill(fraction)
		if bg == nil or fill == nil or fill.setSize == nil then
			return
		end
		local totalW = (bg.size and bg.size[1]) or 0
		local totalH = (bg.size and bg.size[2]) or (fill.size and fill.size[2]) or 0
		local fillW = 0
		if fraction > 0 and totalW > 0 then
			fillW = math.max(totalW * 0.02, totalW * fraction)
		end
		fill:setSize(fillW, totalH)
	end
	if count <= 0 then
		set("storyCharacterDataTitle", "-")
		set("storyRelationshipValue", "-")
		set("storyRelationshipLevelValue", "-")
		set("storyRelationshipProgressText", "0 / 0")
		setProgressFill(0)
		local portrait = self:getDescendantById("storyCharacterPortrait")
		IAMapInitDialogGUI.setStoryCharacterPortrait(portrait, nil)
		self:updateStoryCharacterListHighlight()
		return
	end
	if idx < 1 then
		idx = 1
	elseif idx > count then
		idx = count
	end
	local n = list[idx]
	set("storyCharacterDataTitle", iaSafeText(n.name))
	set("storyRelationshipValue", IAMapInitDialogGUI.getRelationshipDisplayText(n))
	local level = tonumber(n.relationshipLevel) or 1
	set("storyRelationshipLevelValue", tostring(level))
	local score = tonumber(n.relationshipScore) or 0
	local threshold = IAMapInitDialogGUI.getRelationshipThreshold(level)
	local fmt = (g_i18n ~= nil and g_i18n.getText ~= nil) and g_i18n:getText("gui_mapinit_story_relationship_points_fmt") or nil
	if fmt == nil or fmt == "" or fmt == "gui_mapinit_story_relationship_points_fmt" then
		fmt = "%d / %d"
	end
	set("storyRelationshipProgressText", string.format(fmt, score, threshold))
	local fraction = 0
	if threshold > 0 then
		fraction = math.min(1, math.max(0, score / threshold))
	end
	setProgressFill(fraction)
	local portrait = self:getDescendantById("storyCharacterPortrait")
	IAMapInitDialogGUI.setStoryCharacterPortrait(portrait, n)
	self:updateStoryCharacterListHighlight()
end

function IAMapInitDialogGUI:onClickStoryCharacter(triggerElement)
	local source = triggerElement
	if source == nil then
		local scroll = self:getDescendantById("storyCharacterListScrollingLayout")
		source = scroll and scroll.focusElement
	end
	local idx = source and source.characterIndex
	if idx == nil then
		return
	end
	self:setSelectedCharacterIndex(idx)
	self:updateStoryCharacterListHighlight()
	self:updateStoryCharacterDetailsUI()
end

function IAMapInitDialogGUI:updateCharacterDetailsUI()
	local list = IANeighbours.getNeighboursInCharacterOrder()
	local count = list and #list or 0
	local idx = tonumber(self.selectedCharacterIndex) or 1
	if count <= 0 then
		local label = self:getDescendantById("characterSelectedLabel")
		if label and label.setText then
			label:setText("-")
		end
		local function set(id, txt)
			local el = self:getDescendantById(id)
			if el and el.setText then
				el:setText(txt)
			end
		end
		set("characterDetailName", "-")
		set("characterDetailJob", "-")
		set("characterDetailRole", "-")
		set("characterDetailRelationship", "-")
		set("characterDetailVehiclesList", "-")
		set("characterDetailCurrentSituation", "-")
		set("characterDetailSchedule", "-")
		return
	end
	if idx < 1 then
		idx = 1
	elseif idx > count then
		idx = count
	end
	local n = list[idx]
	local selectedLabel = self:getDescendantById("characterSelectedLabel")
	if selectedLabel and selectedLabel.setText then
		selectedLabel:setText(string.format("%s (%d/%d)", iaSafeText(n.name), idx, count))
	end

	local function set(id, txt)
		local el = self:getDescendantById(id)
		if el and el.setText then
			el:setText(txt)
		end
	end
	set("characterDetailName", iaSafeText(n.name))
	set("characterDetailJob", iaSafeText(n.job))
	set("characterDetailRole", iaSafeText(n.role))

	-- Relationship line: type, level, points combined in a readable format
	local relDisplay = IAMapInitDialogGUI.getRelationshipDisplayText(n)
	local level = tonumber(n.relationshipLevel) or 1
	local score = tonumber(n.relationshipScore) or 0
	local threshold = IAMapInitDialogGUI.getRelationshipThreshold(level)
	local relFmt = (g_i18n ~= nil and g_i18n.getText ~= nil) and g_i18n:getText("gui_mapinit_detail_relationship_fmt") or nil
	if relFmt == nil or relFmt == "" or relFmt == "gui_mapinit_detail_relationship_fmt" then
		relFmt = "%s (Level %d, %d / %d pts)"
	end
	set("characterDetailRelationship", string.format(relFmt, relDisplay, level, score, threshold))

	set("characterDetailVehiclesList", IAMapInitDialogGUI.formatVehiclesList(n))
	set("characterDetailCurrentSituation", IAMapInitDialogGUI.formatCurrentSituation(n))
	set("characterDetailSchedule", IAMapInitDialogGUI.formatFieldworkSchedule(n))

	-- Force layout refresh to avoid overlapping auto-height texts after setText()
	local detailsBox = self:getDescendantById("characterDetailsBox")
	local scroll = self:getDescendantById("characterDetailsScrollingLayout")
	local container = self:getDescendantById("characterDetailsScrollContainer")
	if detailsBox and detailsBox.invalidateLayout then
		detailsBox:invalidateLayout()
	end
	if scroll and scroll.invalidateLayout then
		scroll:invalidateLayout()
	end
	if container and container.invalidateLayout then
		container:invalidateLayout()
	end

	self:refreshCharacterDetailsScrollHeight()

	-- Reset scroll to top on character switch (if supported)
	if scroll and scroll.scrollTo ~= nil then
		scroll:scrollTo(0, true, false)
	end
end

local IAMapInitDialogGUI_mt = Class(IAMapInitDialogGUI, DialogElement)

function IAMapInitDialogGUI.new(target)
	local self = DialogElement.new(target, IAMapInitDialogGUI_mt)
	return self
end

function IAMapInitDialogGUI:setModInstance(modInstance)
	IAMapInitDialogGUI.modInstance = modInstance
end

function IAMapInitDialogGUI:setDialog(dialog)
	self.dialog = dialog
end

--- Resize characterDetailsBox so ScrollingLayout has content height > viewport (same need as place list).
function IAMapInitDialogGUI:refreshCharacterDetailsScrollHeight()
	local scrollBox = self:getDescendantById("characterDetailsBox")
	local scroll = self:getDescendantById("characterDetailsScrollingLayout")
	if scrollBox == nil or scrollBox.setSize == nil then
		return
	end
	if scrollBox.invalidateLayout then
		scrollBox:invalidateLayout()
	end
	if scroll and scroll.invalidateLayout then
		scroll:invalidateLayout()
	end
	local visibleChildren = {}
	for _, child in ipairs(scrollBox.elements or {}) do
		if child and (child.visible == nil or child.visible) then
			table.insert(visibleChildren, child)
		end
	end
	if #visibleChildren == 0 then
		return
	end
	local w = (scrollBox.size and scrollBox.size[1]) or 1
	local firstEl = visibleChildren[1]
	local lastEl = visibleChildren[#visibleChildren]
	local firstTop = (firstEl.position and firstEl.position[2]) or 0
	local lastTop = (lastEl.position and lastEl.position[2]) or 0
	local lastH = (lastEl.size and lastEl.size[2]) or 0
	local refH = (g_referenceScreenHeight and g_referenceScreenHeight > 0) and g_referenceScreenHeight or 1080
	local spacingNorm = 6 / refH
	local span = (lastTop - firstTop) + lastH
	local h = span + spacingNorm * 3
	if span <= 0 and #visibleChildren > 0 then
		h = 0
		for i, el in ipairs(visibleChildren) do
			local sh = (el.size and el.size[2]) or 0
			if i > 1 then
				h = h + spacingNorm
			end
			h = h + sh
		end
		h = h + spacingNorm * 2
	end
	if h <= 0 then
		return
	end
	if scroll and scroll.contentSize and scroll.contentSize > h then
		h = scroll.contentSize
	end
	scrollBox:setSize(w, h)
	if scrollBox.invalidateLayout then
		scrollBox:invalidateLayout()
	end
	if scroll and scroll.invalidateLayout then
		scroll:invalidateLayout()
	end
end

--- Generic scroll-height refresh for a vertical BoxLayout inside a ScrollingLayout.
--- Set `allowShrink` for content that changes between large and small states; otherwise stale
--- ScrollingLayout.contentSize can keep the box at its previous larger height.
--- `extraBottomPx` adds headroom below the last element so it is not clipped by the viewport.
function IAMapInitDialogGUI:refreshScrollBoxHeight(boxId, scrollId, allowShrink, extraBottomPx, elementSpacingPx)
	local scrollBox = self:getDescendantById(boxId)
	local scroll = self:getDescendantById(scrollId)
	if scrollBox == nil or scrollBox.setSize == nil then
		return
	end
	local w = (scrollBox.size and scrollBox.size[1]) or 1
	if allowShrink then
		scrollBox:setSize(w, 0)
	end
	if scrollBox.invalidateLayout then
		scrollBox:invalidateLayout()
	end
	if scroll and scroll.invalidateLayout then
		scroll:invalidateLayout()
	end
	local visibleChildren = {}
	for _, child in ipairs(scrollBox.elements or {}) do
		if child and (child.visible == nil or child.visible) then
			table.insert(visibleChildren, child)
		end
	end
	if #visibleChildren == 0 then
		return
	end
	local firstEl = visibleChildren[1]
	local lastEl = visibleChildren[#visibleChildren]
	local firstTop = (firstEl.position and firstEl.position[2]) or 0
	local lastTop = (lastEl.position and lastEl.position[2]) or 0
	local lastH = (lastEl.size and lastEl.size[2]) or 0
	local refH = (g_referenceScreenHeight and g_referenceScreenHeight > 0) and g_referenceScreenHeight or 1080
	local spacingNorm = ((elementSpacingPx ~= nil and elementSpacingPx) or 6) / refH
	local positionSpan = math.abs(lastTop - firstTop)
	local h = 0
	if positionSpan > 0.000001 and lastH > 0 then
		h = positionSpan + lastH + spacingNorm * 3
	elseif #visibleChildren > 0 then
		h = 0
		for i, el in ipairs(visibleChildren) do
			local sh = (el.size and el.size[2]) or 0
			if i > 1 then
				h = h + spacingNorm
			end
			h = h + sh
		end
		h = h + spacingNorm * 2
	end
	if h <= 0 then
		return
	end
	if extraBottomPx ~= nil and extraBottomPx > 0 then
		h = h + (extraBottomPx / refH)
	end
	if not allowShrink and scroll and scroll.contentSize and scroll.contentSize > h then
		h = scroll.contentSize
	end
	scrollBox:setSize(w, h)
	if scrollBox.invalidateLayout then
		scrollBox:invalidateLayout()
	end
	if scroll and scroll.invalidateLayout then
		scroll:invalidateLayout()
	end
end

function IAMapInitDialogGUI:onOpen()
	IAMapInitDialogGUI:superClass().onOpen(self)
	self:setActiveTab(self.activeTab or "story")
	-- Initialize character details panel
	if self.selectedCharacterIndex == nil then
		self.selectedCharacterIndex = 1
	end
	self:setSelectedCharacterIndex(self.selectedCharacterIndex)
	self:populateStoryCharacterList()
	self:updateStoryCharacterDetailsUI()
	self:updateCharacterDetailsUI()
	-- Second pass after full dialog layout (character texts need measured heights for ScrollingLayout).
	self:refreshCharacterDetailsScrollHeight()
	-- Story progress bar width depends on laid-out container size.
	self:updateStoryCharacterDetailsUI()
end

function IAMapInitDialogGUI:onClickCharacterPrev()
	local list = IANeighbours.getNeighboursInCharacterOrder()
	if list == nil or #list == 0 then
		return
	end
	self:setSelectedCharacterIndex((self.selectedCharacterIndex or 1) - 1)
	self:updateStoryCharacterListHighlight()
	self:updateStoryCharacterDetailsUI()
	self:updateCharacterDetailsUI()
end

function IAMapInitDialogGUI:onClickCharacterNext()
	local list = IANeighbours.getNeighboursInCharacterOrder()
	if list == nil or #list == 0 then
		return
	end
	self:setSelectedCharacterIndex((self.selectedCharacterIndex or 1) + 1)
	self:updateStoryCharacterListHighlight()
	self:updateStoryCharacterDetailsUI()
	self:updateCharacterDetailsUI()
end

--- Highlight the tab buttons according to the active tab (green = active).
function IAMapInitDialogGUI:updateTabButtonHighlight()
	local storyBtn = self:getDescendantById("tabStoryButton")
	local settingsBtn = self:getDescendantById("tabSettingsButton")
	local isStory = (self.activeTab or "story") == "story"
	IAMapInitDialogGUI.setButtonColor(storyBtn, isStory)
	IAMapInitDialogGUI.setButtonColor(settingsBtn, not isStory)
end

--- Switch between the "story" (empty for now) and "settings" tabs.
function IAMapInitDialogGUI:setActiveTab(tabName)
	self.activeTab = tabName or "story"
	local showSettings = self.activeTab == "settings"
	local storyContainer = self:getDescendantById("storyContainer")
	local settingsContainer = self:getDescendantById("settingsContainer")
	if storyContainer then
		storyContainer.ignoreLayout = showSettings
		if storyContainer.setVisible then
			storyContainer:setVisible(not showSettings)
		end
	end
	if settingsContainer then
		settingsContainer.ignoreLayout = not showSettings
		if settingsContainer.setVisible then
			settingsContainer:setVisible(showSettings)
		end
	end
	local contentLayout = self:getDescendantById("contentLayoutElement")
	if contentLayout and contentLayout.invalidateLayout then
		contentLayout:invalidateLayout()
	end
	self:updateTabButtonHighlight()
	if not showSettings then
		self:updateStoryCharacterDetailsUI()
	end
end

function IAMapInitDialogGUI:onClickTabStory()
	self:setActiveTab("story")
end

function IAMapInitDialogGUI:onClickTabSettings()
	self:setActiveTab("settings")
end

function IAMapInitDialogGUI:onClickCancel()
	g_gui:closeDialog(self.dialog)
end

--- Remove the nearest map object whose node name contains "gate" (delete + persist in map config).
function IAMapInitDialogGUI.closeForMaintenanceAction()
	local currentDialog = g_gui ~= nil and g_gui.currentDialog or nil
	if currentDialog ~= nil and g_gui ~= nil and type(g_gui.closeDialog) == "function" then
		IAsafeCall("IAMapInitDialogGUI.closeCurrentDialog", g_gui.closeDialog, g_gui, currentDialog)
	end
	local mapInitDialog = IAMapInitDialogGUI.dialog
	if mapInitDialog ~= nil and mapInitDialog ~= currentDialog
		and g_gui ~= nil and type(g_gui.closeDialog) == "function" then
		IAsafeCall("IAMapInitDialogGUI.closeMapInitDialog", g_gui.closeDialog, g_gui, mapInitDialog)
	end
	IAMapInitDialogGUI.dialog = nil
end

--- Shared action used by the legacy maintenance tab and phone Settings.
function IAMapInitDialogGUI.performHideNearestGate()
	IAMapInitDialogGUI.closeForMaintenanceAction()
	local removed, name = false, nil
	if IANeighbours ~= nil and IANeighbours.hideNearestGateObject ~= nil then
		removed, name = IANeighbours:hideNearestGateObject()
	end
	local key = removed and "gui_mapinit_notify_hide_gate_ok" or "gui_mapinit_notify_hide_gate_none"
	local msg = (g_i18n and g_i18n.getText) and g_i18n:getText(key) or ""
	if msg == "" or msg == key then
		msg = removed and "Nearest gate removed: %s" or "No gate object found nearby."
	end
	if removed and string.find(msg, "%%s") ~= nil then
		local label = (name ~= nil and tostring(name) ~= "") and tostring(name) or "?"
		msg = string.format(msg, label)
	end
	IAMapInitDialogGUI.showMapInitOkNotification(msg)
end

function IAMapInitDialogGUI:onClickHideNearestGate()
	IAMapInitDialogGUI.performHideNearestGate()
end

--- Open the construction menu and pre-select the Fields of Stories category.
function IAMapInitDialogGUI:onClickOpenConstructionFoSMenu()
	-- Set a flag so ConstructionFoSGUI auto-selects our category on next rebuildData
	if ConstructionFoSGUI ~= nil then
		ConstructionFoSGUI._pendingAutoSelect = true
	end

	-- Close our dialog so the construction screen takes focus
	if IAMapInitDialogGUI.dialog ~= nil and g_gui ~= nil then
		g_gui:closeDialog(IAMapInitDialogGUI.dialog)
		IAMapInitDialogGUI.dialog = nil
	end

	-- Open the construction screen
	if g_gui ~= nil then
		g_gui:showGui("ConstructionScreen")
	end
end

--- Shared destructive cleanup action used by the legacy maintenance tab and phone Settings.
function IAMapInitDialogGUI.performRemoveMod()
	-- Close dialogs first (avoids UI accessing deleted objects)
	IAMapInitDialogGUI.closeForMaintenanceAction()
	if IANeighbours ~= nil and IANeighbours.requestRemoveMod ~= nil then
		IANeighbours:requestRemoveMod()
	end
	local msg = (g_i18n and g_i18n.getText) and g_i18n:getText("gui_mapinit_notify_remove_mod") or ""
	if msg == "" or msg == "gui_mapinit_notify_remove_mod" then
		msg = "Fields of Stories mod data was cleared. Save the game."
	end
	IAMapInitDialogGUI.showMapInitOkNotification(msg)
end

function IAMapInitDialogGUI:onClickRemoveMod()
	IAMapInitDialogGUI.performRemoveMod()
end

--- Reset selected character to default scenario definition (map homebase/workplace reapplied from map config).
function IAMapInitDialogGUI:onClickResetCharacter()
	local list = IANeighbours.getNeighboursInCharacterOrder()
	local idx = tonumber(self.selectedCharacterIndex) or 1
	local n = list[idx]
	if n == nil or n.id == nil then
		return
	end
	local nid = n.id
	local charName = iaSafeText(n.name)
	if charName == "-" then
		charName = tostring(nid)
	end
	local xmlHelper = IANeighbours and IANeighbours.xmlHelper
	if xmlHelper == nil or xmlHelper.reloadSingleCharacter == nil or IANeighbours.deleteNeighbour == nil then
		return
	end
	-- Preserve relationship progress across the reset: reloadSingleCharacter rebuilds the
	-- neighbour from the default scenario, which would otherwise drop level/score back to 1/0.
	local savedLevel = tonumber(n.relationshipLevel) or 1
	local savedScore = tonumber(n.relationshipScore) or 0
	IANeighbours:deleteNeighbour(n)
	local ok = false
	IAsafeCall("IAMapInitDialogGUI.reloadCharacter", function()
		ok = xmlHelper:reloadSingleCharacter(nid) == true
	end)
	if not ok and IANeighbours.debug then
		IAprintConsole("IAMapInitDialogGUI:onClickResetCharacter", "reload failed for neighbour id "..tostring(nid))
	end
	if ok then
		-- Restore relationship level/points onto the freshly reloaded neighbour.
		local reloaded = nil
		if IANeighbours ~= nil and IANeighbours.neighbours ~= nil then
			for _, nb in pairs(IANeighbours.neighbours) do
				if nb ~= nil and not nb.isDeleted and nb.id ~= nil and tonumber(tostring(nb.id)) == tonumber(tostring(nid)) then
					reloaded = nb
					break
				end
			end
		end
		if reloaded ~= nil then
			reloaded.relationshipLevel = savedLevel
			reloaded.relationshipScore = savedScore
		end
	end
	if self.dialog ~= nil and g_gui ~= nil and g_gui.closeDialog then
		g_gui:closeDialog(self.dialog)
	end
	if ok then
		local msgFmt = (g_i18n and g_i18n.getText) and g_i18n:getText("gui_mapinit_notify_reset_character") or nil
		if msgFmt == nil or msgFmt == "" or msgFmt == "gui_mapinit_notify_reset_character" then
			msgFmt = "Character %s was reset."
		end
		IAMapInitDialogGUI.showMapInitOkNotification(string.format(msgFmt, charName))
	end
end

--- Remove selected character from the mod (no scenario reload); outbound on next career save; closes dialog.
function IAMapInitDialogGUI:onClickDeleteCharacter()
	local list = IANeighbours.getNeighboursInCharacterOrder()
	local idx = tonumber(self.selectedCharacterIndex) or 1
	local n = list[idx]
	if n == nil or n.id == nil then
		return
	end
	if IANeighbours == nil or IANeighbours.deleteNeighbour == nil then
		return
	end
	local charName = iaSafeText(n.name)
	if charName == "-" then
		charName = tostring(n.id)
	end
	IANeighbours:deleteNeighbour(n)
	local msgFmt = (g_i18n and g_i18n.getText) and g_i18n:getText("gui_mapinit_notify_delete_character") or nil
	if msgFmt == nil or msgFmt == "" or msgFmt == "gui_mapinit_notify_delete_character" then
		msgFmt = "%s was removed from the mod."
	end
	if self.dialog ~= nil and g_gui ~= nil and g_gui.closeDialog then
		g_gui:closeDialog(self.dialog)
	end
	IAMapInitDialogGUI.showMapInitOkNotification(string.format(msgFmt, charName))
end

--- World position of the player (or of the vehicle the player is in) as x, z.
-- @return number x, number z
function IAMapInitDialogGUI:getPlayerPositionXZ()
	if g_localPlayer == nil then
		return 0, 0
	end
	local v = g_localPlayer.getCurrentVehicle and g_localPlayer:getCurrentVehicle()
	if v ~= nil and v.rootNode ~= nil and entityExists(v.rootNode) then
		local x, _, z = getWorldTranslation(v.rootNode)
		return x or 0, z or 0
	end
	local x, _, z = g_localPlayer:getPosition()
	return x or 0, z or 0
end

--- Assign the nearest character_homebase place (2D distance from player) to the selected neighbour.
--- Removes that place id from other neighbours first so it is exclusive. Persists via assignHomebasePlace / save helpers.
function IAMapInitDialogGUI:onClickAddNearestHomebase()
	local list = IANeighbours.getNeighboursInCharacterOrder()
	local idx = tonumber(self.selectedCharacterIndex) or 1
	local n = list[idx]
	if n == nil or n.id == nil or n.assignHomebasePlace == nil then
		return
	end
	local places = IANeighbours and IANeighbours.places
	if places == nil or #places == 0 then
		return
	end
	local px, pz = self:getPlayerPositionXZ()
	local best = nil
	local bestD2 = nil
	for _, place in ipairs(places) do
		if place and place.id ~= nil and place.x ~= nil and place.z ~= nil then
			local st = string.lower(tostring((place.getSemanticType ~= nil and place:getSemanticType()) or place.type or ""))
			if st == "character_homebase" then
				local dx = px - place.x
				local dz = pz - place.z
				local d2 = dx * dx + dz * dz
				if bestD2 == nil or d2 < bestD2 then
					bestD2 = d2
					best = place
				end
			end
		end
	end
	if best == nil then
		return
	end

	local removedOthers = false
	if IANeighbours.neighbours then
		for _, other in pairs(IANeighbours.neighbours) do
			if other and not other.isDeleted and other.id ~= nil and not IANeighbours.idsEqual(other.id, n.id) and other.assignedHomebasePlaceIds then
				local newIds = {}
				for _, pid in ipairs(other.assignedHomebasePlaceIds) do
					if IANeighbours.idsEqual(pid, best.id) then
						removedOthers = true
					else
						newIds[#newIds + 1] = pid
					end
				end
				other.assignedHomebasePlaceIds = newIds
			end
		end
	end

	local already = false
	if n.assignedHomebasePlaceIds then
		for _, pid in ipairs(n.assignedHomebasePlaceIds) do
			if IANeighbours.idsEqual(pid, best.id) then
				already = true
				break
			end
		end
	end

	if not already then
		n:assignHomebasePlace(best)
	elseif removedOthers then
		local xh = IANeighbours and IANeighbours.xmlHelper
		if xh ~= nil and xh.saveMapConfigToFile and g_currentMission and g_currentMission.missionInfo and g_currentMission.missionInfo.mapId then
			if IANeighbours.debug then
				IAprintDebug("IAMapInitDialogGUI:onClickAddNearestHomebase", "saveMapConfigToFile caller: IAMapInitDialogGUI.onClickAddNearestHomebase (persist after reassignment) mapId=" .. tostring(g_currentMission.missionInfo.mapId))
			end
			IAsafeCall("IAMapInitDialogGUI.saveMapConfig", function()
				xh:saveMapConfigToFile(g_currentMission.missionInfo.mapId)
			end)
		end
	end

	local charName = iaSafeText(n.name)
	if charName == "-" then
		charName = tostring(n.id)
	end
	local msgFmt = g_i18n and g_i18n.getText and g_i18n:getText("gui_mapinit_add_nearest_homebase_info") or nil
	if msgFmt == nil or msgFmt == "" then
		msgFmt = "Der nächste Ort wurde dem Charakter %s zugewiesen"
	end
	local msg = string.format(msgFmt, charName)
	if self.dialog ~= nil and g_gui ~= nil and g_gui.closeDialog then
		g_gui:closeDialog(self.dialog)
	end
	IAMapInitDialogGUI.showMapInitOkNotification(msg)
end

--- Remove homebase place assignments for selected character (does not delete places; just unassigns them).
function IAMapInitDialogGUI:onClickRemoveHomeplaces()
	local list = IANeighbours.getNeighboursInCharacterOrder()
	local idx = tonumber(self.selectedCharacterIndex) or 1
	local n = list[idx]
	if n == nil or n.id == nil then
		return
	end
	local charName = iaSafeText(n.name)
	if charName == "-" then
		charName = tostring(n.id)
	end

	-- Clear assignments (homebase + paired shed slots stored on assignedHomebasePlaceIds)
	n.assignedHomebasePlaceIds = {}

	-- Persist map config (so map-based assignment is cleared too); outbound on next career save
	local xmlHelper = IANeighbours and IANeighbours.xmlHelper
	if xmlHelper ~= nil and xmlHelper.saveMapConfigToFile ~= nil and g_currentMission ~= nil and g_currentMission.missionInfo ~= nil and g_currentMission.missionInfo.mapId ~= nil then
		if IANeighbours.debug then
			IAprintDebug("IAMapInitDialogGUI:onClickRemoveHomeplaces", "saveMapConfigToFile caller: IAMapInitDialogGUI.onClickRemoveHomeplaces mapId=" .. tostring(g_currentMission.missionInfo.mapId))
		end
		IAsafeCall("IAMapInitDialogGUI.saveMapConfig", function()
			xmlHelper:saveMapConfigToFile(g_currentMission.missionInfo.mapId)
		end)
	end

	local msgFmt = (g_i18n and g_i18n.getText) and g_i18n:getText("gui_mapinit_notify_remove_homeplaces") or nil
	if msgFmt == nil or msgFmt == "" or msgFmt == "gui_mapinit_notify_remove_homeplaces" then
		msgFmt = "Home places were removed for %s."
	end
	if self.dialog ~= nil and g_gui ~= nil and g_gui.closeDialog then
		g_gui:closeDialog(self.dialog)
	end
	IAMapInitDialogGUI.showMapInitOkNotification(string.format(msgFmt, charName))
end

function IAMapInitDialogGUI:onEscPressed()
	self:onClickCancel()
end
