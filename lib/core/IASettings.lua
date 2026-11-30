--
-- FS25 - InteractiveNeighbours - Mod Settings
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
--
-- Single-file mod settings: persistence, savegame state, gameplay helpers and
-- the in-game General Settings page UI. Fieldwork-contract and quest-offer
-- inbound calls have independent per-day budgets.
--
-- Player setting: modSettings/FS25_FIELDS_OF_STORIES/settings.xml
-- Savegame state: IANeighbours_outbound.xml (daily counter + day key)
--

IASettings = {}

IASettings.SETTINGS_FILE_NAME = "settings.xml"

-- 1-based UI option index → cap; -1 means "unlimited" (no cap).
IASettings.INBOUND_CALLS_PER_DAY_CAPS = { 0, 1, 2, 3, 4, -1 }
IASettings.INBOUND_CALLS_PER_DAY_LABELS = {
	"ia_settings_contractCallsPerDay_none",
	"ia_settings_contractCallsPerDay_1",
	"ia_settings_contractCallsPerDay_2",
	"ia_settings_contractCallsPerDay_3",
	"ia_settings_contractCallsPerDay_4",
	"ia_settings_contractCallsPerDay_unlimited",
}
IASettings.FIELDWORK_CALLS_PER_DAY_DEFAULT_INDEX = 4  -- "3 per day"
IASettings.QUEST_CALLS_PER_DAY_DEFAULT_INDEX = 4      -- "3 per day"
-- Compatibility aliases for older integrations. New gameplay code uses the category-specific APIs.
IASettings.CONTRACT_CALLS_PER_DAY_CAPS = IASettings.INBOUND_CALLS_PER_DAY_CAPS
IASettings.CONTRACT_CALLS_PER_DAY_LABELS = IASettings.INBOUND_CALLS_PER_DAY_LABELS
IASettings.CONTRACT_CALLS_PER_DAY_DEFAULT_INDEX = IASettings.FIELDWORK_CALLS_PER_DAY_DEFAULT_INDEX

IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_CAPS  = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, -1 }
IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_LABELS = {
	"ia_settings_maxParallelAutoDriveDrives_disabled",
	"ia_settings_maxParallelAutoDriveDrives_1",
	"ia_settings_maxParallelAutoDriveDrives_2",
	"ia_settings_maxParallelAutoDriveDrives_3",
	"ia_settings_maxParallelAutoDriveDrives_4",
	"ia_settings_maxParallelAutoDriveDrives_5",
	"ia_settings_maxParallelAutoDriveDrives_6",
	"ia_settings_maxParallelAutoDriveDrives_7",
	"ia_settings_maxParallelAutoDriveDrives_8",
	"ia_settings_maxParallelAutoDriveDrives_9",
	"ia_settings_maxParallelAutoDriveDrives_10",
	"ia_settings_maxParallelAutoDriveDrives_unlimited",
}
IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_DEFAULT_INDEX = 1  -- Disabled

IASettings.MISSION_OFFER_MODE_VALUES = { "classic", "realistic" }
IASettings.MISSION_OFFER_MODE_LABELS = {
	"ia_settings_missionOfferMode_classic",
	"ia_settings_missionOfferMode_realistic",
}
IASettings.MISSION_OFFER_MODE_DEFAULT_INDEX = 2   -- realistic

IASettings.CONTRACT_MAX_FIELDS_PER_NEIGHBOUR_CAPS = { 1, 2, 3, 4, 5, -1 }
IASettings.CONTRACT_MAX_FIELDS_PER_NEIGHBOUR_LABELS = {
	"ia_settings_contractMaxFieldsPerNeighbour_1",
	"ia_settings_contractMaxFieldsPerNeighbour_2",
	"ia_settings_contractMaxFieldsPerNeighbour_3",
	"ia_settings_contractMaxFieldsPerNeighbour_4",
	"ia_settings_contractMaxFieldsPerNeighbour_5",
	"ia_settings_contractMaxFieldsPerNeighbour_unlimited",
}
IASettings.CONTRACT_MAX_FIELDS_PER_NEIGHBOUR_DEFAULT_INDEX = 3  -- "3"

IASettings.FIELDWORK_COMPLETION_THRESHOLD_VALUES = { 60, 65, 70, 75, 80, 85, 90, 95, 100 }
IASettings.FIELDWORK_COMPLETION_THRESHOLD_LABELS = {
	"ia_settings_fieldworkCompletionThreshold_60",
	"ia_settings_fieldworkCompletionThreshold_65",
	"ia_settings_fieldworkCompletionThreshold_70",
	"ia_settings_fieldworkCompletionThreshold_75",
	"ia_settings_fieldworkCompletionThreshold_80",
	"ia_settings_fieldworkCompletionThreshold_85",
	"ia_settings_fieldworkCompletionThreshold_90",
	"ia_settings_fieldworkCompletionThreshold_95",
	"ia_settings_fieldworkCompletionThreshold_100",
}
IASettings.FIELDWORK_COMPLETION_THRESHOLD_DEFAULT_INDEX = 7  -- "90%"

