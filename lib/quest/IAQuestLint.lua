--
-- FS25 - InteractiveNeighbours - Quest Authoring Lint
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 16.10.2026
-- @Version: 1.0.0.0
-- Static quality gate for the quest catalog. It loads every registered quest XML with the
-- production parser (IAXMLHelper.loadQuestsFromXML) and then checks authoring invariants that
-- the game never enforces at runtime: step-id references, position selectors, conversation file
-- references, de/en localization coverage and catalog registration.
--
-- Pure module: no IANeighbours instance required, safe for unit tests.

IAQuestLint = {}

IAQuestLint.ALLOWED_CHARACTER_IDS = {
	["1"] = true, ["2"] = true, ["10"] = true, ["11"] = true, ["13"] = true,
	["14"] = true, ["15"] = true, ["16"] = true, ["17"] = true, ["18"] = true,
	["19"] = true, ["20"] = true, ["21"] = true,
}

IAQuestLint.KNOWN_STEP_TYPES = {
	goto = true,
	spawn_vehicle = true,
	fieldwork = true,
	deliver_vehicle = true,
	park_vehicle = true,
	attach_vehicle = true,
	detach_vehicle = true,
	empty_vehicle = true,
	vehicles_near_place = true,
	spawn_placeable = true,
	meet_character = true,
	phone_call = true,
	spawn_item = true,
	pickup_item = true,
	deliver_item = true,
	spawn_attachment = true,
	park_attachment = true,
	spawn_effect = true,
	wait = true,
	dismantle_world_object = true,
	install_world_object = true,
	dirty_vehicle = true,
	wash_vehicle = true,
	refuel_vehicle = true,
	repair_vehicle = true,
	clear_snow = true,
	load_bulk = true,
	deliver_bulk = true,
	check = true,
	field_sample = true,
	field_survey = true,
	deliver_to_trash = true,
	-- R24: on-foot distance goal (Kyle's workout).
	run_distance = true,
}

IAQuestLint.KNOWN_CONDITION_TYPES = {
	season = true,
	time = true,
	fieldState = true,
	vehicleAttached = true,
	fieldworkReady = true,
	fieldworkComplete = true,
	questReachedStep = true,
	questStepComplete = true,
	questStepActive = true,
	relationship = true,
	weather = true,
	vehicleDirt = true,
	vehicleWear = true,
	vehicleFuel = true,
	snow = true,
	all = true,
	any = true,
	["not"] = true,
}

--- Place-type vocabulary of the shipped maps (the `placeTypeName` enumeration of quests.xsd).
--- A name outside this set can never resolve on a shipped map (the defect behind
--- marcus_return_machine's `fuel_station`), while a custom map config may legitimately add its
--- own types — so the lint reports it as a warning, not an error.
IAQuestLint.KNOWN_PLACE_TYPES = {
	character_homebase = true,
	character_job = true,
	church = true,
	dirt_road = true,
	gas_station = true,
	industry = true,
	mapnode = true,
	player_farm = true,
	private_relax_place = true,
	public_infrastructure = true,
	public_place = true,
	public_relax_place = true,
	roadside = true,
	roadside_trees = true,
	sell_point = true,
	shed = true,
	shop = true,
	workshop = true,
}

IAQuestLint.KNOWN_POSITION_SELECTORS = {
	placeType = true,
	field = true,
	fieldSurveyPoint = true,
	fieldSamplePoint = true,
	shopSpawn = true,
	relative = true,
	neighbourVehicle = true,
	workshopTrigger = true,
	workshopIcon = true,
	vehicleDealer = true,
	manureBuyingStation = true,
	characterFrontDoor = true,
	officialUnloading = true,
	siloSource = true,
	siloTarget = true,
	-- R24: forest selector (50 m cell with >= 30 trees) added by the forestry work.
	forest = true,
}

-- Step types whose semantic goal requires a resolvable <position>.
IAQuestLint.POSITION_REQUIRED_STEP_TYPES = {
	goto = true,
	fieldwork = true,
	field_sample = true,
	field_survey = true,
	deliver_vehicle = true,
	meet_character = true,
	vehicles_near_place = true,
	detach_vehicle = true,
	empty_vehicle = true,
	park_attachment = true,
	load_bulk = true,
	deliver_bulk = true,
}

local function _asArray(value)
	return IAHelper_toArray and IAHelper_toArray(value) or {}
end

local function _add(report, category, file, questId, message)
	table.insert(report, {
		category = category,
		file = file,
		questId = questId,
		message = message,
	})
end

--- Absolute path for a registered quest file (mod-relative unless already absolute).
--- @param string modDir
--- @param string relPath
function IAQuestLint.resolvePath(modDir, relPath)
	if relPath == nil then
		return nil
	end
	if string.sub(relPath, 1, 1) == "/" or string.match(relPath, "^%a:[/\\]") then
		return relPath
	end
	return (modDir or "") .. relPath
end

--- Registered quest definition files (same source of truth as IAQuestManager).
--- @return table
function IAQuestLint.getQuestDefinitionFiles()
	if IAXMLHelper ~= nil and IAXMLHelper.questDefinitionFiles ~= nil then
		return _asArray(IAXMLHelper.questDefinitionFiles)
	end
	return { "data/quests/character18_quests.xml" }
end

--- Localized child nodes present directly on the quest XML (independent of the active language,
--- so lint can require at least <de> and <en> without changing the game language).
--- @param xmlFile table XML handle
--- @param key string XML key path
--- @return table lang -> text
function IAQuestLint.readLocalizedText(xmlFile, key)
	local result = {}
	if xmlFile == nil or key == nil then
		return result
	end
	for _, lang in ipairs({ "en", "de", "fr", "it", "es", "pl", "cz", "ru", "pt", "tr", "hu", "nl", "ro", "da", "fi", "no", "sv", "jp", "kr", "cn" }) do
		local value = getXMLString(xmlFile, key .. "." .. lang, nil)
		if value ~= nil and value ~= "" then
			result[lang] = value
		end
	end
	return result
end

--- R26 / A2: the quest HUD bar is ONE line. `SideNotification:draw()` renders
--- `utf8ToUpper(title .. ": ")` + `utf8ToUpper(text)` and clips the pair at
--- `textMaxWidth = scalePixelToScreenWidth(330)` (progress-bar text size: 12 px). Uppercase
--- glyphs are ~15 % wider than the authored mixed-case text, so an authored line of
--- "Quest: " + name of ~39 characters already renders ~45 uppercase glyphs ≈ 330 px
--- (45 x ~7.3 px/char). 39 - 7 ("Quest: ") leaves this budget for the display name; one more
--- character is where the engine starts drawing "...".
--- Every `<name>` (quest and step, `<de>` and `<en>`) must stay at or below it - enforced by
--- lintRuleDisplayNameBudget() so a new step cannot reintroduce "Quest: …".
IAQuestLint.HUD_OBJECTIVE_MAX_NAME_LENGTH = 32
--- Rule ids (also the prefix of the lint message, so a log line names its rule).
IAQuestLint.RULE_STEP_NAME_TOO_LONG = "step_name_hud_overflow"
IAQuestLint.RULE_QUEST_NAME_TOO_LONG = "quest_name_hud_overflow"
--- The title the HUD bar puts in front of every objective (`ia_quest_title`, rendered as "QUEST: ").
IAQuestLint.HUD_OBJECTIVE_TITLE_PREFIX_LENGTH = 7

--- Character count of a display name (UTF-8 aware: a German umlaut is one character, not two bytes).
--- Falls back to byte length when the engine's utf8 helper is unavailable (pure-Lua lint runs).
-- @param string|nil text
-- @return number 0 for nil/empty text
function IAQuestLint.displayNameLength(text)
	if text == nil then
		return 0
	end
	local value = tostring(text)
	if value == "" then
		return 0
	end
	if type(utf8Strlen) == "function" then
		local ok, length = IAsafeCall("IAQuestLint.utf8Length", utf8Strlen, value)
		if ok and type(length) == "number" then
			return length
		end
	end
	return string.len(value)
end

local function getExitVehicleLabels(modDir)
	local cacheKey = tostring(modDir or "")
	IAQuestLint._exitVehicleLabels = IAQuestLint._exitVehicleLabels or {}
	local cached = IAQuestLint._exitVehicleLabels[cacheKey]
	if cached ~= nil then
		return cached
	end

	local labels = { de = "aussteigen", en = "exit" }
	for _, lang in ipairs({ "de", "en" }) do
		local path = IAQuestLint.resolvePath(modDir, "languages/l10n_" .. lang .. ".xml")
		if path ~= nil and fileExists ~= nil and fileExists(path)
			and loadXMLFile ~= nil and getXMLString ~= nil then
			local xmlFile = loadXMLFile("FosQuestLintExitLabel", path)
			if xmlFile ~= nil and xmlFile ~= 0 then
				local index = 0
				while true do
					local key = "l10n.texts.text(" .. tostring(index) .. ")"
					local name = getXMLString(xmlFile, key .. "#name", nil)
					if name == nil then
						break
					end
					if name == "ia_quest_exit_vehicle" then
						local text = getXMLString(xmlFile, key .. "#text", nil)
						if text ~= nil and text ~= "" then
							labels[lang] = tostring(text)
						end
						break
					end
					index = index + 1
				end
				delete(xmlFile)
			end
		end
	end
	IAQuestLint._exitVehicleLabels[cacheKey] = labels
	return labels
end

--- R26 / A2 lint rule: flag every `<de>`/`<en>` display name above the HUD budget. A supplied
--- runtime suffix is included so park objectives are checked as actually rendered.
-- @param table report output list (IAQuestLint._add compatible)
-- @param string relPath quest file (mod-relative)
-- @param string|nil questId
-- @param string ruleId IAQuestLint.RULE_STEP_NAME_TOO_LONG / RULE_QUEST_NAME_TOO_LONG
-- @param string severity "error" | "warning"
-- @param string label human readable target, e.g. "step 'farewell_mary'"
-- @param table|nil langs lang -> text (see readLocalizedText)
-- @param table|nil suffixes lang -> suffix appended by the runtime
function IAQuestLint.lintDisplayNameBudget(report, relPath, questId, ruleId, severity, label, langs, suffixes)
	if report == nil or langs == nil then
		return
	end
	for _, lang in ipairs({ "de", "en" }) do
		local text = langs[lang]
		local displayText = text
		if text ~= nil and suffixes ~= nil and suffixes[lang] ~= nil then
			displayText = tostring(text) .. tostring(suffixes[lang])
		end
		local length = IAQuestLint.displayNameLength(displayText)
		if length > IAQuestLint.HUD_OBJECTIVE_MAX_NAME_LENGTH then
			_add(report, severity, relPath, questId,
				("[" .. tostring(ruleId) .. "] " .. tostring(label) .. " " .. tostring(lang)
					.. (suffixes ~= nil and suffixes[lang] ~= nil and " effective name is " or " name is ")
					.. tostring(length) .. " characters, max " .. tostring(IAQuestLint.HUD_OBJECTIVE_MAX_NAME_LENGTH)
					.. " (the one-line quest HUD clips it): '" .. tostring(displayText) .. "'"))
		end
	end
end

--- File-based checks for one quest file that the parsed definition alone cannot cover.
--- @param string modDir
--- @param string relPath
--- @param table defs parsed quest definitions
--- @param table report output list
function IAQuestLint.lintFileRawText(modDir, relPath, defs, report)
	local path = IAQuestLint.resolvePath(modDir, relPath)
	if path == nil or fileExists == nil or not fileExists(path) then
		_add(report, "error", relPath, nil, "quest file not found: " .. tostring(path))
		return
	end
	local xmlFile = loadXMLFile("FosQuestLint", path)
	if xmlFile == nil or xmlFile == 0 then
		_add(report, "error", relPath, nil, "could not open quest XML")
		return
	end

	local parsedIds = {}
	local parsedDefinitions = {}
	for _, def in ipairs(defs) do
		if def ~= nil and def.id ~= nil then
			parsedIds[tostring(def.id)] = true
			parsedDefinitions[tostring(def.id)] = def
		end
	end
	local exitLabels = getExitVehicleLabels(modDir)
	local exitSuffixes = {
		de = " (" .. tostring(exitLabels.de) .. ")",
		en = " (" .. tostring(exitLabels.en) .. ")",
	}
	local function hasMisleadingPublicPlaceWording(localizedText)
		for _, text in pairs(localizedText or {}) do
			local normalized = string.lower(tostring(text))
			if string.find(normalized, "village square", 1, true) ~= nil
				or string.find(normalized, "town square", 1, true) ~= nil
				or string.find(normalized, "dorfplatz", 1, true) ~= nil then
				return true
			end
		end
		return false
	end

	local rootKey = "quests"
	local questIndex = 0
	while true do
		local questKey = rootKey .. ".quest(" .. questIndex .. ")"
		local questId = getXMLString(xmlFile, questKey .. "#id", nil)
		if questId == nil then
			break
		end
		if not parsedIds[tostring(questId)] then
			_add(report, "error", relPath, questId, "quest id present in XML but missing from parsed definitions (parser bug?)")
		end
		local parsedDefinition = parsedDefinitions[tostring(questId)]
		local parsedSteps = {}
		local hasBorrowProvision = false
		for _, parsedStep in ipairs(parsedDefinition ~= nil and parsedDefinition.steps or {}) do
			if parsedStep ~= nil and parsedStep.id ~= nil then
				parsedSteps[tostring(parsedStep.id)] = parsedStep
			end
			if IAQuestBorrowReturn ~= nil
				and type(IAQuestBorrowReturn.isBorrowProvisionStep) == "function"
				and IAQuestBorrowReturn.isBorrowProvisionStep(parsedStep) then
				hasBorrowProvision = true
			end
		end
		local misleadingPublicPlaceWording = false
		-- de/en coverage for quest-level text.
		local nameLangs = IAQuestLint.readLocalizedText(xmlFile, questKey .. ".name")
		local descLangs = IAQuestLint.readLocalizedText(xmlFile, questKey .. ".description")
		misleadingPublicPlaceWording = hasMisleadingPublicPlaceWording(nameLangs)
			or hasMisleadingPublicPlaceWording(descLangs)
		if nameLangs["de"] == nil then
			_add(report, "error", relPath, questId, "name has no <de> text")
		end
		if nameLangs["en"] == nil then
			_add(report, "error", relPath, questId, "name has no <en> text")
		end
		if descLangs["de"] == nil then
			_add(report, "error", relPath, questId, "description has no <de> text")
		end
		if descLangs["en"] == nil then
			_add(report, "error", relPath, questId, "description has no <en> text")
		end
		-- R26 / A2: quest display name must fit the one-line HUD budget. Warning, not error: the
		-- quest name is a title (notification headline, quest log), not the clipped objective text -
		-- only the step names below reach the "QUEST: <name>" line.
		IAQuestLint.lintDisplayNameBudget(report, relPath, questId, IAQuestLint.RULE_QUEST_NAME_TOO_LONG,
			"warning", "quest", nameLangs)

		-- Step-level de/en coverage.
		local stepIndex = 0
		while true do
			local stepKey = questKey .. ".steps.step(" .. stepIndex .. ")"
			local stepId = getXMLString(xmlFile, stepKey .. "#id", nil)
			local stepType = getXMLString(xmlFile, stepKey .. "#type", nil)
			if stepId == nil and stepType == nil then
				break
			end
			if stepType ~= "phone_call" and stepType ~= "background" then
				local stepNameLangs = IAQuestLint.readLocalizedText(xmlFile, stepKey .. ".name")
				misleadingPublicPlaceWording = misleadingPublicPlaceWording
					or hasMisleadingPublicPlaceWording(stepNameLangs)
				if stepNameLangs["de"] == nil then
					_add(report, "warning", relPath, questId, "step '" .. tostring(stepId) .. "' has no <de> name")
				end
				if stepNameLangs["en"] == nil then
					_add(report, "warning", relPath, questId, "step '" .. tostring(stepId) .. "' has no <en> name")
				end
				-- R26 / A2: a step name IS the HUD objective ("QUEST: <step name>"), so an overflow
				-- is an error for every step type that carries a mandatory name.
				local displaySuffixes = nil
				local exitLabelRequired = false
				local parsedStep = parsedSteps[tostring(stepId)]
				if stepType == "park_vehicle" and parsedStep ~= nil then
					exitLabelRequired = parsedStep.requirePlayerExit == true
						or parsedStep.leaveVehicleRequired == true
					if not exitLabelRequired and hasBorrowProvision
						and IAQuestBorrowReturn ~= nil
						and type(IAQuestBorrowReturn.isReturnStep) == "function" then
						exitLabelRequired = IAQuestBorrowReturn.isReturnStep(parsedStep)
					end
				end
				if exitLabelRequired then
					displaySuffixes = exitSuffixes
					for _, lang in ipairs({ "de", "en" }) do
						local text = stepNameLangs[lang]
						local exitLabel = exitLabels[lang]
						if text ~= nil and exitLabel ~= nil
							and string.find(string.lower(tostring(text)),
								string.lower(tostring(exitLabel)), 1, true) ~= nil then
							_add(report, "error", relPath, questId,
								"[step_exit_instruction_duplicated] step '" .. tostring(stepId) .. "' "
									.. tostring(lang) .. " name already includes the runtime exit label '"
									.. tostring(exitLabel) .. "'")
						end
					end
				end
				IAQuestLint.lintDisplayNameBudget(report, relPath, questId, IAQuestLint.RULE_STEP_NAME_TOO_LONG,
					"error", "step '" .. tostring(stepId) .. "'", stepNameLangs, displaySuffixes)
			else
				-- phone_call/background step names are optional (see the coverage rule above), but the
				-- HUD still renders them when such a step is current - so an overflow is still reported,
				-- only with the lower severity.
				IAQuestLint.lintDisplayNameBudget(report, relPath, questId, IAQuestLint.RULE_STEP_NAME_TOO_LONG,
					"warning", "step '" .. tostring(stepId) .. "' (" .. tostring(stepType) .. ")",
					IAQuestLint.readLocalizedText(xmlFile, stepKey .. ".name"))
			end
			-- Conversation references must resolve to files (only for steps that carry one).
			local convRef = getXMLString(xmlFile, stepKey .. ".conversation#ref", nil)
			if convRef == nil then
				convRef = getXMLString(xmlFile, stepKey .. ".conversation", nil)
			end
			if convRef ~= nil and convRef ~= "" then
				local convPath = IAQuestLint.resolvePath(modDir, convRef)
				if fileExists == nil or not fileExists(convPath) then
					_add(report, "warning", relPath, questId, "conversation file not found (voice/text authoring pending): " .. tostring(convRef))
				end
			end
			stepIndex = stepIndex + 1
		end
		if misleadingPublicPlaceWording then
			_add(report, "error", relPath, questId,
				"quest text calls a map-generic public place a village or town square; use a location-neutral term")
		end

		questIndex = questIndex + 1
	end

	delete(xmlFile)
end

--- Lint one parsed quest definition.
--- @param table def IAQuestDefinition
--- @param string relPath
--- @param table report output list
function IAQuestLint.lintDefinition(def, relPath, report)
	local questId = def ~= nil and def.id or nil
	if questId == nil or questId == "" then
		_add(report, "error", relPath, nil, "quest without id")
		return
	end
	if def.name == nil or def.name == "" then
		_add(report, "error", relPath, questId, "quest has no name")
	end
	if def.description == nil or def.description == "" then
		_add(report, "error", relPath, questId, "quest has no description")
	end
	if def.character == nil or def.character == "" then
		_add(report, "error", relPath, questId, "quest has no <character>")
	elseif not IAQuestLint.ALLOWED_CHARACTER_IDS[tostring(def.character)] then
		_add(report, "warning", relPath, questId, "character id " .. tostring(def.character) .. " is outside the default-scenario roster (1,2,10,11,13-21)")
	end
	local minLevel = tonumber(def.minRelationshipLevel) or 1
	if minLevel < 1 or minLevel > 3 then
		_add(report, "error", relPath, questId, "minRelationshipLevel must be 1-3 (got " .. tostring(minLevel) .. ")")
	end
	local cooldownMin = tonumber(def.repeatableCooldownMonthsMin)
	local cooldownMax = tonumber(def.repeatableCooldownMonthsMax)
	if (cooldownMin == nil) ~= (cooldownMax == nil) then
		_add(report, "error", relPath, questId,
			"repeatable cooldown month range requires both <repeatableCooldownMonthsMin> and <repeatableCooldownMonthsMax>")
	elseif cooldownMin ~= nil then
		if cooldownMin < 0 or cooldownMax < cooldownMin then
			_add(report, "error", relPath, questId,
				"repeatable cooldown month range must be non-negative with min <= max")
		end
		if (tonumber(def.repeatableCooldownMonths) or 0) > 0 then
			_add(report, "error", relPath, questId,
				"repeatable cooldown range cannot be combined with fixed <repeatableCooldownMonths>")
		end
	end
	if def.reward == nil or (def.reward.money == nil and def.reward.relationship == nil) then
		_add(report, "warning", relPath, questId, "quest has no reward (money or relationship)")
	end

	local steps = def.steps or {}
	if #steps == 0 then
		_add(report, "error", relPath, questId, "quest has no steps")
		return
	end

	-- Step id uniqueness + type whitelist + reference resolution.
	local stepIds = {}
	for _, step in ipairs(steps) do
		if step == nil then
			_add(report, "error", relPath, questId, "nil step entry")
		else
			if step.id == nil or step.id == "" then
				_add(report, "error", relPath, questId, "step without id")
			elseif stepIds[tostring(step.id)] then
				_add(report, "error", relPath, questId, "duplicate step id '" .. tostring(step.id) .. "'")
			else
				stepIds[tostring(step.id)] = true
			end
			if step.type == nil or not IAQuestLint.KNOWN_STEP_TYPES[tostring(step.type)] then
				_add(report, "error", relPath, questId, "unknown step type '" .. tostring(step.type) .. "' on step '" .. tostring(step.id) .. "'")
			end
		end
	end

	-- Place-type vocabulary (IAQuestLint.KNOWN_PLACE_TYPES): a name outside it can never resolve on
	-- a shipped map — that is how `marcus_return_machine` was soft-locked on `fuel_station`.
	local function checkPlaceTypeName(target, label)
		if target == nil or tostring(target.selector) ~= "placeType" or target.placeType == nil then
			return
		end
		local names = {}
		if type(target.placeType) == "table" then
			for _, name in pairs(target.placeType) do
				table.insert(names, name)
			end
		else
			table.insert(names, target.placeType)
		end
		for _, name in ipairs(names) do
			local key = string.lower(tostring(name))
			if key ~= "" and not IAQuestLint.KNOWN_PLACE_TYPES[key] then
				_add(report, "warning", relPath, questId,
					label .. " uses unknown placeType '" .. tostring(name)
						.. "' (known place types: data/quests/quests.xsd, placeTypeName)")
			end
		end
	end
	for _, step in ipairs(steps) do
		if step ~= nil then
			checkPlaceTypeName(step.position, "step '" .. tostring(step.id) .. "'")
			checkPlaceTypeName(step.deliveryPoint, "step '" .. tostring(step.id) .. "' deliveryPoint")
		end
	end

	local function checkStepRef(ref, label)
		if ref == nil then
			return
		end
		if not stepIds[tostring(ref)] then
			_add(report, "error", relPath, questId, label .. " references unknown step '" .. tostring(ref) .. "'")
		end
	end

	for _, step in ipairs(steps) do
		if step ~= nil then
			checkStepRef(step.startAfter, "startAfter")
			checkStepRef(step.itemStepRef, "itemStepRef")
			checkStepRef(step.vehicleRef, "vehicleRef")
			if step.position ~= nil then
				checkStepRef(step.position.stepRef, "position stepRef")
				checkStepRef(step.position.relativeTo, "position relativeTo")
				if step.position.selector ~= nil and not IAQuestLint.KNOWN_POSITION_SELECTORS[tostring(step.position.selector)] then
					_add(report, "error", relPath, questId, "step '" .. tostring(step.id) .. "' uses unknown position selector '" .. tostring(step.position.selector) .. "'")
				end
			end
			if IAQuestLint.POSITION_REQUIRED_STEP_TYPES[tostring(step.type)]
				and (step.position == nil or step.position.selector == nil) then
				_add(report, "error", relPath, questId, "step '" .. tostring(step.id) .. "' (" .. tostring(step.type) .. ") requires a <position>")
			end
			if IAQuestFieldSurvey ~= nil and IAQuestFieldSurvey.isSampleStep(step) then
				local config = IAQuestFieldSurvey.getStepConfig(step)
				if config == nil or config.growthState == nil or config.growthState == "" then
					_add(report, "error", relPath, questId,
						"field_sample step '" .. tostring(step.id) .. "' requires fieldSamplePlan growthState")
				end
				if config ~= nil and ((config.fieldCount ~= nil and tonumber(config.fieldCount) < 1)
					or (config.pointsPerField ~= nil and tonumber(config.pointsPerField) < 1)) then
					_add(report, "error", relPath, questId,
						"fieldSamplePlan counts must be positive on step '" .. tostring(step.id) .. "'")
				end
				if step.position == nil
					or (step.position.selector ~= "fieldSamplePoint" and step.position.selector ~= "fieldSurveyPoint")
					or tostring(step.position.stepRef) ~= tostring(step.id) then
					_add(report, "error", relPath, questId,
						"field_sample step '" .. tostring(step.id) .. "' position must reference its fieldSamplePoint")
				end
			end
			if step.type == "attach_vehicle" and (step.fillFraction ~= nil or step.fillLevel ~= nil)
				and (step.fillType == nil or step.fillType == "") then
				_add(report, "error", relPath, questId, "step '" .. tostring(step.id) .. "' initializes a vehicle fill level without a <fillType>")
			elseif step.type == "empty_vehicle" then
				if step.fillType == nil or step.fillType == "" then
					_add(report, "error", relPath, questId, "step '" .. tostring(step.id) .. "' (empty_vehicle) requires a <fillType>")
				end
				if (step.character == nil or step.character == "")
					and (step.vehicleType == nil or step.vehicleType == "")
					and (step.attachmentCategory == nil or step.attachmentCategory == "") then
					_add(report, "error", relPath, questId, "step '" .. tostring(step.id) .. "' (empty_vehicle) requires a vehicle selector")
				end
			end
			if step.type == "meet_character" and step.meetMode ~= nil
				and step.meetMode ~= "spawn_at_place" and step.meetMode ~= "npc_current" then
				_add(report, "error", relPath, questId, "step '" .. tostring(step.id) .. "' has unknown meetMode '" .. tostring(step.meetMode) .. "'")
			end
			if step.type == "dismantle_world_object" or step.type == "install_world_object" then
				if (step.worldObjectRef == nil or step.worldObjectRef == "")
					and (step.worldObjectName == nil or step.worldObjectName == "")
					and (step.worldObjectExactName == nil or step.worldObjectExactName == "") then
					_add(report, "error", relPath, questId, "step '" .. tostring(step.id) .. "' (" .. tostring(step.type) .. ") has no world object selector")
				end
			end
			if step.conditions ~= nil then
				for _, cond in ipairs(_asArray(step.conditions)) do
					if cond ~= nil then
						if cond.type == nil or not IAQuestLint.KNOWN_CONDITION_TYPES[tostring(cond.type)] then
							_add(report, "error", relPath, questId, "step '" .. tostring(step.id) .. "' uses unknown condition type '" .. tostring(cond.type) .. "'")
						end
						checkStepRef(cond.stepRef, "condition stepRef")
					end
				end
			end
		end
	end

	-- Quest-level condition type whitelist + references.
	for _, cond in ipairs(_asArray(def.conditions)) do
		if cond ~= nil then
			if cond.type == nil or not IAQuestLint.KNOWN_CONDITION_TYPES[tostring(cond.type)] then
				_add(report, "error", relPath, questId, "unknown quest condition type '" .. tostring(cond.type) .. "'")
			end
			checkStepRef(cond.stepRef, "quest condition stepRef")
		end
	end

	-- Content quality gates that caught real bugs during playtesting.
	local hasSpawnOrAttach = false
	local hasVehiclesNear = false
	for _, step in ipairs(steps) do
		if step ~= nil then
			if step.type == "spawn_vehicle" or step.type == "attach_vehicle" then
				hasSpawnOrAttach = true
			end
			if step.type == "vehicles_near_place" then
				hasVehiclesNear = true
			end
			-- A character-borrow spawn must scope to a concrete character, otherwise provisioning
			-- can fall back to the first matching fleet unit on the whole map (wrong owner).
			if step.type == "spawn_vehicle" and step.vehicleSource == "character" then
				local scoped = (step.character ~= nil and step.character ~= "")
					or (step.position ~= nil and (step.position.character ~= nil and step.position.character ~= ""))
				if not scoped then
					_add(report, "error", relPath, questId, "spawn_vehicle step '" .. tostring(step.id) .. "' with vehicleSource=character has no <character> scope")
				end
			end
		end
	end
	if hasVehiclesNear and not hasSpawnOrAttach then
		_add(report, "error", relPath, questId, "vehicles_near_place requires an explicit spawn_vehicle/attach_vehicle pickup step so the player knows which vehicle to take")
	end

	-- Acceptance + completion conversations must exist as smalltalk-style folders (the phone offer
	-- and completion call load them directly). Embedded <offer>/<completion> blocks are only a
	-- fallback, so the folders are the authoritative source.
	if def.character ~= nil and def.id ~= nil and IANeighbours ~= nil and IANeighbours.dir ~= nil then
		local base = IANeighbours.dir .. "conversations/" .. tostring(def.character) .. "/quest/" .. tostring(def.id)
		if fileExists ~= nil then
			if not fileExists(base .. "/offer/conversation.xml") then
				_add(report, "error", relPath, questId, "missing offer conversation folder: conversations/" .. tostring(def.character) .. "/quest/" .. tostring(def.id) .. "/offer/conversation.xml")
			end
			-- R23 M6: a quest with <skipCompletionCall>true ends with its own in-person
			-- conversation and therefore has no completion-call folder requirement.
			if def.skipCompletionCall ~= true
				and not fileExists(base .. "/complete/conversation.xml") then
				_add(report, "error", relPath, questId, "missing completion conversation folder: conversations/" .. tostring(def.character) .. "/quest/" .. tostring(def.id) .. "/complete/conversation.xml")
			end
		end
	end
end

--- Lint the full catalog (every file in IAXMLHelper.questDefinitionFiles).
--- @param string|nil modDir mod root (defaults to IANeighbours.dir)
--- @return table report { filesChecked, questsChecked, errors, warnings, entries }
function IAQuestLint.lintAll(modDir)
	local baseDir = modDir
	if baseDir == nil and IANeighbours ~= nil then
		baseDir = IANeighbours.dir
	end
	if baseDir == nil then
		baseDir = ""
	end

	local report = {
		filesChecked = 0,
		questsChecked = 0,
		errors = 0,
		warnings = 0,
		entries = {},
	}

	local files = IAQuestLint.getQuestDefinitionFiles()
	for _, relPath in ipairs(files) do
		local path = IAQuestLint.resolvePath(baseDir, relPath)
		if path == nil then
			_add(report.entries, "error", relPath, nil, "invalid quest file path")
			report.errors = report.errors + 1
		else
			report.filesChecked = report.filesChecked + 1
			local defs = {}
			if IAXMLHelper ~= nil and IAXMLHelper.loadQuestsFromXML ~= nil then
				local ok, loaded = IAsafeCall("IAQuestLint.loadQuestsFromXML",
					IAXMLHelper.loadQuestsFromXML, path)
				if ok and type(loaded) == "table" then
					defs = loaded
				else
					_add(report.entries, "error", relPath, nil, "parser failed: " .. tostring(loaded))
				end
			end
			if #defs == 0 then
				_add(report.entries, "error", relPath, nil, "no quests parsed")
			end
			for _, def in ipairs(defs) do
				report.questsChecked = report.questsChecked + 1
				IAQuestLint.lintDefinition(def, relPath, report.entries)
			end
			-- Raw-text checks (de/en coverage, conversation files) need the open XML handle.
			if fileExists ~= nil and fileExists(path) then
				local okText = IAsafeCall("IAQuestLint.lintFileRawText",
					IAQuestLint.lintFileRawText, baseDir, relPath, defs, report.entries)
				if not okText then
					_add(report.entries, "error", relPath, nil, "raw-text lint failed")
				end
			end
		end
	end

	for _, entry in ipairs(report.entries) do
		if entry.category == "error" then
			report.errors = report.errors + 1
		elseif entry.category == "warning" then
			report.warnings = report.warnings + 1
		end
	end

	return report
end

-- ============================================================================
-- R13 — Production-readiness audit
-- ============================================================================
-- Everything below is data-driven: asset categories, bulk fill types, blocked categories/assets,
-- conversation limits and the step-type buckets can be extended without touching the check logic.
-- The audit is deliberately separate from lintAll(): the authoring lint stays the "must be zero"
-- gate, while the production audit classifies the catalog into ok / fix / disable.
--
-- IAQuestLint.runProductionAudit(definitions, options) -> {
--   errors, warnings, questsChecked,
--   perQuest = { [questId] = { id, character, status, disabled, disabledReason, errors, warnings, flags } },
--   disabled = { { id, character, reason }, ... },
-- }

--- spawn_item itemType values the provisioning layer can actually spawn.
IAQuestLint.ITEM_TYPES = {
	pallet = true,
	bigBag = true,
	bale = true,
	physicsObject = true,
	prop = true,
	visual = true,
	log = true,
}

--- The generic bulk pallet is only allowed for actual bulk goods (grain etc.). It must never be
--- used to stand in for groceries, parcels, documents, tools, furniture, benches or devices.
IAQuestLint.GENERIC_BULK_PALLET_FILENAME = "$data/objects/pallets/fillablePallet/fillablePallet.xml"

--- Fill types that are genuinely bulk goods and may legitimately use the generic bulk pallet.
IAQuestLint.BULK_FILL_TYPES = {
	wheat = true,
	barley = true,
	oat = true,
	canola = true,
	maize = true,
	sunflower = true,
	soybean = true,
	potato = true,
	sugarBeet = true,
	rice = true,
	rye = true,
	triticale = true,
	spelt = true,
	grass = true,
	dryGrass = true,
	straw = true,
	silage = true,
	chaff = true,
}

--- Non-bulk semantic categories. Order matters: the first matching category wins.
IAQuestLint.NON_BULK_CATEGORIES = {
	{ id = "documents", keywords = {
		"document", "documents", "paperwork", "paper", "papers", "form", "forms", "file", "files",
		"office", "akten", "unterlagen", "dokument", "papier", "formular", "brief", "letter",
		"application", "certificate", "examination papers", "exam papers",
	} },
	{ id = "parcel", keywords = {
		"parcel", "package", "paket", "mail", "post", "gift", "geschenk", "surprise for",
	} },
	{ id = "groceries", keywords = {
		"grocery", "groceries", "shopping", "einkauf", "einkäufe", "lebensmittel",
		"vegetable", "vegetables", "gemüse", "market stall", "market crates",
	} },
	{ id = "dataDevice", keywords = {
		"data stick", "datastick", "usb", "data lab", "sensor", "device", "gerät",
	} },
	{ id = "toolsParts", keywords = {
		"tool", "tools", "werkzeug", "spare part", "spare parts", "ersatzteil", "spare",
		"cart wheel", "wheel", "machine part", "repair kit", "part delivery", "parts",
	} },
	{ id = "furniture", keywords = {
		"bench", "bank", "furniture", "möbel", "crate", "crates", "kiste", "kisten",
	} },
	{ id = "sports", keywords = {
		"football", "basketball", "sport", "sports", "training", "workout", "ball",
		"training equipment",
	} },
	{ id = "waterCanister", keywords = {
		"water", "wasser", "canister", "kanister", "fuel can", "diesel can",
	} },
	{ id = "construction", keywords = {
		"construction", "baustoff", "material", "materials", "cement", "zement",
		"brick", "bricks", "planks", "prefab wall", "wood beam",
	} },
}

--- Categories for which the asset catalogue has no verified asset. Quests that depend on them
--- are classified "disable" (see docs/quest_asset_catalogue.md). Currently empty: documents,
--- parcel and waterCanister are covered by `data/documents_pickup.i3d`,
--- `data/parcel_pickup.i3d` and `data/waterCanister_pickup.i3d` (itemType=physicsObject).
IAQuestLint.BLOCKED_CATEGORIES = {}

--- Asset paths explicitly marked BLOCKED in docs/quest_asset_catalogue.md (normalised lowercase).
IAQuestLint.BLOCKED_ASSETS = {
	["$data/objects/basketball/basketball.i3d"] =
		"basketball.i3d is referenced by Basketball.lua but is not present in the game data; use $data/maps/mapEU/textures/props/gameplay/football.i3d",
}

--- Propellant (motor fuel) fill type names the refuel audit can compare, normalised the same way
--- as the vehicle/station XML values (lowercase, punctuation stripped).
IAQuestLint.PROPELLANT_FILL_TYPES = {
	diesel = true,
	electriccharge = true,
	methane = true,
}

--- Steps that count as a real "next action" after a wait step (a phone call alone does not).
IAQuestLint.WAIT_FOLLOWUP_STEP_TYPES = {
	goto = true,
	meet_character = true,
	fieldwork = true,
	deliver_vehicle = true,
	park_vehicle = true,
	attach_vehicle = true,
	detach_vehicle = true,
	vehicles_near_place = true,
	spawn_item = true,
	pickup_item = true,
	deliver_item = true,
	dismantle_world_object = true,
	install_world_object = true,
	spawn_placeable = true,
	refuel_vehicle = true,
	repair_vehicle = true,
	wash_vehicle = true,
	dirty_vehicle = true,
	clear_snow = true,
	load_bulk = true,
	deliver_bulk = true,
	-- R16: a check step is a real player action (hold at the target), not an information hand-over.
	check = true,
}

--- Steps that prove a spawned/borrowed vehicle is returned.
IAQuestLint.VEHICLE_RETURN_STEP_TYPES = {
	park_vehicle = true,
	deliver_vehicle = true,
	vehicles_near_place = true,
	detach_vehicle = true,
}

--- Canonical conversation folder kinds, used only as a fallback when directory enumeration is
--- unavailable (pure-Lua unit tests without the game Files API). In-game the counter enumerates
--- every folder under conversations/<char>/quest/<id>/ so a rename can never change the count.
--- R17 writes per-character folders (`call_emma`, `meet_jacob`, `verdict_brian`, …); those are
--- covered by the enumeration and, in the fallback, by their per-step `<conversation ref>`.
IAQuestLint.CONVERSATION_FOLDER_KINDS = { "offer", "complete", "call", "meet", "dinner", "visit" }
--- 4 or more distinct conversation sources = error. The normal R13.D budget is 3:
--- the offer conversation + one in-person or phone conversation + the completion conversation.
IAQuestLint.CONVERSATION_ERROR_THRESHOLD = 4
--- R16/R17: a quest that talks to SEVERAL characters (survey: call Emma + meet Emma + call Jacob +
--- meet Jacob; demo tour: hand-over + verdict at two farms) legitimately needs one source per
--- character interaction. R17 authors those per character (`call_emma`, `meet_jacob`,
--- `verdict_brian`, `verdict_paul`, …) instead of one shared script, so the bounded budget is:
--- offer + complete + one call + one meet for the giver's own interaction + up to a call/meet (or
--- hand-over/verdict) pair per additional character. The documented multi-character budget is 8
--- sources (`martin_survey` = offer + complete + call_emma + call_jacob + meet_emma + meet_jacob;
--- `andy_demo_tour` = offer + complete + meet + verdict_brian + verdict_paul); the tight 4+
--- single-character error above is unchanged. `_isMultiCharacterQuest` only grants this budget to
--- quests whose meet_character / phone_call steps really name more than one character.
--- R18: martin_survey gains a seventh authoring source (`debrief`, the final in-person report at
--- Martin's home) and the repo still carries two legacy folders (`call`, `meet`), so its folder
--- count is 9 (offer, complete, debrief, call, meet, call_emma, call_jacob, meet_emma, meet_jacob).
--- The bounded multi-character budget is therefore 10 distinct sources (9 allowed).
IAQuestLint.CONVERSATION_MULTI_CHARACTER_ERROR_THRESHOLD = 10
--- R23 M6: multi-stop friendship-time quests (social quests with more than one meet_character
--- step, e.g. john_day_trip = offer + 5 stops) legitimately need one conversation per stop. They
--- get the same bounded budget as multi-character quests; the per-stop folders are the point of
--- the quest, not redundancy.
IAQuestLint.CONVERSATION_MULTI_MEET_ERROR_THRESHOLD = 10

local function _lower(value)
	if value == nil then
		return ""
	end
	return string.lower(tostring(value))
end

local function _normalizeAssetKey(path)
	if path == nil then
		return ""
	end
	return string.lower((tostring(path):gsub("\\", "/")))
end

--- Normalised fill-type name: lowercase, every non alphanumeric character stripped, so
--- "DIESEL", "diesel", "ELECTRICCHARGE" and "electricCharge" all compare equal.
local function _normalizeFillTypeName(name)
	if name == nil then
		return nil
	end
	local normalized = string.lower(tostring(name)):gsub("[^a-z0-9]", "")
	if normalized == "" then
		return nil
	end
	return normalized
end

--- Mirrored disk path of a vehicle xmlFilename (data/vehicles/… or $data/vehicles/…), resolved
--- read-only against external_docs/farming_simulator_data. Nil when not available.
local function _mirroredVehicleDataPath(modDir, xmlFilename)
	if xmlFilename == nil or fileExists == nil then
		return nil
	end
	local rel = tostring(xmlFilename):gsub("\\", "/")
	rel = rel:gsub("^%$data/", "")
	rel = rel:gsub("^data/", "")
	local candidates = {
		(modDir or "") .. "external_docs/farming_simulator_data/" .. rel,
		(modDir or "") .. rel,
	}
	for _, path in ipairs(candidates) do
		if path ~= nil and path ~= "" and fileExists(path) then
			return path
		end
	end
	return nil
end

--- True when a vehicle xmlFilename exists in the mirrored data. Fails soft (false) when the
--- mirrored data is unavailable so the check never blocks a pure-Lua run.
local function _mirroredVehiclePathExists(xmlFilename, modDir)
	if xmlFilename == nil or xmlFilename == "" then
		return false
	end
	if fileExists == nil then
		return true -- cannot verify; do not block
	end
	return _mirroredVehicleDataPath(modDir, xmlFilename) ~= nil
end

--- Propellant fill type names of a vehicle config XML, read from the motorized consumer entries
--- (the authoritative "what the motor burns") with the fill-unit allow list as fallback. Nil when
--- the XML cannot be read (non-game environment / missing mirrored data).
local function _readVehicleFuelFillTypeNames(modDir, xmlFilename)
	if fileExists == nil or loadXMLFile == nil or getXMLString == nil then
		return nil
	end
	local path = _mirroredVehicleDataPath(modDir, xmlFilename)
	if path == nil then
		return nil
	end
	local xml = loadXMLFile("FosQuestAuditVehicleFuel", path)
	if xml == nil or xml == 0 then
		return nil
	end
	local names = {}
	local function add(value)
		local normalized = _normalizeFillTypeName(value)
		if normalized ~= nil and IAQuestLint.PROPELLANT_FILL_TYPES[normalized] then
			names[normalized] = true
		end
	end
	local configIndex = 0
	while true do
		local configKey = string.format("vehicle.motorized.consumerConfigurations.consumerConfiguration(%d)", configIndex)
		local consumerIndex = 0
		local sawConsumer = false
		while true do
			local consumerKey = string.format("%s.consumer(%d)", configKey, consumerIndex)
			local fillType = getXMLString(xml, consumerKey .. "#fillType", nil)
			if fillType == nil then
				break
			end
			sawConsumer = true
			add(fillType)
			consumerIndex = consumerIndex + 1
		end
		if not sawConsumer then
			break
		end
		configIndex = configIndex + 1
	end
	if next(names) == nil then
		-- Electric / methane variants still carry a fuel fill unit even when the consumer is not
		-- under motorized.consumerConfigurations; scan the fill-unit allow lists as a fallback.
		local configIndex2 = 0
		while true do
			local configKey = string.format("vehicle.fillUnit.fillUnitConfigurations.fillUnitConfiguration(%d)", configIndex2)
			local unitIndex = 0
			local sawUnit = false
			while true do
				local unitKey = string.format("%s.fillUnits.fillUnit(%d)", configKey, unitIndex)
				local fillTypes = getXMLString(xml, unitKey .. "#fillTypes", nil)
				if fillTypes == nil then
					break
				end
				sawUnit = true
				for token in string.gmatch(fillTypes, "%S+") do
					add(token)
				end
				unitIndex = unitIndex + 1
			end
			if not sawUnit then
				break
			end
			configIndex2 = configIndex2 + 1
		end
	end
	delete(xml)
	if next(names) == nil then
		return nil
	end
	return names
end

--- Concatenated semantic text for a spawn_item step (quest + step + item name).
local function _itemSemanticText(def, step)
	return table.concat({
		_lower(def ~= nil and def.id),
		_lower(def ~= nil and def.name),
		_lower(def ~= nil and def.description),
		_lower(step ~= nil and step.id),
		_lower(step ~= nil and step.name),
		_lower(step ~= nil and step.itemName),
	}, " ")
end

--- First non-bulk semantic category matching the quest/step text (nil when none matches).
function IAQuestLint.classifyItemSemantic(text)
	local haystack = _lower(text)
	for _, category in ipairs(IAQuestLint.NON_BULK_CATEGORIES) do
		for _, keyword in ipairs(category.keywords) do
			if string.find(haystack, keyword, 1, true) ~= nil then
				return category.id
			end
		end
	end
	return nil
end

--- Register one audit finding. `flag` is the machine-readable code, `message` the reason.
local function _flag(perQuest, category, flag, message)
	table.insert(perQuest.flags, flag)
	if category == "error" then
		perQuest.errors = perQuest.errors + 1
	else
		perQuest.warnings = perQuest.warnings + 1
	end
end

--- Normalized mod-relative conversation directory key, e.g.
--- "conversations/1/quest/mary_dinner_together/dinner". Used to dedupe step refs against the
--- folders actually present under the quest directory.
local function _conversationDirectoryKey(path)
	if path == nil then
		return nil
	end
	local key = tostring(path):gsub("\\", "/")
	key = key:gsub("/conversation%.xml$", "")
	local startIndex = key:find("conversations/", 1, true)
	if startIndex ~= nil then
		key = key:sub(startIndex)
	end
	if key == "" then
		return nil
	end
	return string.lower(key)
end

--- Number of keys in a map table.
local function _countMapKeys(map)
	local count = 0
	for _ in pairs(map or {}) do
		count = count + 1
	end
	return count
end

--- Collect every conversations/<char>/quest/<id>/*/conversation.xml folder, regardless of the
--- folder name. Primary source is the game directory walk; the canonical-kind probe is only a
--- fallback for environments without the Files API.
local function _collectConversationFolderKeys(baseDir, character, questId)
	local folders = {}
	local hasFileExists = fileExists ~= nil
	local questDir = (baseDir or "") .. "conversations/" .. tostring(character) .. "/quest/" .. tostring(questId)
	local enumerated = false

	if Files ~= nil and type(Files.getFilesRecursive) == "function" then
		local ok, entries = IAsafeCall("IAQuestLint.getFilesRecursive",
			Files.getFilesRecursive, questDir)
		if ok and type(entries) == "table" then
			for _, entry in ipairs(entries) do
				if entry ~= nil and entry.isDirectory ~= true and type(entry.filename) == "string"
					and string.lower(entry.filename) == "conversation.xml" and entry.path ~= nil then
					local rawPath = tostring(entry.path)
					if rawPath:find("conversations/", 1, true) == nil then
						rawPath = questDir .. "/" .. rawPath
					end
					local key = _conversationDirectoryKey(rawPath)
					if key ~= nil then
						folders[key] = true
						enumerated = true
					end
				end
			end
		end
	end

	if not enumerated then
		for _, kind in ipairs(IAQuestLint.CONVERSATION_FOLDER_KINDS) do
			local rel = string.format("conversations/%s/quest/%s/%s/conversation.xml", tostring(character),
				tostring(questId), kind)
			local path = IAQuestLint.resolvePath(baseDir, rel)
			if hasFileExists and path ~= nil and fileExists(path) then
				folders[_conversationDirectoryKey(rel)] = true
			end
		end
	end

	return folders
end

--- Count distinct conversation sources: every conversations/<char>/quest/<id>/*/conversation.xml
--- folder (any folder name) + embedded <offer>/<completion>/<conversationEntries> blocks + per-step
--- <conversation ref> targets that are not already counted through a folder. A step ref pointing at
--- an already-counted folder never counts twice, so renaming a folder never changes the total.
local function _countConversations(def, stepList, baseDir)
	local count = 0
	local character = def ~= nil and def.character or nil
	local questId = def ~= nil and def.id or nil
	local folderKeys = {}
	if character ~= nil and questId ~= nil then
		folderKeys = _collectConversationFolderKeys(baseDir, character, questId)
		-- R23 M6: a quest with <skipCompletionCall>true has no completion call and therefore
		-- the legacy complete/ folder (when still present) is not part of its conversation budget.
		if def ~= nil and def.skipCompletionCall == true then
			local completeKey = _conversationDirectoryKey(string.format(
				"conversations/%s/quest/%s/complete/conversation.xml", tostring(character), tostring(questId)))
			if completeKey ~= nil and folderKeys[completeKey] then
				folderKeys[completeKey] = nil
			end
		end
	end
	count = count + _countMapKeys(folderKeys)

	if def ~= nil and def.offerEntries ~= nil and #def.offerEntries > 0 then
		count = count + 1
	end
	if def ~= nil and def.completionEntries ~= nil and #def.completionEntries > 0 then
		count = count + 1
	end
	if def ~= nil and def.completionConversationRef ~= nil and def.completionConversationRef ~= "" then
		local key = _conversationDirectoryKey(def.completionConversationRef)
		if key ~= nil and not folderKeys[key] then
			folderKeys[key] = true
			count = count + 1
		end
	end

	for _, step in ipairs(stepList or {}) do
		if step ~= nil and step.conversationEntries ~= nil and #step.conversationEntries > 0 then
			count = count + 1
		elseif step ~= nil and step.conversation ~= nil and step.conversation ~= "" then
			local key = _conversationDirectoryKey(step.conversation)
			if key ~= nil and not folderKeys[key] then
				folderKeys[key] = true
				count = count + 1
			end
		end
	end
	return count
end

--- True when the quest talks to more than one character: its giver plus at least one different
--- <character> on a meet_character / phone_call step. Such quests get the larger (still bounded)
--- conversation budget because the shared meet/call folders are counted once each.
local function _isMultiCharacterQuest(def, stepList)
	if def == nil or stepList == nil then
		return false
	end
	local characters = {}
	if def.character ~= nil and tostring(def.character) ~= "" then
		characters[tostring(def.character)] = true
	end
	for _, step in ipairs(stepList) do
		if step ~= nil and (step.type == "meet_character" or step.type == "phone_call")
			and step.character ~= nil and tostring(step.character) ~= "" then
			characters[tostring(step.character)] = true
		end
	end
	return _countMapKeys(characters) >= 2
end

--- True for multi-stop friendship-time quests: social quests with more than one meet_character
--- step. Each stop is a deliberate, separately-authored conversation (R23 M6), so the normal
--- single-conversation budget and the "goto+meet only transfers information" warning do not apply.
local function _isMultiMeetSocialQuest(def, stepList)
	if def == nil or stepList == nil then
		return false
	end
	if def.type == nil or string.lower(tostring(def.type)) ~= "social" then
		return false
	end
	local meetCount = 0
	for _, step in ipairs(stepList) do
		if step ~= nil and step.type == "meet_character" and step.background ~= true then
			meetCount = meetCount + 1
		end
	end
	return meetCount >= 2
end

--- True when the quest has a goto immediately followed by a conversation meet with no real work
--- between them (the pair only hands over information). R18: a meet that is the quest's LAST step is
--- the closing in-person report (martin_survey's debrief at Martin's home) — that pair is the point
--- of the quest, not a redundant waypoint, so it is not flagged.
local function _hasInformationOnlyMeetChain(def, stepList)
	if _isMultiMeetSocialQuest(def, stepList) then
		return false
	end
	local lastIndex = 0
	for index = 1, #stepList do
		local candidate = stepList[index]
		if candidate ~= nil and candidate.background ~= true then
			lastIndex = index
		end
	end
	for index = 1, #stepList do
		local step = stepList[index]
		local nextStep = stepList[index + 1]
		if step ~= nil and nextStep ~= nil and step.type == "goto" and nextStep.type == "meet_character"
			and index + 1 < lastIndex then
			local hasWork = false
			for _, s in ipairs(stepList) do
				if s ~= nil and (s.type == "fieldwork" or s.type == "spawn_item" or s.type == "pickup_item"
					or s.type == "deliver_item" or s.type == "spawn_vehicle" or s.type == "vehicles_near_place"
					or s.type == "dismantle_world_object" or s.type == "install_world_object"
					-- R18: a phone call is a real player action too (martin_survey's survey calls);
					-- without this the survey's goto+meet pairs looked like pure information hand-over
					-- once its trailing check step became the final in-person debrief.
					or s.type == "phone_call" or s.type == "check") then
					hasWork = true
					break
				end
			end
			if not hasWork then
				return true
			end
		end
	end
	return false
end

--- spawn_vehicle step that provisions the vehicle a condition step operates on: the nearest
--- spawn_vehicle before the condition step, else the quest's first spawn_vehicle.
local function _findConditionProvisionStep(steps, conditionIndex)
	if steps == nil then
		return nil
	end
	for index = conditionIndex - 1, 1, -1 do
		local step = steps[index]
		if step ~= nil and step.type == "spawn_vehicle" then
			return step
		end
	end
	for _, step in ipairs(steps) do
		if step ~= nil and step.type == "spawn_vehicle" then
			return step
		end
	end
	return nil
end

--- Propellant fill type names sold by any live map buying station (gas/charging/methane), read
--- through the production module's station data. Nil when the game/placeable system is unavailable
--- (pure-Lua lint environments) — the caller then fails soft (refuel_unverifiable_vehicle).
local function _resolveStationFuelFillTypeNames()
	if IAQuestVehicleCondition ~= nil
		and type(IAQuestVehicleCondition.getMapStationFuelFillTypeNames) == "function" then
		return IAQuestVehicleCondition.getMapStationFuelFillTypeNames()
	end
	return nil
end

--- Propellant fill type names of the vehicle(s) a spawn_vehicle step actually provisions, resolved
--- statically from the step's loan xmlFilename or the giver's scenario fleet. Nil when the vehicle
--- cannot be resolved at lint time (missing scenario/mirrored data) — the caller then fails soft.
local function _resolveProvisionedVehicleFuelFillTypes(spawnStep, options)
	if spawnStep == nil then
		return nil
	end
	local modDir = options ~= nil and options.modDir or nil
	if modDir == nil and IANeighbours ~= nil then
		modDir = IANeighbours.dir
	end
	local source = _lower(spawnStep.vehicleSource or "")
	local xmlFilenames = {}
	if source == "loan" then
		if spawnStep.vehicles ~= nil and #spawnStep.vehicles > 0 then
			for _, vehicle in ipairs(spawnStep.vehicles) do
				if vehicle ~= nil and vehicle.xmlFilename ~= nil and vehicle.xmlFilename ~= "" then
					table.insert(xmlFilenames, vehicle.xmlFilename)
				end
			end
		end
		if #xmlFilenames == 0 and spawnStep.xmlFilename ~= nil and spawnStep.xmlFilename ~= "" then
			table.insert(xmlFilenames, spawnStep.xmlFilename)
		end
	elseif source == "character" then
		local character = spawnStep.character
		if character == nil or character == "" then
			character = spawnStep.position ~= nil and spawnStep.position.character or nil
		end
		local requiredType = spawnStep.vehicleType
		if requiredType == nil or requiredType == "" then
			requiredType = spawnStep.position ~= nil and spawnStep.position.vehicleType or nil
		end
		if character ~= nil and character ~= "" and requiredType ~= nil and requiredType ~= "" then
			local fleetFiles = options ~= nil and options.characterVehicleFilenames or nil
			if fleetFiles == nil and options ~= nil and options.useScenarioFleet ~= false then
				fleetFiles = IAQuestLint.loadCharacterVehicleFilenames(modDir)
			end
			local byType = fleetFiles ~= nil and fleetFiles[tostring(character)] or nil
			local xmlFilename = byType ~= nil and byType[_lower(requiredType)] or nil
			if xmlFilename ~= nil and xmlFilename ~= "" then
				table.insert(xmlFilenames, xmlFilename)
			end
		end
	end
	if #xmlFilenames == 0 then
		return nil
	end
	local names = {}
	for _, xmlFilename in ipairs(xmlFilenames) do
		local resolved = _readVehicleFuelFillTypeNames(modDir, xmlFilename)
		if resolved ~= nil then
			for name in pairs(resolved) do
				names[name] = true
			end
		end
	end
	if next(names) == nil then
		return nil
	end
	return names
end

--- Bulk fill types a vehicle config XML can carry, read from the fill-unit allow lists
--- (`#fillTypes` tokens) and fill-unit categories (`#fillTypeCategories` tokens resolved by the
--- engine category registry; "BULK" also falls back to the catalog's known bulk types). Nil when
--- the XML cannot be read.
local function _readVehicleBulkFillTypes(modDir, xmlFilename)
	if fileExists == nil or loadXMLFile == nil or getXMLString == nil then
		return nil
	end
	local path = _mirroredVehicleDataPath(modDir, xmlFilename)
	if path == nil then
		return nil
	end
	local xml = loadXMLFile("FosQuestAuditVehicleBulk", path)
	if xml == nil or xml == 0 then
		return nil
	end
	local names = {}
	local function add(value)
		local normalized = _normalizeFillTypeName(value)
		if normalized ~= nil then
			names[normalized] = true
		end
	end
	local function addCategory(categoryName)
		if categoryName == nil or categoryName == "" then
			return
		end
		if string.lower(tostring(categoryName)) == "bulk" then
			for bulkName in pairs(IAQuestLint.BULK_FILL_TYPES) do
				add(bulkName)
			end
			return
		end
		-- Vehicle XML uses many named fill-type categories besides BULK (for example
		-- AUGERWAGON on the Distinction Triple Hopper). Resolve those through the engine
		-- registry instead of treating the category name itself as a fill type. This keeps
		-- the audit aligned with the same category semantics used by fill units at runtime.
		local manager = g_fillTypeManager
		if manager == nil or type(manager.getFillTypesByCategoryNames) ~= "function" then
			return
		end
		local ok, fillTypeIndices = IAsafeCall("IAQuestLint.getFillTypesByCategoryNames",
			manager.getFillTypesByCategoryNames,
			manager, tostring(categoryName), nil)
		if not ok or type(fillTypeIndices) ~= "table" then
			return
		end
		for _, fillTypeIndex in ipairs(fillTypeIndices) do
			local desc = manager.indexToFillType ~= nil and manager.indexToFillType[fillTypeIndex] or nil
			if desc == nil and type(manager.getFillTypeByIndex) == "function" then
				local okDesc, resolvedDesc = IAsafeCall("IAQuestLint.getFillTypeByIndex",
					manager.getFillTypeByIndex, manager, fillTypeIndex)
				if okDesc then
					desc = resolvedDesc
				end
			end
			if desc ~= nil and desc.name ~= nil then
				add(desc.name)
			end
		end
	end
	local configIndex = 0
	while true do
		local configKey = string.format("vehicle.fillUnit.fillUnitConfigurations.fillUnitConfiguration(%d)", configIndex)
		local unitIndex = 0
		local sawUnit = false
		while true do
			local unitKey = string.format("%s.fillUnits.fillUnit(%d)", configKey, unitIndex)
			local fillTypes = getXMLString(xml, unitKey .. "#fillTypes", nil)
			local categories = getXMLString(xml, unitKey .. "#fillTypeCategories", nil)
			if fillTypes == nil and categories == nil then
				break
			end
			sawUnit = true
			if fillTypes ~= nil then
				for token in string.gmatch(fillTypes, "%S+") do
					add(token)
				end
			end
			if categories ~= nil then
				for token in string.gmatch(categories, "%S+") do
					addCategory(token)
				end
			end
			unitIndex = unitIndex + 1
		end
		if not sawUnit then
			break
		end
		configIndex = configIndex + 1
	end
	delete(xml)
	if next(names) == nil then
		return nil
	end
	return names
end

--- Vehicle XML filenames of the convoy a bulk step actually carries with: the spawn_vehicle step's
--- loan package / giver fleet unit PLUS the trailer resolved from the preceding attach_vehicle step
--- (R15 B2: the trailer, not the tractor/truck, is the unit that holds the bulk). Nil when no
--- filename resolves — the caller then fails soft.
local function _resolveProvisionedBulkCarrierXmlFilenames(spawnStep, options, steps, bulkIndex)
	if spawnStep == nil then
		return nil
	end
	local modDir = options ~= nil and options.modDir or nil
	if modDir == nil and IANeighbours ~= nil then
		modDir = IANeighbours.dir
	end
	local source = _lower(spawnStep.vehicleSource or "")
	local xmlFilenames = {}
	if source == "loan" then
		if spawnStep.vehicles ~= nil and #spawnStep.vehicles > 0 then
			for _, vehicle in ipairs(spawnStep.vehicles) do
				if vehicle ~= nil and vehicle.xmlFilename ~= nil and vehicle.xmlFilename ~= "" then
					table.insert(xmlFilenames, vehicle.xmlFilename)
				end
			end
		end
		if #xmlFilenames == 0 and spawnStep.xmlFilename ~= nil and spawnStep.xmlFilename ~= "" then
			table.insert(xmlFilenames, spawnStep.xmlFilename)
		end
	elseif source == "character" then
		local character = spawnStep.character
		if character == nil or character == "" then
			character = spawnStep.position ~= nil and spawnStep.position.character or nil
		end
		local requiredType = spawnStep.vehicleType
		if requiredType == nil or requiredType == "" then
			requiredType = spawnStep.position ~= nil and spawnStep.position.vehicleType or nil
		end
		if character ~= nil and character ~= "" and requiredType ~= nil and requiredType ~= "" then
			local fleetFiles = options ~= nil and options.characterVehicleFilenames or nil
			if fleetFiles == nil and options ~= nil and options.useScenarioFleet ~= false then
				fleetFiles = IAQuestLint.loadCharacterVehicleFilenames(modDir)
			end
			local byType = fleetFiles ~= nil and fleetFiles[tostring(character)] or nil
			local xmlFilename = byType ~= nil and byType[_lower(requiredType)] or nil
			if xmlFilename ~= nil and xmlFilename ~= "" then
				table.insert(xmlFilenames, xmlFilename)
			end
		end
	end
	-- R15 B2: a character-borrowed bulk convoy borrows the tractor/truck via spawn_vehicle and the
	-- trailer via attach_vehicle. The trailer (not the tractor) is the unit that actually carries
	-- the bulk, so also resolve the preceding attachment step's trailer.
	if type(steps) == "table" and bulkIndex ~= nil then
		local fleetByCategory = options ~= nil and options.characterVehicleFilenamesByCategory or nil
		if fleetByCategory == nil and options ~= nil and options.useScenarioFleet ~= false then
			fleetByCategory = IAQuestLint.loadCharacterVehicleFilenamesByCategory(modDir)
		end
		for i = bulkIndex - 1, 1, -1 do
			local candidate = steps[i]
			if candidate ~= nil and candidate.type == "attach_vehicle" and candidate.attachmentCategory ~= nil and candidate.attachmentCategory ~= "" then
				local character = candidate.character
				if character == nil or character == "" then
					character = candidate.position ~= nil and candidate.position.character or nil
				end
				if character == nil or character == "" and spawnStep ~= nil then
					character = spawnStep.character
				end
				local byCat = fleetByCategory ~= nil and fleetByCategory[tostring(character)] or nil
				local xmlFilename = byCat ~= nil and byCat[_lower(candidate.attachmentCategory)] or nil
				if xmlFilename ~= nil and xmlFilename ~= "" then
					table.insert(xmlFilenames, xmlFilename)
				end
				break
			end
		end
	end
	if #xmlFilenames == 0 then
		return nil
	end
	return xmlFilenames
end

--- Bulk fill type names of the vehicle(s) a spawn_vehicle step provisions, resolved statically
--- from the loan xmlFilenames or the giver's scenario fleet (same source resolution as the fuel
--- variant). Nil when unresolvable — the caller then fails soft.
local function _resolveProvisionedVehicleBulkFillTypes(spawnStep, options, steps, bulkIndex)
	local modDir = options ~= nil and options.modDir or nil
	if modDir == nil and IANeighbours ~= nil then
		modDir = IANeighbours.dir
	end
	local xmlFilenames = _resolveProvisionedBulkCarrierXmlFilenames(spawnStep, options, steps, bulkIndex)
	if xmlFilenames == nil then
		return nil
	end
	local names = {}
	for _, xmlFilename in ipairs(xmlFilenames) do
		local resolved = _readVehicleBulkFillTypes(modDir, xmlFilename)
		if resolved ~= nil then
			for name in pairs(resolved) do
				names[name] = true
			end
		end
	end
	if next(names) == nil then
		return nil
	end
	return names
end

--- Bulk fill-unit capacity (litres) of a vehicle config XML for the given fill type. A fill unit
--- counts when its engine-resolved category supports the type or lists the fill type explicitly.
--- Returns the maximum matching capacity across the config's fill-unit configurations, or nil when
--- unresolvable/absent.
local function _readVehicleBulkCapacity(modDir, xmlFilename, fillTypeKey)
	if fileExists == nil or loadXMLFile == nil or getXMLString == nil then
		return nil
	end
	local path = _mirroredVehicleDataPath(modDir, xmlFilename)
	if path == nil then
		return nil
	end
	local xml = loadXMLFile("FosQuestAuditVehicleBulkCapacity", path)
	if xml == nil or xml == 0 then
		return nil
	end
	local function categorySupportsFillType(categoryName)
		if categoryName == nil or categoryName == "" or fillTypeKey == nil then
			return false
		end
		if string.lower(tostring(categoryName)) == "bulk" then
			return IAQuestLint.BULK_FILL_TYPES[fillTypeKey] == true
		end
		local manager = g_fillTypeManager
		if manager == nil or type(manager.getFillTypesByCategoryNames) ~= "function" then
			return false
		end
		local ok, fillTypeIndices = IAsafeCall("IAQuestLint.getFillTypesByCategoryNames",
			manager.getFillTypesByCategoryNames,
			manager, tostring(categoryName), nil)
		if not ok or type(fillTypeIndices) ~= "table" then
			return false
		end
		local wantedIndex = IAQuestVehicleCondition ~= nil
			and type(IAQuestVehicleCondition.resolveFillTypeIndex) == "function"
			and IAQuestVehicleCondition.resolveFillTypeIndex(fillTypeKey) or nil
		if wantedIndex ~= nil then
			for _, fillTypeIndex in ipairs(fillTypeIndices) do
				if tonumber(fillTypeIndex) == tonumber(wantedIndex) then
					return true
				end
			end
		end
		for _, fillTypeIndex in ipairs(fillTypeIndices) do
			local desc = manager.indexToFillType ~= nil and manager.indexToFillType[fillTypeIndex] or nil
			if desc ~= nil and desc.name ~= nil
				and _normalizeFillTypeName(desc.name) == fillTypeKey then
				return true
			end
		end
		return false
	end
	local maxCapacity = nil
	local configIndex = 0
	while true do
		local configKey = string.format("vehicle.fillUnit.fillUnitConfigurations.fillUnitConfiguration(%d)", configIndex)
		local unitIndex = 0
		local sawUnit = false
		while true do
			local unitKey = string.format("%s.fillUnits.fillUnit(%d)", configKey, unitIndex)
			local capacity = tonumber(getXMLString(xml, unitKey .. "#capacity", nil))
			local fillTypes = getXMLString(xml, unitKey .. "#fillTypes", nil)
			local categories = getXMLString(xml, unitKey .. "#fillTypeCategories", nil)
			if fillTypes == nil and categories == nil then
				break
			end
			sawUnit = true
			local carries = false
			if categories ~= nil then
				for token in string.gmatch(categories, "%S+") do
					if categorySupportsFillType(token) then
						carries = true
						break
					end
				end
			end
			if not carries and fillTypeKey ~= nil and fillTypes ~= nil then
				for token in string.gmatch(fillTypes, "%S+") do
					if _normalizeFillTypeName(token) == fillTypeKey then
						carries = true
						break
					end
				end
			end
			if carries and capacity ~= nil and capacity > 0 then
				if maxCapacity == nil or capacity > maxCapacity then
					maxCapacity = capacity
				end
			end
			unitIndex = unitIndex + 1
		end
		if not sawUnit then
			break
		end
		configIndex = configIndex + 1
	end
	delete(xml)
	return maxCapacity
end

--- Bulk capacity (litres) the provisioned convoy can actually hold: the maximum bulk fill-unit
--- capacity across the spawn_vehicle unit and its attached trailer. Nil when the carrier XML cannot
--- be resolved/read — the caller then fails soft (no false positives).
local function _resolveProvisionedVehicleBulkCapacity(spawnStep, options, steps, bulkIndex, fillTypeKey)
	local modDir = options ~= nil and options.modDir or nil
	if modDir == nil and IANeighbours ~= nil then
		modDir = IANeighbours.dir
	end
	local xmlFilenames = _resolveProvisionedBulkCarrierXmlFilenames(spawnStep, options, steps, bulkIndex)
	if xmlFilenames == nil then
		return nil
	end
	local maxCapacity = nil
	for _, xmlFilename in ipairs(xmlFilenames) do
		local capacity = _readVehicleBulkCapacity(modDir, xmlFilename, fillTypeKey)
		if capacity ~= nil and (maxCapacity == nil or capacity > maxCapacity) then
			maxCapacity = capacity
		end
	end
	return maxCapacity
end

--- Canonical normalized fill-type name of a bulk step's <fillType>, or nil when it cannot be
--- resolved in this environment (live fill type manager first, catalog fallback).
local function _resolveBulkFillTypeKey(name)
	if name == nil or name == "" then
		return nil
	end
	if IAQuestVehicleCondition ~= nil and type(IAQuestVehicleCondition.resolveFillTypeIndex) == "function" then
		local index = IAQuestVehicleCondition.resolveFillTypeIndex(name)
		if index ~= nil and type(IAQuestVehicleCondition.getFillTypeName) == "function" then
			local resolved = IAQuestVehicleCondition.getFillTypeName(index)
			if resolved ~= nil then
				return _normalizeFillTypeName(resolved)
			end
		end
	end
	local normalized = _normalizeFillTypeName(name)
	if normalized ~= nil and IAQuestLint.BULK_FILL_TYPES[normalized] then
		return normalized
	end
	return nil
end

--- Find the spawn_vehicle step a bulk step operates on: its <vehicleRef>, else the first
--- spawn_vehicle step in the quest, else nil.
local function _findBulkProvisionStep(steps, bulkIndex)
	if steps == nil then
		return nil
	end
	local step = steps[bulkIndex]
	if step ~= nil and step.vehicleRef ~= nil and step.vehicleRef ~= "" then
		for _, candidate in ipairs(steps) do
			if candidate ~= nil and candidate.id == step.vehicleRef and candidate.type == "spawn_vehicle" then
				return candidate
			end
		end
	end
	for _, candidate in ipairs(steps) do
		if candidate ~= nil and candidate.type == "spawn_vehicle" then
			return candidate
		end
	end
	return nil
end

--- Audit one parsed quest definition for production readiness.
--- @param table def IAQuestDefinition
--- @param string relPath
--- @param table perQuest accumulator
--- @param table options { modDir, characterVehicles, characterVehicleFilenames }
function IAQuestLint.auditProductionDefinition(def, relPath, perQuest, options)
	local steps = def ~= nil and def.steps or {}
	perQuest.flags = perQuest.flags or {}
	perQuest.errors = perQuest.errors or 0
	perQuest.warnings = perQuest.warnings or 0
	local baseDir = options ~= nil and options.modDir or nil
	if baseDir == nil and IANeighbours ~= nil then
		baseDir = IANeighbours.dir
	end

	if def ~= nil and def.disabled == true then
		table.insert(perQuest.flags, "disabled")
		if def.disabledReason == nil or def.disabledReason == "" then
			_flag(perQuest, "error", "disabled_without_reason", "quest is disabled but has no <disabledReason>")
		end
	end

	-- Item steps: explicit, semantically correct asset required.
	local hasSpawnVehicle = false
	local hasFieldPosition = false
	for _, step in ipairs(steps) do
		if step ~= nil and step.type == "spawn_vehicle" then
			hasSpawnVehicle = true
		end
		if step ~= nil and step.position ~= nil and step.position.selector == "field" then
			hasFieldPosition = true
		end
	end

	-- R18 acceptance 2/4 — borrow quests. Two structural gates that make "the marker sits on the
	-- machine that is really handed over" and "the quest ends with every borrowed item back on its
	-- own slot" content guarantees instead of runtime luck:
	--   * the goto directly before a borrow step must use <position selector="neighbourVehicle">.
	--     A `placeType` selector is resolved by picking a RANDOM free slot of the giver's yard
	--     (IAQuestPositionResolver.resolvePlaceType), which is exactly how interval_silo_supply's
	--     "get the tractor" marker ended up on an empty spot;
	--   * a borrow quest that has a return leg (park/detach at the yard) must END with that return
	--     step, so the run cannot complete while a borrowed unit is still away. R24 M6 narrows
	--     "END" to "no further WORK": the hand-over may still be followed by the quest's closing
	--     conversation (an in-person meet_character at the return place, or a phone_call, which has
	--     no world location at all). Anything that travels, works, or moves goods/items after the
	--     hand-over still flags — see _isClosingDebriefStep.
	local function _isBorrowStep(step)
		if step == nil then
			return false
		end
		if step.type == "attach_vehicle" then
			return true
		end
		return step.type == "spawn_vehicle" and step.vehicleSource ~= nil
			and _lower(step.vehicleSource) == "character"
	end
	local function _isHomebasePos(position)
		if position == nil then
			return false
		end
		local placeType = position.placeType or position.type
		if placeType ~= nil and _lower(placeType) == "character_homebase" then
			return true
		end
		local types = position.placeTypes or position.sizeTypes
		if type(types) == "table" then
			for _, entry in ipairs(types) do
				if _lower(entry) == "character_homebase" then
					return true
				end
			end
		end
		return false
	end
	local function _isReturnStep(step)
		if step == nil then
			return false
		end
		if step.type ~= "park_vehicle" and step.type ~= "detach_vehicle" then
			return false
		end
		return step.position == nil or step.position.selector == nil or _isHomebasePos(step.position)
	end
	--- True when two <position> selector tables address the same place for the purpose of "the
	--- debrief happens where the machine was handed back".
	---
	--- The lint has no world pose: it only sees the authoring selectors (IAQuestPositionResolver
	--- turns them into nodes at runtime, and this pure module must not depend on game globals). The
	--- comparison is therefore structural and narrows itself to the fields that identify a place
	--- FAMILY: selector kind, placeType, character scope, silo owner and slot index. Fields that
	--- legitimately differ between a park step and a conversation step are ignored:
	---   * minPlaceSize / placeSizes — the park step needs a vehicle-sized slot, the debrief a
	---     character-sized one, but both resolve inside the same yard (kyle_test_drive: park at the
	---     homebase with minPlaceSize="vehicle", debrief at the same homebase with "character");
	---   * vehicleType / attachmentCategory / offsetX/Y/Z / rotationY — they describe the object or
	---     the marker jitter, not the location.
	--- A missing character only matches a missing character: "character_homebase" without a
	--- <character> resolves through resolvePlaceType to a RANDOM neighbour's yard, so it must never
	--- be accepted as "the yard we just returned the machine to". The character has to be stated
	--- explicitly on both sides for the same-place claim to be provable.
	local function _isSameTargetPosition(a, b)
		if a == nil or b == nil then
			return false
		end
		if _lower(a.character) ~= _lower(b.character) then
			return false
		end
		if _lower(a.siloOwner) ~= _lower(b.siloOwner) then
			return false
		end
		if (tonumber(a.index) or -1) ~= (tonumber(b.index) or -1) then
			return false
		end
		local selectorA, selectorB = _lower(a.selector), _lower(b.selector)
		if selectorA == selectorB then
			return _lower(a.placeType) == _lower(b.placeType)
		end
		-- Two spellings of the same place: `characterFrontDoor` resolves ONLY to a place with
		-- type == "character_homebase" that is assigned to that character
		-- (IAQuestPositionResolver:resolveCharacterFrontDoor), i.e. it is literally the yard the
		-- unit was just parked in. A door-side debrief after parking in that yard is the same
		-- location, so it is not travel.
		local function _isHomebaseFamily(selector, position)
			if selector == "characterfrontdoor" then
				return true
			end
			return selector == "placetype" and _isHomebasePos(position)
		end
		if _isHomebaseFamily(selectorA, a) and _isHomebaseFamily(selectorB, b) then
			return true
		end
		return false
	end
	--- True when `step` is the closing conversation of a borrow run, i.e. the debrief that may
	--- follow the hand-over without breaking "the borrowed unit is back before the run ends".
	---
	--- Allowed:
	---   * phone_call — a call has no world location and moves nothing;
	---   * meet_character whose <position> selects the same place family as `returnAnchor`
	---     (_isSameTargetPosition), or whose selector explicitly references the hand-over
	---     (<position stepRef="return_car"> / <position relativeTo="return_home">);
	--- Everything else (goto, fieldwork, spawn_item/pickup_item/deliver_item, load_bulk/deliver_bulk,
	--- spawn_vehicle, dismantle_world_object/install_world_object, run_distance, check, wait, …) is
	--- real work and keeps the flag — because after that work the run can complete with the borrowed
	--- item still away, or the "debrief" is really a trip to a different place.
	local function _isClosingDebriefStep(step, returnAnchor, returnStepId, returnAnchorStepId)
		if step == nil then
			return false
		end
		if step.type == "phone_call" then
			return true
		end
		if step.type ~= "meet_character" then
			return false
		end
		local position = step.position
		if position ~= nil then
			local ref = position.stepRef or position.relativeTo
			if ref ~= nil and (ref == returnStepId or ref == returnAnchorStepId) then
				return true
			end
		end
		if returnAnchor == nil then
			-- Information limit: neither the return step nor any earlier non-background step
			-- carries a selector, so the lint cannot prove "somewhere else". The meet does not move
			-- the borrowed unit, so the hand-over guarantee still holds — accept the closing
			-- conversation instead of flagging honest content for missing data.
			return true
		end
		if position == nil or position.selector == nil then
			-- A meet_character without a selector cannot be proven to sit at the return place; it
			-- is also unfulfillable at runtime (IAQuestMeeting:_resolveStepPose returns nil) and is
			-- already rejected as "requires a <position>" by the catalog lint, so keep this flag.
			return false
		end
		return _isSameTargetPosition(returnAnchor, position)
	end
	local spawnItemSteps = {}
	for _, step in ipairs(steps) do
		if step ~= nil and step.type == "spawn_item" and step.id ~= nil then
			spawnItemSteps[tostring(step.id)] = step
		end
	end
	for _, step in ipairs(steps) do
		if step ~= nil and step.type == "deliver_item" and step.itemStepRef ~= nil then
			local sourceStep = spawnItemSteps[tostring(step.itemStepRef)]
			local sourcePosition = sourceStep ~= nil and sourceStep.position or nil
			local destinationPosition = step.deliveryPoint or step.position
			if _isSameTargetPosition(sourcePosition, destinationPosition) then
				_flag(perQuest, "error", "item_delivery_same_source_destination",
					"delivery step '" .. tostring(step.id) .. "' uses the same position for item pickup and delivery")
			end
		end
	end
	local hasBorrowStep = false
	for index, step in ipairs(steps) do
		if _isBorrowStep(step) then
			hasBorrowStep = true
			-- (a) the goto right before the borrow step must point at the unit, not at a place.
			local previous = nil
			for prevIndex = index - 1, 1, -1 do
				local candidate = steps[prevIndex]
				if candidate ~= nil and candidate.background ~= true then
					previous = candidate
					break
				end
			end
			if previous ~= nil and previous.type == "goto"
				and (previous.position == nil or previous.position.selector ~= "neighbourVehicle") then
				_flag(perQuest, "error", "borrow_collect_marker_not_unit_pose",
					"goto step '" .. tostring(previous.id) .. "' hands over the unit for borrow step '"
						.. tostring(step.id) .. "' but points at a place, not at the unit "
						.. "(use <position selector=\"neighbourVehicle\"> so the collect marker equals the borrowed item's real standing pose)")
			end
		end
	end
	if hasBorrowStep then
		-- (b) after the hand-over only the closing conversation may follow (R24 M6).
		-- Old logic (up to R23): the LAST non-background step had to be the return step, so an
		-- in-person debrief at the return location (the user's explicit request for
		-- kyle_test_drive: "an in-person conversation at his home instead of a call at the end",
		-- same shape as martin_survey's `debrief`) was flagged as if the machine were still away.
		-- New logic: locate the LAST non-background return step (the hand-over) and demand that
		-- every non-background step after it is a closing debrief at that same place
		-- (_isClosingDebriefStep). A trailing goto/fieldwork/item or bulk step/check/wait keeps
		-- the flag with the same id and severity.
		local lastReturnIndex, lastReturnStep = nil, nil
		for index, step in ipairs(steps) do
			if step ~= nil and step.background ~= true and _isReturnStep(step) then
				lastReturnIndex, lastReturnStep = index, step
			end
		end
		if lastReturnStep ~= nil then
			-- The place the unit was handed back to: the return step's own <position>, else the
			-- position of the step that brought it there (a bare park_vehicle/detach_vehicle has no
			-- selector of its own — it parks wherever the vehicle already stands, which is the
			-- previous goto's target).
			local returnAnchor, returnAnchorStepId = nil, nil
			if lastReturnStep.position ~= nil and lastReturnStep.position.selector ~= nil then
				returnAnchor, returnAnchorStepId = lastReturnStep.position, lastReturnStep.id
			else
				for prevIndex = lastReturnIndex - 1, 1, -1 do
					local candidate = steps[prevIndex]
					if candidate ~= nil and candidate.background ~= true
						and candidate.position ~= nil and candidate.position.selector ~= nil then
						returnAnchor, returnAnchorStepId = candidate.position, candidate.id
						break
					end
				end
			end
			for trailingIndex = lastReturnIndex + 1, #steps do
				local trailing = steps[trailingIndex]
				if trailing ~= nil and trailing.background ~= true
					and not _isClosingDebriefStep(trailing, returnAnchor, lastReturnStep.id, returnAnchorStepId) then
					_flag(perQuest, "error", "borrow_return_not_final_step",
						"quest borrows fleet equipment and has a homebase return leg ('"
							.. tostring(lastReturnStep.id) .. "' " .. tostring(lastReturnStep.type)
							.. "), but step '" .. tostring(trailing.id) .. "' (" .. tostring(trailing.type)
							.. ") follows it — only the closing conversation (meet_character at the return"
							.. " location, or phone_call) may come after the hand-over, otherwise the run"
							.. " could complete with the borrowed item still away")
					break
				end
			end
		end
	end

	-- R16: a quest-level <condition type="fieldState"> is resolved through the quest's first field
	-- position step (IAQuestManager:_publishQuestFieldState). Without any field step it can never be
	-- satisfied, so the quest would be offered-but-never-starting.
	if def ~= nil and type(def.conditions) == "table" then
		for _, condition in ipairs(def.conditions) do
			if condition ~= nil and condition.type == "fieldState" and not hasFieldPosition then
				_flag(perQuest, "error", "condition_fieldstate_without_field_target",
					"quest-level fieldState condition has no field <position> step to resolve the field state against")
			end
		end
	end

	for index, step in ipairs(steps) do
		if step ~= nil and step.type == "spawn_item" then
			local itemType = step.itemType
			if itemType == nil or itemType == "" then
				_flag(perQuest, "error", "spawn_item_missing_itemType",
					"step '" .. tostring(step.id) .. "' has no <itemType>")
			elseif not IAQuestLint.ITEM_TYPES[tostring(itemType)] then
				_flag(perQuest, "error", "spawn_item_unknown_itemType",
					"step '" .. tostring(step.id) .. "' uses unknown itemType '" .. tostring(itemType) .. "'")
			end
			-- itemType="prop" needs a convex collision skin around the visuals; without it the prop
			-- has no physics body and can render as an invisible/unpickable object (R16 small part).
			if itemType == "prop" and (step.collisionSkin == nil or step.collisionSkin == "") then
				_flag(perQuest, "error", "prop_item_missing_collision_skin",
					"prop step '" .. tostring(step.id) .. "' has no <collisionSkin> (box12/box22)")
			end

			local explicitAssets = {}
			if step.palletFilename ~= nil and step.palletFilename ~= "" then
				table.insert(explicitAssets, { kind = "palletFilename", value = step.palletFilename })
			end
			if step.propFilename ~= nil and step.propFilename ~= "" then
				table.insert(explicitAssets, { kind = "propFilename", value = step.propFilename })
			end
			if step.placeableFilename ~= nil and step.placeableFilename ~= "" then
				table.insert(explicitAssets, { kind = "placeableFilename", value = step.placeableFilename })
			end
			if #explicitAssets > 1 then
				_flag(perQuest, "error", "spawn_item_ambiguous_asset",
					"step '" .. tostring(step.id) .. "' declares more than one item asset")
			end

			local assetValue = #explicitAssets > 0 and explicitAssets[1].value or nil
			-- Bales resolve their asset from fillType + baleShape (g_baleManager); logs resolve from
			-- treeType (default lodgepolePine). Every other family needs an explicit asset field.
			local resolvedByFillType = (itemType == "bale" and step.fillType ~= nil and step.fillType ~= "")
				or itemType == "log"
			if assetValue == nil and not resolvedByFillType then
				_flag(perQuest, "error", "spawn_item_missing_asset",
					"step '" .. tostring(step.id) .. "' has no explicit palletFilename/propFilename/placeableFilename")
			end

			if assetValue ~= nil then
				local blockedReason = IAQuestLint.BLOCKED_ASSETS[_normalizeAssetKey(assetValue)]
				if blockedReason ~= nil then
					_flag(perQuest, "error", "spawn_item_blocked_asset",
						"step '" .. tostring(step.id) .. "' uses BLOCKED asset: " .. tostring(blockedReason))
				end
			end

			-- Generic bulk / wheat pallet stand-ins for non-bulk semantics.
			local semantic = IAQuestLint.classifyItemSemantic(_itemSemanticText(def, step))
			local genericPallet = assetValue ~= nil
				and _normalizeAssetKey(assetValue) == _normalizeAssetKey(IAQuestLint.GENERIC_BULK_PALLET_FILENAME)
			local implicitBulkPallet = assetValue == nil and itemType == "pallet"
				and step.fillType ~= nil and IAQuestLint.BULK_FILL_TYPES[tostring(step.fillType)] == true
			if genericPallet or implicitBulkPallet then
				if semantic ~= nil then
					_flag(perQuest, "error", "spawn_item_placeholder_asset",
						"step '" .. tostring(step.id) .. "' uses the generic bulk pallet for '" .. semantic .. "'")
					if IAQuestLint.BLOCKED_CATEGORIES[semantic] == true then
						table.insert(perQuest.flags, "blocked_category:" .. semantic)
					end
				elseif genericPallet then
					_flag(perQuest, "warning", "spawn_item_generic_bulk_pallet",
						"step '" .. tostring(step.id) .. "' uses the generic bulk pallet without a bulk semantic")
				else
					_flag(perQuest, "error", "spawn_item_implicit_bulk_asset",
						"step '" .. tostring(step.id) .. "' relies on the implicit fillType pallet; declare palletFilename explicitly")
				end
			end
		elseif step ~= nil and step.type == "spawn_vehicle" then
			local hasType = (step.vehicleType ~= nil and step.vehicleType ~= "")
				or (step.xmlFilename ~= nil and step.xmlFilename ~= "")
				or (step.vehicles ~= nil and #step.vehicles > 0)
				or (step.position ~= nil and step.position.vehicleType ~= nil and step.position.vehicleType ~= "")
			if not hasType then
				_flag(perQuest, "error", "spawn_vehicle_missing_type",
					"spawn_vehicle step '" .. tostring(step.id) .. "' has no vehicleType/xmlFilename/vehicles")
			end
			if step.vehicleSource == "character" then
				local scopeCharacter = step.character
				if scopeCharacter == nil or scopeCharacter == "" then
					scopeCharacter = step.position ~= nil and step.position.character or nil
				end
				if scopeCharacter == nil or scopeCharacter == "" then
					_flag(perQuest, "error", "spawn_vehicle_unscoped_character",
						"spawn_vehicle step '" .. tostring(step.id) .. "' with vehicleSource=character has no character scope")
				elseif options ~= nil and options.characterVehicles ~= nil then
					-- The giver's fleet is known (scenario XML): a required type it does not own can
					-- never be provisioned, so the quest must not be offered.
					local fleet = options.characterVehicles[tostring(scopeCharacter)]
					local requiredType = step.vehicleType
					if requiredType == nil or requiredType == "" then
						requiredType = step.position ~= nil and step.position.vehicleType or nil
					end
					local requiredCategory = step.attachmentCategory or step.category
					if requiredCategory == nil or requiredCategory == "" then
						requiredCategory = step.position ~= nil
							and (step.position.attachmentCategory or step.position.category) or nil
					end
					if fleet == nil then
						_flag(perQuest, "error", "spawn_vehicle_unresolvable_source",
							"vehicleSource=character step '" .. tostring(step.id) .. "' targets character " .. tostring(scopeCharacter) .. " who has no fleet in the scenario")
					elseif requiredType ~= nil and requiredType ~= "" and fleet[_lower(requiredType)] ~= true then
						_flag(perQuest, "error", "spawn_vehicle_unresolvable_source",
							"vehicleSource=character step '" .. tostring(step.id) .. "' requires '" .. tostring(requiredType) .. "' but character " .. tostring(scopeCharacter) .. " has no such vehicle")
					elseif requiredCategory ~= nil and requiredCategory ~= "" then
						-- R16: implement/sprayer/trailer/header borrow — the attachment category must
						-- exist in the giver's fleet as well, not only the base vehicle type.
						local cats = options.characterVehicleCategories
							and options.characterVehicleCategories[tostring(scopeCharacter)] or nil
						if cats ~= nil and cats[_lower(requiredCategory)] ~= true then
							_flag(perQuest, "error", "spawn_vehicle_unresolvable_source",
								"vehicleSource=character step '" .. tostring(step.id) .. "' requires attachment category '"
									.. tostring(requiredCategory) .. "' but character " .. tostring(scopeCharacter) .. " has no such vehicle")
						end
					end
				end
			end
			local hasReturn = false
			for laterIndex = index + 1, #steps do
				local later = steps[laterIndex]
				if later ~= nil and IAQuestLint.VEHICLE_RETURN_STEP_TYPES[tostring(later.type)] then
					hasReturn = true
					break
				end
			end
			if not hasReturn then
				_flag(perQuest, "error", "spawn_vehicle_no_return",
					"spawn_vehicle step '" .. tostring(step.id) .. "' has no later park_vehicle/deliver_vehicle/return step")
			end
			-- R16 random vehicle pool: every referenced category must exist in the built-in pool
			-- and every explicit <vehiclePool> path must exist in the mirrored data.
			local poolCategory = step.vehicleCategory
			if poolCategory == nil or poolCategory == "" then
				poolCategory = step.questRandomVehicleCategory
			end
			if poolCategory ~= nil and poolCategory ~= ""
				and IAQuestVehicleProvisioning ~= nil and type(IAQuestVehicleProvisioning.pickVehicleFromPool) == "function" then
				local probe = IAQuestVehicleProvisioning.pickVehicleFromPool(poolCategory, "audit")
				if probe == nil then
					_flag(perQuest, "error", "spawn_vehicle_pool_unknown_category",
						"spawn_vehicle step '" .. tostring(step.id) .. "' references unknown vehicle category '" .. tostring(poolCategory) .. "'")
				end
			end
			if type(step.vehiclePool) == "table" then
				for _, xmlFilename in ipairs(step.vehiclePool) do
					if xmlFilename ~= nil and xmlFilename ~= "" and not _mirroredVehiclePathExists(xmlFilename, baseDir) then
						_flag(perQuest, "error", "spawn_vehicle_pool_path_missing",
							"spawn_vehicle step '" .. tostring(step.id) .. "' vehiclePool path is not in the mirrored data: " .. tostring(xmlFilename))
					end
				end
			end
		elseif step ~= nil and (step.type == "refuel_vehicle" or step.type == "repair_vehicle"
			or step.type == "wash_vehicle") then
			-- R16: a wash/repair/refuel step may seed its condition on ANY quest vehicle — a
			-- spawn_vehicle step OR a character-borrowed attachment (attach_vehicle / detach_vehicle /
			-- vehicles_near_place). Only when neither exists is the condition unseedable.
			local hasSeedableVehicle = hasSpawnVehicle
			if not hasSeedableVehicle then
				for _, other in ipairs(steps) do
					if other ~= nil and (other.type == "attach_vehicle" or other.type == "detach_vehicle"
						or other.type == "vehicles_near_place") then
						hasSeedableVehicle = true
						break
					end
				end
			end
			if step.type == "wash_vehicle" then
				if not hasSeedableVehicle then
					_flag(perQuest, "error", "wash_vehicle_no_seedable_vehicle",
						"wash step '" .. tostring(step.id) .. "' has no spawn_vehicle/attach_vehicle/detach_vehicle/vehicles_near_place step to seed the dirt")
				end
			elseif not hasSeedableVehicle then
				-- R18: a borrowed implement (attach_vehicle, e.g. jacob_spreader_workshop) is seeded
				-- through the run's reserved units just like a spawned one, so it is a valid target.
				_flag(perQuest, "error", "condition_step_no_seedable_vehicle",
					"step '" .. tostring(step.id) .. "' (" .. tostring(step.type)
						.. ") has no spawn_vehicle/attach_vehicle step to seed the condition")
			end
			if step.type == "refuel_vehicle" then
				-- A refuel step is only playable when the provisioned vehicle burns a propellant
				-- that a map buying station actually sells. Electric cars (e.g. SKODA Enyaq) on a
				-- map whose stations sell only DIESEL are the regression this gate catches. When
				-- the vehicle or station data cannot be resolved at lint time (non-game environment
				-- without the placeable system / mirrored vehicle XML) the check fails soft as a
				-- warning-free no-op (refuel_unverifiable_vehicle) instead of guessing.
				local provisionStep = _findConditionProvisionStep(steps, index)
				local vehicleFuelTypes = provisionStep ~= nil
					and _resolveProvisionedVehicleFuelFillTypes(provisionStep, options) or nil
				local stationFuelTypes = _resolveStationFuelFillTypeNames()
				if vehicleFuelTypes ~= nil and stationFuelTypes ~= nil then
					local sold = false
					for name in pairs(vehicleFuelTypes) do
						if stationFuelTypes[name] then
							sold = true
							break
						end
					end
					if not sold then
						local wanted, offered = {}, {}
						for name in pairs(vehicleFuelTypes) do
							wanted[#wanted + 1] = name
						end
						for name in pairs(stationFuelTypes) do
							offered[#offered + 1] = name
						end
						table.sort(wanted)
						table.sort(offered)
						-- R24 D1: name the placeable the missing propellant would need, so the next author
						-- does not "fix" this class by reordering the surrounding steps. ELECTRICCHARGE is
						-- only obtainable at a placed charging station, a shop placeable that not every
						-- shipped map configuration preplaces or sells (mapUS/Riverbend Springs preplaces
						-- DIESEL gas stations only and does not list the charging station in its store
						-- list), so such a refuel step is dead for any electric voucher.
						local hint = ""
						if vehicleFuelTypes["electriccharge"] ~= nil
							and stationFuelTypes["electriccharge"] == nil then
							hint = " (electric drive: ELECTRICCHARGE is only filled by a placed charging station,"
								.. " $data/placeables/brandless/chargingStation/chargingStation.xml - preplaced on"
								.. " mapEU/mapAS but not on mapUS; drop the refuel step or provision a diesel vehicle)"
						end
						_flag(perQuest, "error", "refuel_vehicle_unsellable_fill_type",
							"refuel step '" .. tostring(step.id) .. "' provisions a vehicle needing ["
								.. table.concat(wanted, ",") .. "] but the map's buying stations only sell ["
								.. table.concat(offered, ",") .. "]" .. hint)
					end
				end
			end
			if step.type == "repair_vehicle" then
				local usedWorkshopPlace = false
				local hasRealWorkshopTrigger = false
				for _, other in ipairs(steps) do
					if other ~= nil and other.position ~= nil then
						if other.position.placeType == "workshop" then
							usedWorkshopPlace = true
						end
						if other.position.selector == "workshopTrigger" then
							hasRealWorkshopTrigger = true
						end
					end
				end
				if usedWorkshopPlace then
					_flag(perQuest, "error", "repair_workshop_place",
						"repair step '" .. tostring(step.id) .. "' relies on the generic placeType=workshop place instead of the real map repair trigger")
				elseif not hasRealWorkshopTrigger then
					_flag(perQuest, "error", "repair_no_workshop_trigger",
						"repair step '" .. tostring(step.id) .. "' has no real map workshop/repair trigger step")
				end
			end
		elseif step ~= nil and (step.type == "load_bulk" or step.type == "deliver_bulk") then
			-- R14 bulk hauling: the fill type must resolve, the amount must be positive, the step
			-- must point at the right silo selector, a spawn_vehicle step must exist whose vehicle
			-- can carry the fill type, the quest must return the vehicle and source != target.
			local fillTypeKey = _resolveBulkFillTypeKey(step.fillType)
			if fillTypeKey == nil then
				_flag(perQuest, "error", "bulk_fill_type_unresolvable",
					"step '" .. tostring(step.id) .. "' has no resolvable <fillType>")
			end
			local amount = tonumber(step.amount) or tonumber(step.minAmount)
			if amount == nil or amount <= 0 then
				_flag(perQuest, "error", "bulk_amount_invalid",
					"step '" .. tostring(step.id) .. "' (" .. tostring(step.type) .. ") needs a positive <amount> (or <minAmount>) in litres")
			end
			if step.position == nil or step.position.selector == nil then
				_flag(perQuest, "error", "bulk_missing_silo_selector",
					"step '" .. tostring(step.id) .. "' (" .. tostring(step.type) .. ") has no silo <position> selector")
			elseif step.type == "load_bulk" and step.position.selector ~= "siloSource" then
				_flag(perQuest, "error", "bulk_load_not_source_silo",
					"load_bulk step '" .. tostring(step.id) .. "' must use selector 'siloSource'")
			elseif step.type == "deliver_bulk" and step.position.selector ~= "siloTarget"
				and step.position.selector ~= "officialUnloading" then
				_flag(perQuest, "error", "bulk_deliver_not_target_silo",
					"deliver_bulk step '" .. tostring(step.id) .. "' must use selector 'siloTarget' or 'officialUnloading'")
			end
			local provisionStep = _findBulkProvisionStep(steps, index)
			if provisionStep == nil then
				_flag(perQuest, "error", "bulk_no_spawn_vehicle",
					"step '" .. tostring(step.id) .. "' has no spawn_vehicle step (via <vehicleRef> or otherwise) to provide the carrier")
			else
				local supported = _resolveProvisionedVehicleBulkFillTypes(provisionStep, options, steps, index)
				if supported ~= nil and fillTypeKey ~= nil and not supported[fillTypeKey] then
					_flag(perQuest, "error", "bulk_vehicle_cannot_carry_fill_type",
						"step '" .. tostring(step.id) .. "' provisions a vehicle that cannot carry fill type '"
							.. tostring(step.fillType) .. "'")
				end
				-- R15 D1: the amount must physically fit into the carrier's fill unit(s). A borrowed
				-- convoy carries the bulk in its attached trailer, so the capacity is resolved from
				-- the same vehicle XML set as the fill-type check. Unresolvable XML fails soft.
				if amount ~= nil and amount > 0 then
					local capacity = _resolveProvisionedVehicleBulkCapacity(provisionStep, options, steps, index, fillTypeKey)
					if capacity ~= nil and capacity > 0 and amount > capacity then
						_flag(perQuest, "error", "bulk_amount_exceeds_carrier_capacity",
							"step '" .. tostring(step.id) .. "' (" .. tostring(step.type) .. ") requires "
								.. tostring(amount) .. " L but the provisioned carrier holds only "
								.. tostring(capacity) .. " L")
					end
				end
			end
			local hasReturn = false
			for laterIndex = index + 1, #steps do
				local later = steps[laterIndex]
				if later ~= nil and IAQuestLint.VEHICLE_RETURN_STEP_TYPES[tostring(later.type)] then
					hasReturn = true
					break
				end
			end
			if not hasReturn then
				_flag(perQuest, "error", "bulk_no_return_step",
					"step '" .. tostring(step.id) .. "' has no later park_vehicle/deliver_vehicle return step")
			end
			if step.type == "deliver_bulk" then
				-- source != target: same selector family + index/character/siloOwner/fillType would
				-- resolve to the SAME silo placeable. An officialUnloading target is a different
				-- economy family and is never the same silo as a siloSource load.
				local function bulkSiloKey(pos)
					if pos == nil or pos.selector == nil then
						return nil
					end
					return table.concat({
						tostring(pos.selector),
						tostring(tonumber(pos.index) or 1),
						tostring(pos.character or ""),
						tostring(pos.siloOwner or ""),
						tostring(pos.fillType or ""),
					}, "|")
				end
				local targetKey = bulkSiloKey(step.position)
				for prevIndex = index - 1, 1, -1 do
					local prev = steps[prevIndex]
					if prev ~= nil and prev.type == "load_bulk" then
						if targetKey ~= nil and bulkSiloKey(prev.position) == targetKey then
							_flag(perQuest, "error", "bulk_source_equals_target",
								"deliver_bulk step '" .. tostring(step.id) .. "' targets the same silo as load_bulk step '"
									.. tostring(prev.id) .. "' (same selector/index/character/siloOwner/fillType)")
						end
						break
					end
				end
			end
		elseif step ~= nil and step.position ~= nil
			and (step.position.selector == "officialUnloading"
				or step.position.selector == "manureBuyingStation"
				or step.position.selector == "characterFrontDoor"
				or step.position.selector == "vehicleDealer"
				or step.position.selector == "workshopIcon"
				or step.position.selector == "siloSource"
				or step.position.selector == "siloTarget") then
			-- R16 economy-place selectors: authoring invariants the runtime resolver relies on.
			local selector = step.position.selector
			if selector == "officialUnloading" then
				if step.position.fillType == nil or step.position.fillType == "" then
					_flag(perQuest, "error", "economy_official_unloading_missing_fill_type",
						"officialUnloading step '" .. tostring(step.id) .. "' has no <fillType>")
				end
			elseif selector == "manureBuyingStation" then
				-- Nothing to lint: runtime resolves the real map placeable and fails clearly when absent.
			elseif selector == "characterFrontDoor" then
				-- The resolver falls back to the quest giver; no authoring requirement beyond that.
			elseif selector == "vehicleDealer" or selector == "workshopIcon" then
				-- Nothing to lint: runtime resolves the real dealer/workshop economy place.
			end
			-- silo owner scope: the target must name a resolvable owner, never an arbitrary index
			-- over every silo on the map. `grainDealer` / `contractor` / numeric character id are
			-- the supported scopes; anything else is a typo that would silently resolve to nil.
			if (selector == "siloSource" or selector == "siloTarget")
				and step.position.siloOwner ~= nil and step.position.siloOwner ~= "" then
				local scope = string.lower(tostring(step.position.siloOwner))
				local numericOk = tonumber(step.position.siloOwner) ~= nil
				if not numericOk and scope ~= "graindealer" and scope ~= "contractor" then
					_flag(perQuest, "error", "bulk_silo_owner_scope_unresolvable",
						"silo step '" .. tostring(step.id) .. "' uses unknown siloOwner '" .. tostring(step.position.siloOwner) .. "' (grainDealer, contractor or a numeric character id)")
				end
			end
		elseif step ~= nil and step.type == "check" then
			-- A check/inspect step must carry a real hold duration so it cannot complete on arrival.
			local duration = tonumber(step.checkDurationSeconds)
			if duration == nil or duration <= 0 then
				_flag(perQuest, "error", "check_step_missing_duration",
					"check step '" .. tostring(step.id) .. "' has no positive <checkDurationSeconds>")
			end
			if step.position == nil or step.position.selector == nil then
				_flag(perQuest, "error", "check_step_missing_position",
					"check step '" .. tostring(step.id) .. "' has no <position> selector")
			end
		elseif step ~= nil and step.type == "deliver_to_trash" then
			-- The drop-off must be a provisioned trash container (spawn_placeable) and the carried
			-- object must be a provisioned item (spawn_item or a dismantle_world_object prop).
			local containerRef = step.placeableStepRef or step.placeableRef or step.containerStepRef
			if containerRef == nil or containerRef == "" then
				-- Fall back to the quest's only spawn_placeable step; otherwise it is an error.
				local onlyPlaceable = nil
				for _, other in ipairs(steps) do
					if other ~= nil and other.type == "spawn_placeable" then
						if onlyPlaceable == nil then
							onlyPlaceable = other.id
						else
							onlyPlaceable = false
						end
					end
				end
				if type(onlyPlaceable) == "string" then
					step.placeableStepRef = onlyPlaceable
				else
					_flag(perQuest, "error", "deliver_to_trash_no_container",
						"deliver_to_trash step '" .. tostring(step.id) .. "' has no <placeableStepRef> and no unambiguous spawn_placeable step")
				end
			end
			if step.itemStepRef == nil or step.itemStepRef == "" then
				_flag(perQuest, "error", "deliver_to_trash_no_item_ref",
					"deliver_to_trash step '" .. tostring(step.id) .. "' has no <itemStepRef> pointing at the dismantle/spawn_item step")
			end
		elseif step ~= nil and step.type == "meet_character" then
			if step.meetMode == "npc_current" then
				_flag(perQuest, "error", "meet_npc_current",
					"meet step '" .. tostring(step.id) .. "' uses meetMode=npc_current (NPC presence is not guaranteed)")
			end
		elseif step ~= nil and step.type == "wait" then
			local hasFollowUpAction = false
			for laterIndex = index + 1, #steps do
				local later = steps[laterIndex]
				if later ~= nil and IAQuestLint.WAIT_FOLLOWUP_STEP_TYPES[tostring(later.type)] then
					hasFollowUpAction = true
					break
				end
			end
			if not hasFollowUpAction then
				_flag(perQuest, "error", "wait_without_followup_action",
					"wait step '" .. tostring(step.id) .. "' is followed only by calls/waits and can complete with no player action")
			end
		end
	end

	-- Conversation budget: every folder + embedded block + unresolved step ref counts. 3 is the
	-- normal budget (offer + one in-person or phone conversation + completion) and yields no flag;
	-- only 4 or more distinct sources is a violation. A multi-character quest (meet/phone steps
	-- naming different <character> ids) gets the documented 8-source budget instead, because R17
	-- gives every character interaction its own folder (call_emma / meet_emma / verdict_brian, …)
	-- rather than one shared script (see CONVERSATION_MULTI_CHARACTER_ERROR_THRESHOLD).
	local conversationCount = _countConversations(def, steps, baseDir)
	local conversationThreshold = IAQuestLint.CONVERSATION_ERROR_THRESHOLD
	if _isMultiCharacterQuest(def, steps) then
		conversationThreshold = IAQuestLint.CONVERSATION_MULTI_CHARACTER_ERROR_THRESHOLD
	elseif _isMultiMeetSocialQuest(def, steps) then
		conversationThreshold = IAQuestLint.CONVERSATION_MULTI_MEET_ERROR_THRESHOLD
	end
	if conversationCount >= conversationThreshold then
		_flag(perQuest, "error", "conversation_count_error",
			"quest uses " .. tostring(conversationCount) .. " conversations (max " .. tostring(conversationThreshold - 1) .. ")")
	end
	if _hasInformationOnlyMeetChain(def, steps) then
		_flag(perQuest, "warning", "redundant_meet_chain",
			"goto_meet + meet_character only transfer information; drop one of them")
	end
end

--- Classify one audited quest (disabled wins, blocked asset categories force disable).
local function _classifyAudit(perQuest)
	if perQuest.disabled then
		perQuest.status = "disable"
		return
	end
	for _, flag in ipairs(perQuest.flags) do
		-- Only categories the asset catalogue marks BLOCKED force a disable. A blocked *asset*
		-- (e.g. missing basketball.i3d) is a fix: the catalogue names a verified replacement.
		if string.sub(flag, 1, 16) == "blocked_category" then
			perQuest.status = "disable"
			return
		end
	end
	if perQuest.errors > 0 or perQuest.warnings > 0 then
		perQuest.status = "fix"
	else
		perQuest.status = "ok"
	end
end

--- Documented disabled backlog (mirrors IAQuestManager:getDisabledQuests()).
function IAQuestLint.getDisabledQuests(definitions)
	local disabled = {}
	for _, def in ipairs(definitions or {}) do
		if def ~= nil and def.disabled == true then
			table.insert(disabled, {
				id = def.id,
				character = def.character,
				reason = def.disabledReason or "(no <disabledReason> set)",
			})
		end
	end
	table.sort(disabled, function(a, b)
		return tostring(a.id) < tostring(b.id)
	end)
	return disabled
end

--- Load the giver fleet types from the bundled scenario XML (read-only):
--- { [characterId] = { ["tractor"] = true, ["car"] = true, ... } }. `tractor large` also
--- registers `tractor`, so a quest selector matches the base type. Returns nil when the
--- scenario file or the XML API is unavailable (unit tests without a game install).
function IAQuestLint.loadCharacterVehicleTypes(modDir)
	if fileExists == nil or loadXMLFile == nil then
		return nil
	end
	local path = IAQuestLint.resolvePath(modDir, "default_scenarios/fields_of_stories_scenario.xml")
	if path == nil or not fileExists(path) then
		return nil
	end
	local xml = loadXMLFile("FosQuestAuditFleet", path)
	if xml == nil or xml == 0 then
		return nil
	end
	local fleet = {}
	local neighbourIndex = 0
	while true do
		local nbKey = "scenario.neighbours.neighbour(" .. neighbourIndex .. ")"
		local characterId = getXMLString(xml, nbKey .. "#id", nil)
		if characterId == nil then
			break
		end
		local types = {}
		local vehicleIndex = 0
		while true do
			local vehKey = nbKey .. ".vehicle(" .. vehicleIndex .. ")"
			local vehicleType = getXMLString(xml, vehKey .. "#type", nil)
			if vehicleType == nil then
				break
			end
			local lowered = _lower(vehicleType)
			types[lowered] = true
			local base = string.match(lowered, "^([^ ]+)")
			if base ~= nil then
				types[base] = true
			end
			vehicleIndex = vehicleIndex + 1
		end
		fleet[tostring(characterId)] = types
		neighbourIndex = neighbourIndex + 1
	end
	delete(xml)
	return fleet
end

--- Load the giver fleet attachment categories from the bundled scenario XML (read-only):
--- { [characterId] = { ["sprayer"] = true, ["cultivator"] = true, ... } }. Used by the audit to
--- verify that a `vehicleSource=character` step naming an <attachmentCategory> actually exists in
--- the giver's fleet (implements/sprayers/trailers/headers). Returns nil when unavailable.
function IAQuestLint.loadCharacterVehicleCategories(modDir)
	if fileExists == nil or loadXMLFile == nil then
		return nil
	end
	local path = IAQuestLint.resolvePath(modDir, "default_scenarios/fields_of_stories_scenario.xml")
	if path == nil or not fileExists(path) then
		return nil
	end
	local xml = loadXMLFile("FosQuestAuditFleetCatMap", path)
	if xml == nil or xml == 0 then
		return nil
	end
	local fleet = {}
	local neighbourIndex = 0
	while true do
		local nbKey = "scenario.neighbours.neighbour(" .. neighbourIndex .. ")"
		local characterId = getXMLString(xml, nbKey .. "#id", nil)
		if characterId == nil then
			break
		end
		local cats = {}
		local vehicleIndex = 0
		while true do
			local vehKey = nbKey .. ".vehicle(" .. vehicleIndex .. ")"
			local vehicleType = getXMLString(xml, vehKey .. "#type", nil)
			if vehicleType == nil then
				break
			end
			local category = getXMLString(xml, vehKey .. "#category", nil)
			if category ~= nil and category ~= "" then
				cats[_lower(category)] = true
			end
			cats[_lower(vehicleType)] = true
			vehicleIndex = vehicleIndex + 1
		end
		fleet[tostring(characterId)] = cats
		neighbourIndex = neighbourIndex + 1
	end
	delete(xml)
	return fleet
end

--- Load the giver fleet vehicle xmlFilenames from the bundled scenario XML (read-only):
--- { [characterId] = { ["car"] = "data/vehicles/...", ["tractor"] = "...", ... } }. `tractor large`
--- also registers its filename under the base `tractor`, matching how findNeighbourVehicle picks the
--- first matching fleet unit. Returns nil when the scenario file or the XML API is unavailable.
function IAQuestLint.loadCharacterVehicleFilenames(modDir)
		if fileExists == nil or loadXMLFile == nil then
			return nil
		end
		local path = IAQuestLint.resolvePath(modDir, "default_scenarios/fields_of_stories_scenario.xml")
		if path == nil or not fileExists(path) then
			return nil
		end
		local xml = loadXMLFile("FosQuestAuditFleetFiles", path)
		if xml == nil or xml == 0 then
			return nil
		end
		local fleet = {}
		local neighbourIndex = 0
		while true do
			local nbKey = "scenario.neighbours.neighbour(" .. neighbourIndex .. ")"
			local characterId = getXMLString(xml, nbKey .. "#id", nil)
			if characterId == nil then
				break
			end
			local byType = {}
			local vehicleIndex = 0
			while true do
				local vehKey = nbKey .. ".vehicle(" .. vehicleIndex .. ")"
				local vehicleType = getXMLString(xml, vehKey .. "#type", nil)
				if vehicleType == nil then
					break
				end
				local xmlFilename = getXMLString(xml, vehKey .. "#xmlFilename", nil)
				local lowered = _lower(vehicleType)
				if byType[lowered] == nil and xmlFilename ~= nil and xmlFilename ~= "" then
					byType[lowered] = xmlFilename
				end
				local base = string.match(lowered, "^([^ ]+)")
				if base ~= nil and byType[base] == nil and xmlFilename ~= nil and xmlFilename ~= "" then
					byType[base] = xmlFilename
				end
				vehicleIndex = vehicleIndex + 1
			end
			fleet[tostring(characterId)] = byType
			neighbourIndex = neighbourIndex + 1
		end
		delete(xml)
		return fleet
end

--- Load the giver fleet vehicle xmlFilenames indexed by the scenario's `category` attribute (used by
--- attach_vehicle steps), additionally mirroring the `type`/base-type indexing so one map serves both
--- lookups: { [characterId] = { ["Trailer Semi"] = "...", ["tractor"] = "...", ... } }.
--- Returns nil when the scenario file or the XML API is unavailable.
function IAQuestLint.loadCharacterVehicleFilenamesByCategory(modDir)
	if fileExists == nil or loadXMLFile == nil then
		return nil
	end
	local path = IAQuestLint.resolvePath(modDir, "default_scenarios/fields_of_stories_scenario.xml")
	if path == nil or not fileExists(path) then
		return nil
	end
	local xml = loadXMLFile("FosQuestAuditFleetCat", path)
	if xml == nil or xml == 0 then
		return nil
	end
	local fleet = {}
	local neighbourIndex = 0
	while true do
		local nbKey = "scenario.neighbours.neighbour(" .. neighbourIndex .. ")"
		local characterId = getXMLString(xml, nbKey .. "#id", nil)
		if characterId == nil then
			break
		end
		local byKey = {}
		local vehicleIndex = 0
		while true do
			local vehKey = nbKey .. ".vehicle(" .. vehicleIndex .. ")"
			local vehicleType = getXMLString(xml, vehKey .. "#type", nil)
			if vehicleType == nil then
				break
			end
			local xmlFilename = getXMLString(xml, vehKey .. "#xmlFilename", nil)
			local category = getXMLString(xml, vehKey .. "#category", nil)
			if xmlFilename ~= nil and xmlFilename ~= "" then
				if category ~= nil and category ~= "" and byKey[_lower(category)] == nil then
					byKey[_lower(category)] = xmlFilename
				end
				local lowered = _lower(vehicleType)
				if byKey[lowered] == nil then
					byKey[lowered] = xmlFilename
				end
				local base = string.match(lowered, "^([^ ]+)")
				if base ~= nil and byKey[base] == nil then
					byKey[base] = xmlFilename
				end
			end
			vehicleIndex = vehicleIndex + 1
		end
		fleet[tostring(characterId)] = byKey
		neighbourIndex = neighbourIndex + 1
	end
	delete(xml)
	return fleet
end

--- Verify every built-in random-vehicle-pool path exists in the mirrored base-game data.
-- @param string|nil modDir
-- @return table list of missing category/path pairs (empty when everything is present)
function IAQuestLint.validateBuiltInVehiclePool(modDir)
	local missing = {}
	if IAQuestVehicleProvisioning == nil or type(IAQuestVehicleProvisioning.VEHICLE_POOL) ~= "table" then
		return missing
	end
	if fileExists == nil then
		return missing -- non-game environment cannot verify
	end
	for category, entries in pairs(IAQuestVehicleProvisioning.VEHICLE_POOL) do
		if type(entries) == "table" then
			for _, xmlFilename in ipairs(entries) do
				if xmlFilename ~= nil and xmlFilename ~= "" and not _mirroredVehiclePathExists(xmlFilename, modDir) then
					table.insert(missing, { category = category, path = xmlFilename })
				end
			end
		end
	end
	return missing
end

--- Load every registered quest definition (or accept a caller-provided list).
local function _collectAuditDefinitions(definitions, modDir)
	if definitions ~= nil then
		return definitions
	end
	local loaded = {}
	local files = IAQuestLint.getQuestDefinitionFiles()
	for _, relPath in ipairs(files) do
		local path = IAQuestLint.resolvePath(modDir, relPath)
		if path ~= nil and (fileExists == nil or fileExists(path)) and IAXMLHelper ~= nil
			and type(IAXMLHelper.loadQuestsFromXML) == "function" then
			for _, def in ipairs(IAXMLHelper.loadQuestsFromXML(path)) do
				table.insert(loaded, def)
			end
		end
	end
	return loaded
end

--- Run the production audit over every parsed quest definition.
--- @param table|nil definitions list of IAQuestDefinition (nil = load all registered files)
--- @param table|nil options { modDir }
--- @return table { errors, warnings, questsChecked, perQuest, disabled }
function IAQuestLint.runProductionAudit(definitions, options)
	local opts = options or {}
	local modDir = opts.modDir
	if modDir == nil and IANeighbours ~= nil then
		modDir = IANeighbours.dir
	end
	local defs = _collectAuditDefinitions(definitions, modDir)
	local characterVehicles = opts.characterVehicles
	if characterVehicles == nil and opts.useScenarioFleet ~= false then
		characterVehicles = IAQuestLint.loadCharacterVehicleTypes(modDir)
	end
	local characterVehicleFilenames = opts.characterVehicleFilenames
	if characterVehicleFilenames == nil and opts.useScenarioFleet ~= false then
		characterVehicleFilenames = IAQuestLint.loadCharacterVehicleFilenames(modDir)
	end
	local characterVehicleFilenamesByCategory = opts.characterVehicleFilenamesByCategory
	if characterVehicleFilenamesByCategory == nil and opts.useScenarioFleet ~= false then
		characterVehicleFilenamesByCategory = IAQuestLint.loadCharacterVehicleFilenamesByCategory(modDir)
	end
	local characterVehicleCategories = opts.characterVehicleCategories
	if characterVehicleCategories == nil and opts.useScenarioFleet ~= false then
		characterVehicleCategories = IAQuestLint.loadCharacterVehicleCategories(modDir)
	end

	local result = {
		errors = 0,
		warnings = 0,
		questsChecked = 0,
		perQuest = {},
		disabled = {},
	}

	-- R16: the built-in random vehicle pool itself must reference only mirrored, existing assets.
	result.vehiclePoolInvalid = IAQuestLint.validateBuiltInVehiclePool(modDir)
	for _, invalid in ipairs(result.vehiclePoolInvalid) do
		result.errors = result.errors + 1
		IAprintDebug("IAQuestLint.runProductionAudit",
			"vehicle pool category '" .. tostring(invalid.category) .. "' references missing path " .. tostring(invalid.path))
	end

	for _, def in ipairs(defs) do
		if def ~= nil and def.id ~= nil then
			result.questsChecked = result.questsChecked + 1
			local key = tostring(def.id)
			local entry = result.perQuest[key] or {
				id = def.id,
				character = def.character,
				disabled = def.disabled == true,
				disabledReason = def.disabledReason,
				errors = 0,
				warnings = 0,
				flags = {},
			}
			result.perQuest[key] = entry
			IAQuestLint.auditProductionDefinition(def, key, entry, {
				modDir = modDir,
				characterVehicles = characterVehicles,
				characterVehicleFilenames = characterVehicleFilenames,
				characterVehicleFilenamesByCategory = characterVehicleFilenamesByCategory,
				characterVehicleCategories = characterVehicleCategories,
			})
			_classifyAudit(entry)
			result.errors = result.errors + entry.errors
			result.warnings = result.warnings + entry.warnings
			if entry.disabled then
				table.insert(result.disabled, {
					id = def.id,
					character = def.character,
					reason = def.disabledReason,
				})
			end
		end
	end

	return result
end

return IAQuestLint
