--
-- FS25 - InteractiveNeighbours - Quest Definition
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 02.10.2026
-- @Version: 1.0.0.0
-- Data class for quests loaded from XML (data-driven quest system, Phase 1).
-- Pure definition only: no runtime/lifecycle/step-execution logic lives here.

IAQuestDefinition = {}
IAQuestDefinition._mt = Class(IAQuestDefinition)

--- Default settle delay (wall-clock seconds) between quest completion and the outgoing completion
--- call. R15: the old default of one in-game hour made a player-initiated call wait far too long;
--- the new default is a short real-time settle (5 s) so the call rings almost immediately after the
--- player reports the task done. The scheduler keeps the existing 2 s wall-clock minimum on top.
IAQuestDefinition.DEFAULT_COMPLETION_CALL_DELAY_SECONDS = 5

--- Optional per-quest override (in-game hours) for quests that end with a world event (e.g. a meal,
--- an appointment) and therefore need the game clock to move on before the giver can be called.
--- When <completionCallDelayHours> is absent the manager uses the wall-clock default above; when it
--- is present the in-game-hour deadline replaces the wall-clock one entirely.
IAQuestDefinition.DEFAULT_COMPLETION_CALL_DELAY_HOURS = nil

-- Create a new IAQuestDefinition instance
-- @param table data - Table containing all quest definition data from XML
function IAQuestDefinition.new(data)
	local self = setmetatable({}, IAQuestDefinition._mt)

	-- Quest metadata
	self.id = data.id
	self.name = data.name
	self.type = data.type
	self.character = data.character
	self.repeatable = data.repeatable
	-- Production-readiness gate: a quest with <disabled>true</disabled> is still parsed and listed in
	-- the catalog (never silently dropped) but is never offered and cannot be started. The optional
	-- <disabledReason> is surfaced by IAQuestManager:getDisabledQuests() so the backlog stays documented.
	self.disabled = data.disabled == true
	self.disabledReason = data.disabledReason
	-- Repeatable quests: in-game months that must pass after finishing before the quest is offered again (0 = immediately).
	self.repeatableCooldownMonths = tonumber(data.repeatableCooldownMonths) or 0
	self.repeatableCooldownMonthsMin = tonumber(data.repeatableCooldownMonthsMin)
	self.repeatableCooldownMonthsMax = tonumber(data.repeatableCooldownMonthsMax)
	-- Repeatable quests: in-game days that must pass after finishing before the quest is offered
	-- again (0 = immediately). Combined with repeatableCooldownMonths when both are set.
	self.repeatableCooldownDays = tonumber(data.repeatableCooldownDays) or 0
	-- Minimum relationship level (1-3) with the quest giver required before the quest may be
	-- offered. This is an offer gate only: an already active quest is never aborted by it.
	self.minRelationshipLevel = tonumber(data.minRelationshipLevel) or 1
	-- Maximum in-game hours to complete the quest once active (0 = no limit).
	self.timeLimitHours = tonumber(data.timeLimitHours) or 0
	-- Post-completion settle delay before the outgoing completion call. Two independent clocks:
	-- <completionCallDelayHours> (in-game hours, per-quest override for quests that end with an
	-- event) and <completionCallDelaySeconds> (wall-clock seconds, default 5). The manager uses the
	-- in-game override when present, otherwise the wall-clock default.
	self.completionCallDelayHours = tonumber(data.completionCallDelayHours)
	self.completionCallDelaySeconds = tonumber(data.completionCallDelaySeconds)
		or IAQuestDefinition.DEFAULT_COMPLETION_CALL_DELAY_SECONDS
	-- R18: <skipCompletionCall>true</skipCompletionCall> — the quest ends with an in-person
	-- conversation (e.g. martin_survey's debrief at Martin's home), so the manager must NOT ring
	-- the giver afterwards. The last meet_character step closes the run on its own.
	self.skipCompletionCall = data.skipCompletionCall == true
	-- R16: per-quest override (real seconds) for the giver-vehicle restore cooldown. Nil = the
	-- manager default (IAQuestManager.QUEST_GIVER_VEHICLE_RESTORE_COOLDOWN_SEC, currently 180 s).
	self.giverVehicleRestoreCooldownSeconds = tonumber(data.giverVehicleRestoreCooldownSeconds)
	-- <startFuel> (litres): the fuel level the run's target machine is set to when the quest
	-- becomes active. Independent of the steps — it can be authored with or without a
	-- refuel_vehicle step. Nil = no authored level (a refuel step falls back to the 5 l seed).
	self.startFuel = tonumber(data.startFuel)
	-- Vehicle types (e.g. "car") the quest giver hides for the run via <hideCharacterVehicles>.
	self.hideCharacterVehicles = data.hideCharacterVehicles or {}
	self.hideCharacterVehiclesAtHomebaseOnly = data.hideCharacterVehiclesAtHomebaseOnly == true
	self.description = data.description
	self.reward = data.reward or data.rewards or {}

	-- List of start conditions (condition-selector tables, each with a "type" field)
	self.conditions = data.conditions or {}

	-- Optional embedded quest-offer conversation entries (smalltalk/phone offer text).
	self.offerEntries = data.offerEntries or {}

	-- Optional completion conversation: embedded entries and/or a directory reference. Played as a
	-- short phone call with the giver once the quest reaches "completed" (reward/thanks).
	self.completionEntries = data.completionEntries or {}
	self.completionConversationRef = data.completionConversationRef

	-- Ordered list of steps (each step: id, type, position selector table, optional conditions)
	self.steps = data.steps or {}

	return self
end