-- 1-based UI option index (1..10) → voice volume multiplier 0.1..1.0. Default 100 %.
IASettings.VOICE_VOLUME_VALUES = { 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0 }
IASettings.VOICE_VOLUME_LABELS = {
	"ia_settings_voiceVolume_10",
	"ia_settings_voiceVolume_20",
	"ia_settings_voiceVolume_30",
	"ia_settings_voiceVolume_40",
	"ia_settings_voiceVolume_50",
	"ia_settings_voiceVolume_60",
	"ia_settings_voiceVolume_70",
	"ia_settings_voiceVolume_80",
	"ia_settings_voiceVolume_90",
	"ia_settings_voiceVolume_100",
}
IASettings.VOICE_VOLUME_DEFAULT_INDEX = 10  -- 100 %

IASettings.fieldworkCallsPerDayIndex = IASettings.FIELDWORK_CALLS_PER_DAY_DEFAULT_INDEX
IASettings.questCallsPerDayIndex = IASettings.QUEST_CALLS_PER_DAY_DEFAULT_INDEX
IASettings.contractCallsPerDayIndex = IASettings.fieldworkCallsPerDayIndex
IASettings.maxParallelAutoDriveDrivesIndex = IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_DEFAULT_INDEX
IASettings.missionOfferModeIndex = IASettings.MISSION_OFFER_MODE_DEFAULT_INDEX
IASettings.contractMaxFieldsPerNeighbourIndex = IASettings.CONTRACT_MAX_FIELDS_PER_NEIGHBOUR_DEFAULT_INDEX
IASettings.fieldworkCompletionThresholdIndex = IASettings.FIELDWORK_COMPLETION_THRESHOLD_DEFAULT_INDEX
IASettings.voiceVolumeIndex = IASettings.VOICE_VOLUME_DEFAULT_INDEX
IASettings._initialized = false
IASettings._uiRegistered = false

-- In-memory category counters; reset together when the in-game calendar day rolls over.
IASettings._inboundCallsDayKey = nil
IASettings._fieldworkCallsDayCount = 0
IASettings._questCallsDayCount = 0
-- Legacy fields are maintained as mirrors for older diagnostics/savegame integrations.
IASettings._contractCallsDayKey = nil
IASettings._contractCallsDayCount = 0

local function clampIndex(v, caps, defaultIndex)
	local n = #caps
	v = tonumber(v) or defaultIndex
	if v < 1 or v > n then
		v = defaultIndex
	end
	return math.floor(v)
end

local function clampModeIndex(v)
	local n = #IASettings.MISSION_OFFER_MODE_VALUES
	v = tonumber(v) or IASettings.MISSION_OFFER_MODE_DEFAULT_INDEX
	if v < 1 or v > n then
		v = IASettings.MISSION_OFFER_MODE_DEFAULT_INDEX
	end
	return math.floor(v)
end

local function clampMaxFieldsIndex(v)
	local n = #IASettings.CONTRACT_MAX_FIELDS_PER_NEIGHBOUR_CAPS
	v = tonumber(v) or IASettings.CONTRACT_MAX_FIELDS_PER_NEIGHBOUR_DEFAULT_INDEX
	if v < 1 or v > n then
		v = IASettings.CONTRACT_MAX_FIELDS_PER_NEIGHBOUR_DEFAULT_INDEX
	end
	return math.floor(v)
end

local function clampFieldworkCompletionThresholdIndex(v)
	local n = #IASettings.FIELDWORK_COMPLETION_THRESHOLD_VALUES
	v = tonumber(v) or IASettings.FIELDWORK_COMPLETION_THRESHOLD_DEFAULT_INDEX
	if v < 1 or v > n then
		v = IASettings.FIELDWORK_COMPLETION_THRESHOLD_DEFAULT_INDEX
	end
	return math.floor(v)
end

local function clampVoiceVolumeIndex(v)
	local n = #IASettings.VOICE_VOLUME_VALUES
	v = tonumber(v) or IASettings.VOICE_VOLUME_DEFAULT_INDEX
	if v < 1 or v > n then
		v = IASettings.VOICE_VOLUME_DEFAULT_INDEX
	end
	return math.floor(v)
end

local function getCurrentDayKey()
	if g_currentMission == nil or type(getEnvironmentYearMonthDayInPeriod) ~= "function" then
		return nil
	end
	local y, m, d = getEnvironmentYearMonthDayInPeriod()
	if y == nil or m == nil or d == nil then
		return nil
	end
	return tostring(y) .. "_" .. tostring(m) .. "_" .. tostring(d)
end

local function refreshDayCounter()
	local key = getCurrentDayKey()
	if key == nil then
		return
	end
	if IASettings._inboundCallsDayKey ~= key then
		IASettings._inboundCallsDayKey = key
		IASettings._fieldworkCallsDayCount = 0
		IASettings._questCallsDayCount = 0
	end
	IASettings._contractCallsDayKey = IASettings._inboundCallsDayKey
	IASettings._contractCallsDayCount = IASettings._fieldworkCallsDayCount
end

-- ============================================================================
-- Gameplay API (consumed by IAGameLoopHelper)
-- ============================================================================

--- @return number cap (0..N) or -1 for unlimited.
function IASettings.getFieldworkCallsPerDayCap()
	return IASettings.INBOUND_CALLS_PER_DAY_CAPS[clampIndex(
		IASettings.fieldworkCallsPerDayIndex, IASettings.INBOUND_CALLS_PER_DAY_CAPS,
		IASettings.FIELDWORK_CALLS_PER_DAY_DEFAULT_INDEX)]
end

