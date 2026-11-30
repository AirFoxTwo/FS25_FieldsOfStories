--
-- FS25 - InteractiveNeighbours - Quest UI
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 02.10.2026
-- @Version: 1.0.0.0
-- Simple display layer for quest state. It exposes a readable quest log and
-- notifications, but never mutates quest runtime logic.

IAQuestUI = {}
IAQuestUI._mt = Class(IAQuestUI)

local function normalizeQuestId(runtime)
	if runtime == nil then
		return "quest"
	end
	if runtime.id ~= nil then
		return tostring(runtime.id)
	end
	if runtime.definition ~= nil and runtime.definition.id ~= nil then
		return tostring(runtime.definition.id)
	end
	return "quest"
end

local function questTitle(runtime)
	if runtime == nil then
		return "Quest"
	end
	if runtime.definition ~= nil then
		if runtime.definition.name ~= nil then
			return tostring(runtime.definition.name)
		end
		if runtime.definition.id ~= nil then
			return tostring(runtime.definition.id)
		end
	end
	if runtime.id ~= nil then
		return tostring(runtime.id)
	end
	return "Quest"
end

local function getCurrentObjectiveText(runtime)
	if runtime == nil then
		return "No objective"
	end
	local step = nil
	if type(runtime.getCurrentStep) == "function" then
		step = runtime:getCurrentStep()
	end
	if IAQuestMission ~= nil and type(IAQuestMission.getStepDisplayName) == "function" then
		local displayName = IAQuestMission.getStepDisplayName(runtime, step)
		if displayName ~= nil then
			return displayName
		end
	end
	if step ~= nil and step.name ~= nil then
		return tostring(step.name)
	end
	if step ~= nil and step.id ~= nil then
		return tostring(step.id)
	end
	return "Quest active"
end

local function localizedText(key, fallback)
	if g_i18n ~= nil and g_i18n.getText ~= nil then
		local text = g_i18n:getText(key)
		if text ~= nil and text ~= "" then
			return text
		end
	end
	return fallback
end

local function notifyQuestState(title, statusText, isFailure)
	if g_currentMission == nil or g_currentMission.addIngameNotification == nil then
		return
	end
	if FSBaseMission == nil or FSBaseMission.INGAME_NOTIFICATION_OK == nil then
		return
	end
	if statusText == nil or statusText == "" then
		statusText = title
	end
	local notificationType = isFailure == true and FSBaseMission.INGAME_NOTIFICATION_CRITICAL or FSBaseMission.INGAME_NOTIFICATION_OK
	IAsafeCall("IAQuestUI.showNotification",
		g_currentMission.addIngameNotification, g_currentMission, notificationType, statusText)
end

function IAQuestUI.new(owner)
	local self = setmetatable({}, IAQuestUI._mt)
	self.owner = owner
	self.questLog = {}
	self.objectives = {}
	self.lastNotifiedStatus = {}
	return self
end

function IAQuestUI:_syncEntry(runtime)
	if runtime == nil then
		return nil
	end
	local key = normalizeQuestId(runtime)
	self.questLog[key] = self.questLog[key] or {}
	local entry = self.questLog[key]
	entry.id = key
	entry.name = questTitle(runtime)
	entry.status = runtime.status
	entry.currentStepIndex = runtime.currentStepIndex or 0
	entry.currentStepId = runtime.currentStepId
	entry.objective = getCurrentObjectiveText(runtime)
	entry.stepStates = runtime.stepStates or {}
	entry.startedAt = runtime.startedAt
	entry.completedAt = runtime.completedAt
	entry.failedAt = runtime.failedAt
	entry.definition = runtime.definition
	return entry
end

function IAQuestUI:refreshQuestLog()
	local runtimes = self.owner ~= nil and self.owner.questRuntimes or {}
	self.questLog = {}
	self.objectives = {}
	for _, runtime in ipairs(runtimes) do
		if runtime ~= nil then
			local entry = self:_syncEntry(runtime)
			if entry ~= nil then
				table.insert(self.objectives, entry)
			end
		end
	end
	return self.questLog
end

function IAQuestUI:syncRuntime(runtime, previousStatus)
	if runtime == nil then
		return self:refreshQuestLog()
	end
	local entry = self:_syncEntry(runtime)
	if entry ~= nil then
		table.insert(self.objectives, entry)
	end
	if previousStatus ~= runtime.status then
		self:notifyStatusChange(runtime, previousStatus)
	end
	return self.questLog
end

function IAQuestUI:notifyStatusChange(runtime, previousStatus)
	if runtime == nil then
		return
	end
	local title = questTitle(runtime)
	if runtime.status == "active" and previousStatus ~= "active" then
		notifyQuestState(title, string.format(localizedText("ia_quest_started", "Quest started: %s"), title), false)
	elseif runtime.status == "completed" then
		notifyQuestState(title, string.format(localizedText("ia_quest_completed", "Quest complete: %s"), title), false)
	elseif runtime.status == "failed" then
		notifyQuestState(title, string.format(localizedText("ia_quest_failed", "Quest failed: %s"), title), true)
	end
end

function IAQuestUI:getQuestLog()
	return self.questLog
end

function IAQuestUI:getObjectiveList()
	if #self.objectives == 0 then
		self:refreshQuestLog()
	end
	return self.objectives
end

return IAQuestUI