function IASettings.getQuestCallsPerDayCap()
	return IASettings.INBOUND_CALLS_PER_DAY_CAPS[clampIndex(
		IASettings.questCallsPerDayIndex, IASettings.INBOUND_CALLS_PER_DAY_CAPS,
		IASettings.QUEST_CALLS_PER_DAY_DEFAULT_INDEX)]
end

-- Deprecated compatibility accessor: "contract" means fieldwork calls only.
function IASettings.getContractCallsPerDayCap()
	return IASettings.getFieldworkCallsPerDayCap()
end

function IASettings.getMaxParallelAutoDriveDrivesCap()
	local index = clampIndex(
		IASettings.maxParallelAutoDriveDrivesIndex,
		IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_CAPS,
		IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_DEFAULT_INDEX)
	return IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_CAPS[index]
end

function IASettings.isAutoDriveDrivesDisabled()
	return IASettings.getMaxParallelAutoDriveDrivesCap() == 0
end

function IASettings.isAutoDriveDrivesUnlimited()
	return IASettings.getMaxParallelAutoDriveDrivesCap() == -1
end

function IASettings.isMissionOfferModeClassic()
	return IASettings.MISSION_OFFER_MODE_VALUES[clampModeIndex(IASettings.missionOfferModeIndex)] == "classic"
end

function IASettings.getMissionOfferMode()
	return IASettings.MISSION_OFFER_MODE_VALUES[clampModeIndex(IASettings.missionOfferModeIndex)]
end

--- @return number cap (1..N) or -1 for unlimited.
function IASettings.getContractMaxFieldsPerNeighbour()
	return IASettings.CONTRACT_MAX_FIELDS_PER_NEIGHBOUR_CAPS[clampMaxFieldsIndex(IASettings.contractMaxFieldsPerNeighbourIndex)]
end

--- @return number fieldwork completion threshold percentage (60-100).
function IASettings.getFieldworkCompletionThreshold()
	return IASettings.FIELDWORK_COMPLETION_THRESHOLD_VALUES[clampFieldworkCompletionThresholdIndex(IASettings.fieldworkCompletionThresholdIndex)]
end

--- @return number voice volume multiplier (0.1..1.0); default 1.0 (100 %).
function IASettings.getVoiceVolume()
	return IASettings.VOICE_VOLUME_VALUES[clampVoiceVolumeIndex(IASettings.voiceVolumeIndex)]
end

local function canTriggerCategoryCallNow(count, cap)
	if cap < 0 then return true end
	if cap == 0 then return false end
	return (tonumber(count) or 0) < cap
end

--- @param intent string|nil "contract_offer" or "quest_offer"; nil reports whether either has room.
function IASettings.canTriggerPlayerCallNow(intent)
	refreshDayCounter()
	if intent == "quest_offer" then
		return canTriggerCategoryCallNow(IASettings._questCallsDayCount, IASettings.getQuestCallsPerDayCap())
	elseif intent == "contract_offer" then
		return canTriggerCategoryCallNow(IASettings._fieldworkCallsDayCount, IASettings.getFieldworkCallsPerDayCap())
	end
	return IASettings.canTriggerPlayerCallNow("contract_offer")
		or IASettings.canTriggerPlayerCallNow("quest_offer")
end

--- Call after an inbound ring is actually shown. The scheduler always supplies its category.
function IASettings.recordPlayerCallTriggered(intent)
	refreshDayCounter()
	if intent == "quest_offer" then
		IASettings._questCallsDayCount = (IASettings._questCallsDayCount or 0) + 1
	else
		IASettings._fieldworkCallsDayCount = (IASettings._fieldworkCallsDayCount or 0) + 1
	end
	IASettings._contractCallsDayCount = IASettings._fieldworkCallsDayCount
end

function IASettings.canTriggerFieldworkCallNow()
	return IASettings.canTriggerPlayerCallNow("contract_offer")
end

function IASettings.canTriggerQuestCallNow()
	return IASettings.canTriggerPlayerCallNow("quest_offer")
end

--- @return boolean true if a fieldwork contract ring is still allowed today.
function IASettings.canTriggerContractCallNow()
	return IASettings.canTriggerFieldworkCallNow()
end

--- Call after a fieldwork contract ring was actually shown to the player.
function IASettings.recordContractCallTriggered()
	IASettings.recordPlayerCallTriggered("contract_offer")
end

function IASettings.recordFieldworkCallTriggered()
	IASettings.recordPlayerCallTriggered("contract_offer")
end

function IASettings.recordQuestCallTriggered()
	IASettings.recordPlayerCallTriggered("quest_offer")
end

-- ============================================================================
-- Persistence (modSettings/FS25_FIELDS_OF_STORIES/settings.xml)
-- ============================================================================

local function settingsFilePath()
	local dir = (g_modSettingsDirectory or "") .. "FS25_FIELDS_OF_STORIES/"
	if folderExists ~= nil and not folderExists(dir) and createFolder ~= nil then
		createFolder(dir)
	end
	return dir .. IASettings.SETTINGS_FILE_NAME
end

function IASettings.load()
	local path = settingsFilePath()
	if fileExists ~= nil and fileExists(path) then
		local xml = loadXMLFile("IASettings", path)
		if xml ~= nil and xml ~= 0 then
			local fieldworkIdx = getXMLInt(xml, "IASettings.fieldworkCallsPerDay#index")
			local questIdx = getXMLInt(xml, "IASettings.questCallsPerDay#index")
			local legacyIdx = getXMLInt(xml, "IASettings.contractCallsPerDay#index")
			if fieldworkIdx ~= nil then
				IASettings.fieldworkCallsPerDayIndex = clampIndex(fieldworkIdx,
					IASettings.INBOUND_CALLS_PER_DAY_CAPS, IASettings.FIELDWORK_CALLS_PER_DAY_DEFAULT_INDEX)
			elseif legacyIdx ~= nil then
				-- A legacy preference represented one shared cap; seed both new controls from it.
				IASettings.fieldworkCallsPerDayIndex = clampIndex(legacyIdx,
					IASettings.INBOUND_CALLS_PER_DAY_CAPS, IASettings.FIELDWORK_CALLS_PER_DAY_DEFAULT_INDEX)
			end
			if questIdx ~= nil then
				IASettings.questCallsPerDayIndex = clampIndex(questIdx,
					IASettings.INBOUND_CALLS_PER_DAY_CAPS, IASettings.QUEST_CALLS_PER_DAY_DEFAULT_INDEX)
			elseif legacyIdx ~= nil then
				IASettings.questCallsPerDayIndex = clampIndex(legacyIdx,
					IASettings.INBOUND_CALLS_PER_DAY_CAPS, IASettings.QUEST_CALLS_PER_DAY_DEFAULT_INDEX)
			end
			IASettings.contractCallsPerDayIndex = IASettings.fieldworkCallsPerDayIndex
			local adIdx = getXMLInt(xml, "IASettings.maxParallelAutoDriveDrives#index")
			if adIdx ~= nil then
				IASettings.maxParallelAutoDriveDrivesIndex = clampIndex(adIdx, IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_CAPS, IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_DEFAULT_INDEX)
			end
			local modeIdx = getXMLInt(xml, "IASettings.missionOfferMode#index")
			if modeIdx ~= nil then
				IASettings.missionOfferModeIndex = clampModeIndex(modeIdx)
			end
			local maxFieldsIdx = getXMLInt(xml, "IASettings.contractMaxFieldsPerNeighbour#index")
			if maxFieldsIdx ~= nil then
				IASettings.contractMaxFieldsPerNeighbourIndex = clampMaxFieldsIndex(maxFieldsIdx)
			end
			local fieldworkThresholdIdx = getXMLInt(xml, "IASettings.fieldworkCompletionThreshold#index")
			if fieldworkThresholdIdx ~= nil then
				IASettings.fieldworkCompletionThresholdIndex = clampFieldworkCompletionThresholdIndex(fieldworkThresholdIdx)
			end
			local voiceVolumeIdx = getXMLInt(xml, "IASettings.voiceVolume#index")
			if voiceVolumeIdx ~= nil then
				IASettings.voiceVolumeIndex = clampVoiceVolumeIndex(voiceVolumeIdx)
			end
			delete(xml)
		end
	end
	IASettings._initialized = true
end

function IASettings.save()
	IASettings.fieldworkCallsPerDayIndex = clampIndex(IASettings.fieldworkCallsPerDayIndex,
		IASettings.INBOUND_CALLS_PER_DAY_CAPS, IASettings.FIELDWORK_CALLS_PER_DAY_DEFAULT_INDEX)
	IASettings.questCallsPerDayIndex = clampIndex(IASettings.questCallsPerDayIndex,
		IASettings.INBOUND_CALLS_PER_DAY_CAPS, IASettings.QUEST_CALLS_PER_DAY_DEFAULT_INDEX)
	IASettings.contractCallsPerDayIndex = IASettings.fieldworkCallsPerDayIndex
	local xml = createXMLFile("IASettings_save", settingsFilePath(), "IASettings")
	if xml == nil or xml == 0 then return end
	setXMLInt(xml, "IASettings.fieldworkCallsPerDay#index", IASettings.fieldworkCallsPerDayIndex)
	setXMLInt(xml, "IASettings.fieldworkCallsPerDay#cap", IASettings.getFieldworkCallsPerDayCap())
	setXMLInt(xml, "IASettings.questCallsPerDay#index", IASettings.questCallsPerDayIndex)
	setXMLInt(xml, "IASettings.questCallsPerDay#cap", IASettings.getQuestCallsPerDayCap())
	IASettings.maxParallelAutoDriveDrivesIndex = clampIndex(
		IASettings.maxParallelAutoDriveDrivesIndex,
		IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_CAPS,
		IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_DEFAULT_INDEX)
	setXMLInt(xml, "IASettings.maxParallelAutoDriveDrives#index", IASettings.maxParallelAutoDriveDrivesIndex)
	IASettings.missionOfferModeIndex = clampModeIndex(IASettings.missionOfferModeIndex)
	setXMLInt(xml, "IASettings.missionOfferMode#index", IASettings.missionOfferModeIndex)
	setXMLString(xml, "IASettings.missionOfferMode#value", IASettings.getMissionOfferMode())
	IASettings.contractMaxFieldsPerNeighbourIndex = clampMaxFieldsIndex(IASettings.contractMaxFieldsPerNeighbourIndex)
	setXMLInt(xml, "IASettings.contractMaxFieldsPerNeighbour#index", IASettings.contractMaxFieldsPerNeighbourIndex)
	setXMLInt(xml, "IASettings.contractMaxFieldsPerNeighbour#cap", IASettings.getContractMaxFieldsPerNeighbour())
	IASettings.fieldworkCompletionThresholdIndex = clampFieldworkCompletionThresholdIndex(IASettings.fieldworkCompletionThresholdIndex)
	setXMLInt(xml, "IASettings.fieldworkCompletionThreshold#index", IASettings.fieldworkCompletionThresholdIndex)
	setXMLInt(xml, "IASettings.fieldworkCompletionThreshold#percent", IASettings.getFieldworkCompletionThreshold())
	IASettings.voiceVolumeIndex = clampVoiceVolumeIndex(IASettings.voiceVolumeIndex)
	setXMLInt(xml, "IASettings.voiceVolume#index", IASettings.voiceVolumeIndex)
	saveXMLFile(xml)
	delete(xml)
end

function IASettings.initialize()
	if not IASettings._initialized then
		IASettings.load()
	end
end

-- ============================================================================
-- Savegame runtime state (IANeighbours_outbound.xml)
-- ============================================================================

function IASettings.saveStateToOutboundXML(xmlFile, rootKey)
	if xmlFile == nil or rootKey == nil then
		return
	end
	refreshDayCounter()
	if IASettings._inboundCallsDayKey ~= nil then
		local fieldworkKey = rootKey .. ".settings.fieldworkCallsPerDayState"
		local questKey = rootKey .. ".settings.questCallsPerDayState"
		setXMLString(xmlFile, fieldworkKey .. "#dayKey", IASettings._inboundCallsDayKey)
		setXMLInt(xmlFile, fieldworkKey .. "#count", IASettings._fieldworkCallsDayCount or 0)
		setXMLString(xmlFile, questKey .. "#dayKey", IASettings._inboundCallsDayKey)
		setXMLInt(xmlFile, questKey .. "#count", IASettings._questCallsDayCount or 0)
		-- Keep the old combined field for downgrade-safe diagnostics; new versions load the category keys.
		local legacyKey = rootKey .. ".settings.contractCallsPerDayState"
		setXMLString(xmlFile, legacyKey .. "#dayKey", IASettings._inboundCallsDayKey)
		setXMLInt(xmlFile, legacyKey .. "#count",
			(IASettings._fieldworkCallsDayCount or 0) + (IASettings._questCallsDayCount or 0))
	end
end

function IASettings.loadStateFromOutboundXML(xmlFile, rootKey)
	if xmlFile == nil or rootKey == nil then
		return
	end
	local fieldworkKey = rootKey .. ".settings.fieldworkCallsPerDayState"
	local questKey = rootKey .. ".settings.questCallsPerDayState"
	local fieldworkDay = getXMLString(xmlFile, fieldworkKey .. "#dayKey", nil)
	local questDay = getXMLString(xmlFile, questKey .. "#dayKey", nil)
	local fieldworkCount = getXMLInt(xmlFile, fieldworkKey .. "#count", nil)
	local questCount = getXMLInt(xmlFile, questKey .. "#count", nil)
	if fieldworkDay ~= nil and questDay ~= nil and fieldworkCount ~= nil and questCount ~= nil
		and fieldworkDay == questDay then
		IASettings._inboundCallsDayKey = fieldworkDay
		IASettings._fieldworkCallsDayCount = math.max(0, fieldworkCount)
		IASettings._questCallsDayCount = math.max(0, questCount)
	else
		-- Legacy saves had only a shared total and no category attribution. Seed both counters with
		-- that total for the saved day (conservative: a reload cannot grant calls already consumed).
		local legacyKey = rootKey .. ".settings.contractCallsPerDayState"
		local dayKey = getXMLString(xmlFile, legacyKey .. "#dayKey", nil)
		local count = getXMLInt(xmlFile, legacyKey .. "#count", nil)
		if dayKey ~= nil and count ~= nil then
			IASettings._inboundCallsDayKey = dayKey
			IASettings._fieldworkCallsDayCount = math.max(0, count)
			IASettings._questCallsDayCount = math.max(0, count)
		end
	end
	IASettings._contractCallsDayKey = IASettings._inboundCallsDayKey
	IASettings._contractCallsDayCount = IASettings._fieldworkCallsDayCount or 0
	refreshDayCounter()
end

-- ============================================================================
-- In-game settings UI (Pause menu → General settings)
-- ----------------------------------------------------------------------------
-- Clones the base game's existing sectionHeader + multiVolumeVoiceBox templates
-- to add one section "Fields of Stories" with one multi-choice control
-- "Contract phone calls per day". No external helper required.
-- ============================================================================

local function recursivelyAssignFocusIds(element)
	if element == nil then return end
	element.focusId = FocusManager:serveAutoFocusId()
	for _, child in pairs(element.elements) do
		recursivelyAssignFocusIds(child)
	end
end

local function applyFieldworkCallsPerDayToUI()
	if IASettings._uiFieldworkCallsOption ~= nil then
		IASettings._uiFieldworkCallsOption:setState(clampIndex(IASettings.fieldworkCallsPerDayIndex,
			IASettings.INBOUND_CALLS_PER_DAY_CAPS, IASettings.FIELDWORK_CALLS_PER_DAY_DEFAULT_INDEX))
	end
end

local function applyQuestCallsPerDayToUI()
	if IASettings._uiQuestCallsOption ~= nil then
		IASettings._uiQuestCallsOption:setState(clampIndex(IASettings.questCallsPerDayIndex,
			IASettings.INBOUND_CALLS_PER_DAY_CAPS, IASettings.QUEST_CALLS_PER_DAY_DEFAULT_INDEX))
	end
end

local function applyMaxParallelAutoDriveDrivesToUI()
	if IASettings._uiAutoDriveOption ~= nil then
		IASettings._uiAutoDriveOption:setState(clampIndex(
			IASettings.maxParallelAutoDriveDrivesIndex,
			IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_CAPS,
			IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_DEFAULT_INDEX))
	end
end

local function applyMissionOfferModeToUI()
	if IASettings._uiMissionModeOption ~= nil then
		IASettings._uiMissionModeOption:setState(clampModeIndex(IASettings.missionOfferModeIndex))
	end
end

local function applyContractMaxFieldsPerNeighbourToUI()
	if IASettings._uiMaxFieldsOption ~= nil then
		IASettings._uiMaxFieldsOption:setState(clampMaxFieldsIndex(IASettings.contractMaxFieldsPerNeighbourIndex))
	end
end

local function applyFieldworkCompletionThresholdToUI()
	if IASettings._uiFieldworkThresholdOption ~= nil then
		IASettings._uiFieldworkThresholdOption:setState(clampFieldworkCompletionThresholdIndex(IASettings.fieldworkCompletionThresholdIndex))
	end
end

local function applyVoiceVolumeToUI()
	if IASettings._uiVoiceVolumeOption ~= nil then
		IASettings._uiVoiceVolumeOption:setState(clampVoiceVolumeIndex(IASettings.voiceVolumeIndex))
	end
end

--- MultiTextOptionElement callback: invoked with `IASettings` as `self`.\n
function IASettings.onFieldworkCallsPerDayChanged(self, newState)
	IASettings.fieldworkCallsPerDayIndex = clampIndex(newState, IASettings.INBOUND_CALLS_PER_DAY_CAPS,
		IASettings.FIELDWORK_CALLS_PER_DAY_DEFAULT_INDEX)
	IASettings.contractCallsPerDayIndex = IASettings.fieldworkCallsPerDayIndex
	IASettings.save()
end

function IASettings.onQuestCallsPerDayChanged(self, newState)
	IASettings.questCallsPerDayIndex = clampIndex(newState, IASettings.INBOUND_CALLS_PER_DAY_CAPS,
		IASettings.QUEST_CALLS_PER_DAY_DEFAULT_INDEX)
	IASettings.save()
end

-- Deprecated menu callback alias.
function IASettings.onContractCallsPerDayChanged(self, newState)
	IASettings.onFieldworkCallsPerDayChanged(self, newState)
end

function IASettings.onMaxParallelAutoDriveDrivesChanged(self, newState)
	IASettings.maxParallelAutoDriveDrivesIndex = clampIndex(newState, IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_CAPS, IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_DEFAULT_INDEX)
	IASettings.save()
end

function IASettings.onMissionOfferModeChanged(self, newState)
	IASettings.missionOfferModeIndex = clampModeIndex(newState)
	IASettings.save()
	-- Reset the strip flag so switching to realistic mid-game re-deletes classic vanilla missions on the next updateFarmlands cycle.
	if IANeighbours ~= nil then
		IANeighbours.didStripVanillaFieldMissionsOnLoad = false
	end
end

function IASettings.onContractMaxFieldsPerNeighbourChanged(self, newState)
	IASettings.contractMaxFieldsPerNeighbourIndex = clampMaxFieldsIndex(newState)
	IASettings.save()
end

function IASettings.onFieldworkCompletionThresholdChanged(self, newState)
	IASettings.fieldworkCompletionThresholdIndex = clampFieldworkCompletionThresholdIndex(newState)
	IASettings.save()
end

function IASettings.onVoiceVolumeChanged(self, newState)
	IASettings.voiceVolumeIndex = clampVoiceVolumeIndex(newState)
	IASettings.save()
end

local function buildSectionHeader(settingsPage)
	for _, elem in ipairs(settingsPage.gameSettingsLayout.elements) do
		if elem.name == "sectionHeader" then
			local section = elem:clone(settingsPage.gameSettingsLayout)
			section:setText(g_i18n:getText("ia_settings_section_title"))
			section.focusId = FocusManager:serveAutoFocusId()
			table.insert(settingsPage.controlsList, section)
			return section
		end
	end
end

local function buildInboundCallsChoiceControl(settingsPage, category)
	local box = settingsPage.multiVolumeVoiceBox:clone(settingsPage.gameSettingsLayout)
	recursivelyAssignFocusIds(box)
	local isFieldwork = category == "fieldwork"
	local id = isFieldwork and "fieldworkCallsPerDay" or "questCallsPerDay"
	local titleKey = isFieldwork and "ia_settings_fieldworkCallsPerDay_title" or "ia_settings_questCallsPerDay_title"
	local infoKey = isFieldwork and "ia_settings_fieldworkCallsPerDay_info" or "ia_settings_questCallsPerDay_info"
	local callback = isFieldwork and "onFieldworkCallsPerDayChanged" or "onQuestCallsPerDayChanged"
	box.id = "ia_settings_" .. id .. "Box"

	local option = box.elements[1]
	option.id = "ia_settings_" .. id
	option.target = IASettings
	option:setCallback("onClickCallback", callback)
	option:setDisabled(false)
	-- Workaround: FocusManager filters callbacks by target.name matching the page name.
	IASettings.name = settingsPage.name

	local texts = {}
	for _, key in ipairs(IASettings.INBOUND_CALLS_PER_DAY_LABELS) do
		table.insert(texts, g_i18n:getText(key))
	end
	option:setTexts(texts)

	box.elements[2]:setText(g_i18n:getText(titleKey))
	option.elements[1]:setText(g_i18n:getText(infoKey))

	table.insert(settingsPage.controlsList, box)
	if isFieldwork then
		IASettings._uiFieldworkCallsBox = box
		IASettings._uiFieldworkCallsOption = option
	else
		IASettings._uiQuestCallsBox = box
		IASettings._uiQuestCallsOption = option
	end
end

local function buildAutoDriveChoiceControl(settingsPage)
	local box = settingsPage.multiVolumeVoiceBox:clone(settingsPage.gameSettingsLayout)
	recursivelyAssignFocusIds(box)
	box.id = "ia_settings_maxParallelAutoDriveDrivesBox"

	local option = box.elements[1]
	option.id = "ia_settings_maxParallelAutoDriveDrives"
	option.target = IASettings
	option:setCallback("onClickCallback", "onMaxParallelAutoDriveDrivesChanged")
	option:setDisabled(false)

	local texts = {}
	for _, key in ipairs(IASettings.MAX_PARALLEL_AUTODRIVE_DRIVES_LABELS) do
		table.insert(texts, g_i18n:getText(key))
	end
	option:setTexts(texts)

	box.elements[2]:setText(g_i18n:getText("ia_settings_maxParallelAutoDriveDrives_title"))
	option.elements[1]:setText(g_i18n:getText("ia_settings_maxParallelAutoDriveDrives_info"))

	table.insert(settingsPage.controlsList, box)
	IASettings._uiAutoDriveBox = box
	IASettings._uiAutoDriveOption = option
end

local function buildMaxFieldsControl(settingsPage)
	local box = settingsPage.multiVolumeVoiceBox:clone(settingsPage.gameSettingsLayout)
	recursivelyAssignFocusIds(box)
	box.id = "ia_settings_contractMaxFieldsPerNeighbourBox"

	local option = box.elements[1]
	option.id = "ia_settings_contractMaxFieldsPerNeighbour"
	option.target = IASettings
	option:setCallback("onClickCallback", "onContractMaxFieldsPerNeighbourChanged")
	option:setDisabled(false)

	local texts = {}
	for _, key in ipairs(IASettings.CONTRACT_MAX_FIELDS_PER_NEIGHBOUR_LABELS) do
		table.insert(texts, g_i18n:getText(key))
	end
	option:setTexts(texts)

	box.elements[2]:setText(g_i18n:getText("ia_settings_contractMaxFieldsPerNeighbour_title"))
	option.elements[1]:setText(g_i18n:getText("ia_settings_contractMaxFieldsPerNeighbour_info"))

	table.insert(settingsPage.controlsList, box)
	IASettings._uiMaxFieldsBox = box
	IASettings._uiMaxFieldsOption = option
end

local function buildVoiceVolumeControl(settingsPage)
	local box = settingsPage.multiVolumeVoiceBox:clone(settingsPage.gameSettingsLayout)
	recursivelyAssignFocusIds(box)
	box.id = "ia_settings_voiceVolumeBox"

	local option = box.elements[1]
	option.id = "ia_settings_voiceVolume"
	option.target = IASettings
	option:setCallback("onClickCallback", "onVoiceVolumeChanged")
	option:setDisabled(false)

	local texts = {}
	for _, key in ipairs(IASettings.VOICE_VOLUME_LABELS) do
		table.insert(texts, g_i18n:getText(key))
	end
	option:setTexts(texts)

	box.elements[2]:setText(g_i18n:getText("ia_settings_voiceVolume_title"))
	option.elements[1]:setText(g_i18n:getText("ia_settings_voiceVolume_info"))

	table.insert(settingsPage.controlsList, box)
	IASettings._uiVoiceVolumeBox = box
	IASettings._uiVoiceVolumeOption = option
end

--- Idempotent; safe to call from every InGameMenu.onMenuOpened.\n
function IASettings.registerInGameMenuSettings()
	if IASettings._uiRegistered then
		applyFieldworkCallsPerDayToUI()
		applyQuestCallsPerDayToUI()
		applyMaxParallelAutoDriveDrivesToUI()
		applyMissionOfferModeToUI()
		applyContractMaxFieldsPerNeighbourToUI()
		applyFieldworkCompletionThresholdToUI()
		applyVoiceVolumeToUI()
		return
	end
	local screen = g_gui and g_gui.screenControllers and g_gui.screenControllers[InGameMenu]
	if screen == nil or screen.pageSettings == nil then return end
	local settingsPage = screen.pageSettings
	if settingsPage.multiVolumeVoiceBox == nil or settingsPage.gameSettingsLayout == nil then
		return
	end

	IASettings.initialize()

	IASettings._uiSection = buildSectionHeader(settingsPage)
	buildInboundCallsChoiceControl(settingsPage, "fieldwork")
	buildInboundCallsChoiceControl(settingsPage, "quest")
	buildAutoDriveChoiceControl(settingsPage)

	-- Mission Offer Mode choice control
	local modeBox = settingsPage.multiVolumeVoiceBox:clone(settingsPage.gameSettingsLayout)
	recursivelyAssignFocusIds(modeBox)
	modeBox.id = "ia_settings_missionOfferModeBox"

	local modeOption = modeBox.elements[1]
	modeOption.id = "ia_settings_missionOfferMode"
	modeOption.target = IASettings
	modeOption:setCallback("onClickCallback", "onMissionOfferModeChanged")
	modeOption:setDisabled(false)

	local modeTexts = {}
	for _, key in ipairs(IASettings.MISSION_OFFER_MODE_LABELS) do
		table.insert(modeTexts, g_i18n:getText(key))
	end
	modeOption:setTexts(modeTexts)

	modeBox.elements[2]:setText(g_i18n:getText("ia_settings_missionOfferMode_title"))
	modeOption.elements[1]:setText(g_i18n:getText("ia_settings_missionOfferMode_info"))

	table.insert(settingsPage.controlsList, modeBox)
	IASettings._uiMissionModeBox = modeBox
	IASettings._uiMissionModeOption = modeOption

	-- Contract Max Fields Per Neighbour choice control
	buildMaxFieldsControl(settingsPage)

	-- Voice Volume choice control (1..10 scale)
	buildVoiceVolumeControl(settingsPage)

	-- Fieldwork Completion Threshold choice control
	local thresholdBox = settingsPage.multiVolumeVoiceBox:clone(settingsPage.gameSettingsLayout)
	recursivelyAssignFocusIds(thresholdBox)
	thresholdBox.id = "ia_settings_fieldworkCompletionThresholdBox"

	local thresholdOption = thresholdBox.elements[1]
	thresholdOption.id = "ia_settings_fieldworkCompletionThreshold"
	thresholdOption.target = IASettings
	thresholdOption:setCallback("onClickCallback", "onFieldworkCompletionThresholdChanged")
	thresholdOption:setDisabled(false)

	local thresholdTexts = {}
	for _, key in ipairs(IASettings.FIELDWORK_COMPLETION_THRESHOLD_LABELS) do
		table.insert(thresholdTexts, g_i18n:getText(key))
	end
	thresholdOption:setTexts(thresholdTexts)

	thresholdBox.elements[2]:setText(g_i18n:getText("ia_settings_fieldworkCompletionThreshold_title"))
	thresholdOption.elements[1]:setText(g_i18n:getText("ia_settings_fieldworkCompletionThreshold_info"))

	table.insert(settingsPage.controlsList, thresholdBox)
	IASettings._uiFieldworkThresholdBox = thresholdBox
	IASettings._uiFieldworkThresholdOption = thresholdOption

	-- Re-apply value (and re-validate against UI) whenever the frame re-opens.
	InGameMenuSettingsFrame.onFrameOpen = Utils.appendedFunction(
		InGameMenuSettingsFrame.onFrameOpen, applyFieldworkCallsPerDayToUI)
	InGameMenuSettingsFrame.onFrameOpen = Utils.appendedFunction(
		InGameMenuSettingsFrame.onFrameOpen, applyQuestCallsPerDayToUI)
	InGameMenuSettingsFrame.onFrameOpen = Utils.appendedFunction(
		InGameMenuSettingsFrame.onFrameOpen, applyMaxParallelAutoDriveDrivesToUI)
	InGameMenuSettingsFrame.onFrameOpen = Utils.appendedFunction(
		InGameMenuSettingsFrame.onFrameOpen, applyMissionOfferModeToUI)
	InGameMenuSettingsFrame.onFrameOpen = Utils.appendedFunction(
		InGameMenuSettingsFrame.onFrameOpen, applyContractMaxFieldsPerNeighbourToUI)
	InGameMenuSettingsFrame.onFrameOpen = Utils.appendedFunction(
		InGameMenuSettingsFrame.onFrameOpen, applyFieldworkCompletionThresholdToUI)
	InGameMenuSettingsFrame.onFrameOpen = Utils.appendedFunction(
		InGameMenuSettingsFrame.onFrameOpen, applyVoiceVolumeToUI)

	-- Register our cloned controls with the FocusManager when a GUI gets shown.
	FocusManager.setGui = Utils.appendedFunction(FocusManager.setGui, function(_, _)
		for _, ctrl in ipairs({ IASettings._uiSection, IASettings._uiFieldworkCallsBox,
			IASettings._uiQuestCallsBox, IASettings._uiAutoDriveBox, IASettings._uiMissionModeBox,
			IASettings._uiMaxFieldsBox, IASettings._uiFieldworkThresholdBox, IASettings._uiVoiceVolumeBox }) do
			if ctrl ~= nil
				and (ctrl.focusId == nil
					or not FocusManager.currentFocusData.idToElementMapping[ctrl.focusId])
			then
				FocusManager:loadElementFromCustomValues(ctrl, nil, nil, false, false)
			end
		end
		if settingsPage.gameSettingsLayout ~= nil then
			settingsPage.gameSettingsLayout:invalidateLayout()
		end
	end)

	applyFieldworkCallsPerDayToUI()
	applyQuestCallsPerDayToUI()
	applyMaxParallelAutoDriveDrivesToUI()
	applyMissionOfferModeToUI()
	applyContractMaxFieldsPerNeighbourToUI()
	applyFieldworkCompletionThresholdToUI()
	applyVoiceVolumeToUI()
	settingsPage.gameSettingsLayout:invalidateLayout()
	IASettings._uiRegistered = true
end
