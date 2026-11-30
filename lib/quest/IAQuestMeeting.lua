--
-- FS25 - InteractiveNeighbours - Quest Meeting / Phone
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 04.10.2026
-- @Version: 1.0.0.0
-- Active runtime logic for the meet_character and phone_call quest steps.
--
-- The step handlers in IAQuestStepHandlers.lua for those two types are pure VERIFIERS:
-- they only read context flags and never execute anything. This module is the runtime
-- counterpart. For meet_character it ends the NPC's current situation and places the NPC
-- into a standalone "quest" situation at the meeting place; the standard situation /
-- conversation / keybind mechanics then position + show the NPC and open the quest
-- conversation, and this module resumes the NPC ~1 minute after the conversation closes.
-- The phone_call variant reuses the existing phone-call flow in IANeighbours
-- (tryShowIncomingPhoneRing / answer payload). It also produces the context flags the
-- verifiers expect. The conversation itself is NOT started here (no IAConversation:start
-- for the meeting); it is opened by the player via the standard keybind.
--
-- The module follows the phase-module pattern of IAQuestFieldwork: IAQuestManager owns
-- one instance and calls sync() every frame for active runtimes and release() on
-- completion/failure/reset. It extends the existing step-dispatch system instead of
-- replacing it.

IAQuestMeeting = {}
IAQuestMeeting._mt = Class(IAQuestMeeting)

--- Real seconds the NPC stays after the meeting conversation closes before resuming.
IAQuestMeeting.MEETING_RESUME_DELAY_SEC = 60

--- Real seconds the meeting NPC stays in the world after the quest run itself has ended
--- (completed/failed/reset), so the NPC does not vanish mid-goodbye. Not persisted across a
--- savegame reload (documented limitation): a reload during this window releases the NPC early.
IAQuestMeeting.MEETING_CLOSE_GRACE_SEC = 30

--- Real seconds between phone-ring retry attempts (missed / blocked rings).
IAQuestMeeting.PHONE_RETRY_DELAY_SEC = 5

--- Module-level queue of meetings whose quest run ended but whose NPC must stay for the grace
--- period before the quest situation is torn down. Keyed entries are { giver, meeting, untilSec }.
IAQuestMeeting._pendingGrace = {}

local function debug(message)
	IAprintDebug("IAQuestMeeting", message, nil, nil, nil)
end

local function getWallClockSec()
	if IANeighbours ~= nil then
		return IANeighbours._wallClockSec or 0
	end
	return 0
end

local function copyTable(source)
	local result = {}
	if type(source) == "table" then
		for key, value in pairs(source) do
			result[key] = value
		end
	end
	return result
end

local function isTruthy(value)
	return value == true or value == 1 or value == "1" or value == "true" or value == "yes" or value == "on"
end

--- The quest giver (definition character) as neighbour table, or nil before the map is loaded.
local function getQuestGiver(runtime)
	if runtime == nil then
		return nil
	end
	if IAQuestMission ~= nil and type(IAQuestMission.getNeighbour) == "function" then
		local ok, neighbour = IAsafeCall("IAQuestMeeting.getNeighbour",
			IAQuestMission.getNeighbour, runtime)
		if ok and neighbour ~= nil then
			return neighbour
		end
	end
	local characterId = runtime.definition ~= nil and runtime.definition.character or nil
	if characterId == nil or IANeighbours == nil or IANeighbours.neighbours == nil then
		return nil
	end
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and not neighbour.isDeleted and tostring(neighbour.id) == tostring(characterId) then
			return neighbour
		end
	end
	return nil
end

--- Conversation ref declared by the step (<conversation ref="..."/>). Accepts the parser output
-- shapes we actually see: a string, a table with ref/path/folder/directory, or direct fields.
local function getConversationRef(step)
	if step == nil then
		return nil
	end
	local conv = step.conversation
	if type(conv) == "string" and conv ~= "" then
		return conv
	end
	if type(conv) == "table" then
		for _, key in ipairs({ "ref", "path", "folder", "directory" }) do
			local v = conv[key]
			if type(v) == "string" and v ~= "" then
				return v
			end
		end
	end
	local direct = step.conversationRef or step.conversationPath or step.conversationDir or step.conversationDirectory
	if type(direct) == "string" and direct ~= "" then
		return direct
	end
	return nil
end

--- Turn a conversation ref into the mod-relative directory loadFromDirectory expects.
-- "conversations/20/smalltalk/2/conversation.xml" -> "conversations/20/smalltalk/2".
local function toConversationDirectory(ref)
	if ref == nil then
		return nil
	end
	local dir = tostring(ref):gsub("\\", "/")
	dir = dir:gsub("/conversation%.xml$", "")
	dir = dir:gsub("%s+$", "")
	if dir == "" or dir == "/" then
		return nil
	end
	return dir
end

function IAQuestMeeting.isMeetCharacterStep(step)
	return step ~= nil and step.type == "meet_character"
end

function IAQuestMeeting.isPhoneCallStep(step)
	return step ~= nil and step.type == "phone_call"
end

--- 1-based index and step of the quest's first step of a given type (nil when absent).
-- @return number|nil index
-- @return table|nil step
function IAQuestMeeting.getStepByType(runtime, typeName)
	if runtime == nil or runtime.definition == nil or type(runtime.definition.steps) ~= "table" then
		return nil, nil
	end
	for index, step in ipairs(runtime.definition.steps) do
		if step ~= nil and step.type == typeName then
			return index, step
		end
	end
	return nil, nil
end

--- True when a step was already completed in this run (onStepCompleted writes runtime.stepStates).
local function isStepCompleted(runtime, step)
	if step == nil then
		return false
	end
	if step.status == "completed" then
		return true
	end
	local states = runtime ~= nil and runtime.stepStates or nil
	return states ~= nil and step.id ~= nil and states[step.id] == "completed"
end

--- 1-based index and step of the first *pending* step of a given type. R16: a quest may talk to
--- several people (survey, demo tour), so the meeting/phone module must re-arm for every
--- meet_character / phone_call step instead of only the first one.
-- @return number|nil index
-- @return table|nil step
function IAQuestMeeting.getPendingStepByType(runtime, typeName)
	if runtime == nil or runtime.definition == nil or type(runtime.definition.steps) ~= "table" then
		return nil, nil
	end
	for index, step in ipairs(runtime.definition.steps) do
		if step ~= nil and step.type == typeName and not isStepCompleted(runtime, step) then
			return index, step
		end
	end
	return nil, nil
end

--- Resolve a neighbour by its character id (numeric or string).
local function getNeighbourById(characterId)
	if characterId == nil or characterId == "" then
		return nil
	end
	if IANeighbours == nil or IANeighbours.neighbours == nil then
		return nil
	end
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and not neighbour.isDeleted and tostring(neighbour.id) == tostring(characterId) then
			return neighbour
		end
	end
	return nil
end

--- The NPC a meet_character / phone_call step talks to. R16: steps may name their counterpart in
--- <character> (e.g. "meet the neighbour you are surveying"); without it the quest giver is used.
--- @return table|nil neighbour
local function resolveStepNeighbour(runtime, step, giver)
	local characterId = step ~= nil and (step.character or step.characterNumber or step.neighbourId) or nil
	if characterId == nil or characterId == "" then
		return giver
	end
	if runtime ~= nil and runtime.definition ~= nil
		and tostring(characterId) == tostring(runtime.definition.character) then
		return giver
	end
	return getNeighbourById(characterId) or giver
end

function IAQuestMeeting.new()
	local self = setmetatable({}, IAQuestMeeting._mt)
	self.resolver = IAQuestPositionResolver and type(IAQuestPositionResolver.new) == "function"
		and IAQuestPositionResolver.new() or nil
	return self
end

--- Resolve a step's position selector into a world pose (x/y/z/rotationY) via the shared resolver.
function IAQuestMeeting:_resolveStepPose(step, context)
	local position = step ~= nil and step.position or nil
	if position == nil then
		return nil
	end
	local resolver = self.resolver
	if resolver == nil then
		if IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.new) == "function" then
			resolver = IAQuestPositionResolver.new()
			self.resolver = resolver
		end
	end
	if resolver == nil or type(resolver.resolve) ~= "function" then
		return nil
	end
	local ok, pose = IAsafeCall("IAQuestMeeting.resolvePosition", resolver.resolve, resolver, position, context)
	if ok and pose ~= nil then
		return pose
	end
	return nil
end

--- Publish the context flags the verifiers read. Called by IAQuestManager.processRuntime before
--- executeStep, so the handler decision reflects the runtime state this module produced.
-- @return table context (same table, now annotated)
function IAQuestMeeting:populateContext(runtime, context)
	if runtime == nil or context == nil then
		return context
	end

	local meeting = runtime.questMeeting
	-- R16: a quest may have several meet_character steps. A meeting that belongs to an earlier
	-- (already completed) step must not publish its arrival flags for the step that is current now.
	local currentStep = nil
	if runtime.definition ~= nil and type(runtime.definition.steps) == "table" then
		currentStep = runtime.definition.steps[tonumber(runtime.currentStepIndex) or 0]
	end
	if meeting ~= nil and meeting.stepId ~= nil and currentStep ~= nil and currentStep.id ~= meeting.stepId then
		meeting = nil
	end
	if meeting ~= nil then
		-- Only expose arrival/completion flags once the quest conversation has actually been
		-- opened and closed (state "waiting" after conversation close, then "done" after the
		-- ~1-minute resume window). Keeping these unset during positioning/ready prevents the
		-- meet_character handler from fulfilling the step before the player has met the NPC.
		if meeting.state == "waiting" or meeting.state == "done" then
			if meeting.position ~= nil then
				context.characterPosition = meeting.position
				context.npcPosition = meeting.position
				context.meetingCharacterPosition = meeting.position
			end
			context.characterArrived = true
			context.meetingReady = true
			context.conversationReady = true
		end
		if meeting.complete == true then
			context.meetingComplete = true
		end
	end

	local phone = runtime.questPhone
	if phone ~= nil and currentStep ~= nil and phone.stepIndex ~= nil
		and tonumber(phone.stepIndex) ~= tonumber(runtime.currentStepIndex) then
		-- Stale call from an earlier phone_call step of this quest.
		phone = nil
	end
	if phone ~= nil then
		if phone.active == true then
			context.phoneCallActive = true
		end
		if phone.answered == true then
			context.phoneAnswered = true
		end
		if phone.completed == true then
			context.phoneCallCompleted = true
		end
		-- R17: the step waits for the player's phone contact button (no automatic dial).
		if phone.awaitingPlayerDial == true then
			context.phoneCallAwaitingDial = true
		end
	end

	return context
end

--- End the NPC's current situation exactly once per meeting.
local function endActiveSituation(giver, meeting)
	if meeting.situationEnded == true then
		return
	end
	meeting.situationEnded = true
	local sit = giver ~= nil and giver.activeSituation or nil
	if sit == nil then
		return
	end
	if type(sit.forceExpireAndDelete) == "function" then
		IAsafeCall("IAQuestMeeting.forceExpireSituation", sit.forceExpireAndDelete, sit)
	elseif type(sit.delete) == "function" then
		IAsafeCall("IAQuestMeeting.deleteSituation", sit.delete, sit)
	end
end

--- Load (but do not start) the quest conversation for a step; returns the conversation or nil.
--- Prefers embedded <conversationEntries> from the quest XML (self-contained); otherwise falls
--- back to the <conversation ref="..."/> directory file.
local function loadStepConversation(step, giver)
	if step == nil or IAConversation == nil or type(IAConversation.new) ~= "function" then
		return nil
	end
	local conv = IAConversation.new()
	if type(conv.loadFromEntries) == "function" and step.conversationEntries ~= nil and #step.conversationEntries > 0 then
		local ok = conv:loadFromEntries(step.conversationEntries, giver ~= nil and giver.name or nil)
		if ok then
			return conv
		end
		debug("embedded conversation entries failed to load; falling back to directory ref")
	end
	local ref = getConversationRef(step)
	local dir = toConversationDirectory(ref)
	if dir == nil then
		return nil
	end
	if type(conv.loadFromDirectory) ~= "function" then
		return nil
	end
	local ok = conv:loadFromDirectory(dir, false, nil)
	if not ok then
		debug(string.format("conversation not loaded: %s", tostring(dir)))
		return nil
	end
	return conv
end

--- Minimal situation config for the standalone "quest" situation type. The situation's own
-- conversation (loaded from conversations/<neighbour.id>/<situation.id>) is replaced right after
-- creation with the quest-specific conversation, so this config only needs identity + visibility.
local function getQuestSituationConfig()
	return {
		id = "quest",
		type = "quest",
		characterVisibility = "yes",
		-- No maxDuration: the quest situation must never expire on its own.
		maxDuration = nil,
		vehicles = nil,
	}
end

--- Create a "quest" situation for the giver at the meeting pose, with the quest-specific
-- conversation attached, and make it the neighbour's active situation.
-- The standard situation mechanics then position + show the NPC (managePositioning) and open the
-- conversation via the keybind (IANeighbours:onStartConversation -> situation:startConversation).
local function createQuestSituation(giver, pose, step)
	if giver == nil or pose == nil or pose.x == nil or pose.z == nil or IASituation == nil or type(IASituation.new) ~= "function" then
		return nil
	end
	local y = pose.y
	if y == nil and g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
		y = getTerrainHeightAtWorldPos(g_terrainNode, pose.x, 0, pose.z)
	end
	y = y or 0
	local place = {
		x = pose.x,
		y = y,
		z = pose.z,
		rotation = pose.rotationY or pose.rotation or 0,
		type = "quest",
	}
	local ok, situation = IAsafeCall("IAQuestMeeting.createSituation",
		IASituation.new, getQuestSituationConfig(), giver, place, nil, nil, nil, nil, nil, false)
	if not ok or situation == nil then
		return nil
	end
	-- Replace the default per-situation conversation with the quest-specific one. The standard
	-- conversation/keybind flow (startConversation -> IAConversation:start) stays untouched.
	local conv = loadStepConversation(step, giver)
	if conv ~= nil then
		situation.conversation = conv
	end
	giver.activeSituation = situation
	giver.activeSituationId = situation.config ~= nil and situation.config.id or "quest"
	giver.situationInitialized = true
	if type(situation.initialize) == "function" then
		IAsafeCall("IAQuestMeeting.initializeSituation", situation.initialize, situation)
	end
	return situation
end

--- End the quest situation and release the neighbour back to the situation system.
local function endQuestSituation(giver, meeting)
	if meeting ~= nil and meeting.mode == "npc_current" then
		-- The meeting borrowed the NPC's own situation instead of creating a quest situation:
		-- restore its original conversation and leave the situation alive.
		if meeting.situation ~= nil and meeting.originalConversation ~= nil then
			meeting.situation.conversation = meeting.originalConversation
			meeting.originalConversation = nil
		end
		meeting.situation = nil
		if giver ~= nil then
			giver.questMeetingConversation = nil
			giver.questMeetingActive = nil
		end
		return
	end
	local situation = meeting ~= nil and meeting.situation or nil
	if meeting ~= nil then
		meeting.situation = nil
	end
	if situation ~= nil and type(situation.forceExpireAndDelete) == "function" then
		IAsafeCall("IAQuestMeeting.forceExpireSituation", situation.forceExpireAndDelete, situation)
	end
	if giver ~= nil then
		giver.questMeetingConversation = nil
		giver.questMeetingActive = nil
	end
end

--- Best-effort gesture on the giver's NPC (missing clip / character node / anim set = no error).
-- Used for quest-meeting flavour; the gesture is purely cosmetic.
local function playGestureBestEffort(giver, clipName)
	if giver == nil or clipName == nil or clipName == "" then
		return
	end
	local charNode = giver.npcInstance ~= nil and giver.npcInstance.characterNode or nil
	local animSet = nil
	if charNode ~= nil and getComponent ~= nil then
		animSet = getComponent(charNode, "AnimCharacterSet")
	end
	if animSet == nil and giver.npcInstance ~= nil and giver.npcInstance.animCharacterSet ~= nil then
		animSet = giver.npcInstance.animCharacterSet
	end
	if animSet == nil then
		return
	end
	if type(animSet.playAnimation) == "function" then
		IAsafeCall("IAQuestMeeting.playAnimation", animSet.playAnimation, animSet, clipName, 1, true)
	elseif type(animSet.setAnimation) == "function" then
		IAsafeCall("IAQuestMeeting.setAnimation", animSet.setAnimation, animSet, clipName)
	end
end

--- Live world position of the giver for meetMode="npc_current" (prefers the active situation's
--- place / NPC instance, falls back to the neighbour's stored position). Nil when unknown.
local function resolveGiverLivePosition(giver)
	if giver == nil then
		return nil, nil, nil
	end
	local x, y, z = nil, nil, nil
	local sit = giver.activeSituation
	if sit ~= nil then
		if sit.place ~= nil and sit.place.x ~= nil then
			x, y, z = sit.place.x, sit.place.y or 0, sit.place.z
		elseif sit.positionX ~= nil then
			x, y, z = sit.positionX, sit.positionY or 0, sit.positionZ
		end
	end
	if x == nil and giver.npcInstance ~= nil and giver.npcInstance.characterNode ~= nil then
		local ok, wx, wy, wz = IAsafeCall("IAQuestMeeting.getGiverWorldPosition",
			getWorldTranslation, giver.npcInstance.characterNode)
		if ok and wx ~= nil then
			x, y, z = wx, wy or 0, wz
		end
	end
	if x == nil and giver.positionX ~= nil then
		x, y, z = giver.positionX, giver.positionY or 0, giver.positionZ
	end
	return x, y, z
end

--- Per-frame meeting logic (idempotent). Transitions the NPC into a standalone "quest" situation
--- at the meeting place, lets the standard conversation/keybind flow open the quest conversation,
--- then (after ~1 minute following the conversation close) releases the NPC back to normal life.
function IAQuestMeeting:_syncMeeting(runtime, context)
	local meetIndex, meetStep = IAQuestMeeting.getPendingStepByType(runtime, "meet_character")
	if meetIndex == nil then
		-- No pending meet step left: never leave a meeting situation behind (multi-meet quests, or a
		-- run that was advanced past its last meet). endQuestSituation is idempotent.
		local leftover = runtime.questMeeting
		if leftover ~= nil then
			endQuestSituation(leftover.giver or getQuestGiver(runtime), leftover)
			runtime.questMeeting = nil
		end
		return
	end

	local currentIndex = tonumber(runtime.currentStepIndex) or 0
	local navigateBeforehand = isTruthy(meetStep.navigateBeforehand)
	-- The NPC must already be standing at the meet pose BEFORE the player arrives. Besides the
	-- explicit <navigateBeforehand> flag, a meet step that follows a travel/wait step (goto, wait,
	-- vehicles_near_place, deliver_vehicle, load_bulk, deliver_bulk) spawns the NPC as soon as that
	-- preceding step becomes current — so the player never reaches an empty meeting place.
	local precedingStep = meetIndex > 1 and runtime.definition ~= nil
		and runtime.definition.steps ~= nil and runtime.definition.steps[meetIndex - 1] or nil
	local precedingIsTravel = precedingStep ~= nil and not precedingStep.background and (
		precedingStep.type == "goto" or precedingStep.type == "wait"
		or precedingStep.type == "vehicles_near_place" or precedingStep.type == "deliver_vehicle"
		or precedingStep.type == "load_bulk" or precedingStep.type == "deliver_bulk")
	local phaseStartIndex = (navigateBeforehand or precedingIsTravel) and (meetIndex - 1) or meetIndex

	local meeting = runtime.questMeeting
	if meeting ~= nil and meeting.stepId ~= nil and meeting.stepId ~= meetStep.id then
		-- R16: the previous meeting step is done and this quest talks to somebody else. Release the
		-- previous NPC/situation (idempotent when the meeting already ended normally) and detach so
		-- the next meet_character step re-arms with its own NPC/pose.
		endQuestSituation(meeting.giver or getQuestGiver(runtime), meeting)
		runtime.questMeeting = nil
		meeting = nil
	end
	if currentIndex < phaseStartIndex and meeting == nil then
		return
	end
	if meeting ~= nil and meeting.state == "done" then
		return
	end

	local giver = getQuestGiver(runtime)
	if giver == nil then
		return
	end
	-- R16: a meet step may name the neighbour to talk to (<character>); without it the giver is used.
	local meetingGiver = resolveStepNeighbour(runtime, meetStep, giver)
	if meetingGiver == nil then
		return
	end

	if meeting == nil then
		local meetMode = tostring(meetStep.meetMode or ""):lower()
		if meetMode ~= "npc_current" then
			meetMode = "spawn_at_place"
		end
		meeting = {
			state = "positioning",
			stepIndex = meetIndex,
			stepId = meetStep.id,
			neighbourId = tostring(meetingGiver.id),
			giver = meetingGiver,
			mode = meetMode,
		}
		runtime.questMeeting = meeting
		-- npc_current only makes sense while the NPC is actually visible (on foot or in a car).
		-- Otherwise fall back to the regular spawn-at-place flow.
		if meeting.mode == "npc_current" then
			local sit = meetingGiver.activeSituation
			local vis = sit ~= nil and sit.characterVisibility or nil
			if vis ~= "yes" and vis ~= "in_car" then
				meeting.mode = "spawn_at_place"
			end
		end
	end

	-- Hold the NPC away from the situation system while the meeting runs. For spawn_at_place the
	-- current situation is ended so the NPC can be positioned at the meeting place; for
	-- npc_current the NPC stays where they are (the player travels to them).
	meetingGiver.questMeetingActive = true
	if meeting.mode ~= "npc_current" then
		endActiveSituation(meetingGiver, meeting)
	end

	-- Resolve the meeting pose once. npc_current meetings use the NPC's live position (the player
	-- drives to the NPC); spawn_at_place meetings resolve the <position> selector (the NPC is
	-- moved/spawned there).
	if meeting.position == nil then
		if meeting.mode == "npc_current" then
			local gx, gy, gz = resolveGiverLivePosition(meetingGiver)
			if gx ~= nil and gz ~= nil then
				meeting.position = { x = gx, y = gy or 0, z = gz, rotationY = 0 }
			end
		else
			local requestContext = copyTable(context)
			requestContext.questRuntime = runtime
			requestContext.questStepId = meetStep.id
			local pose = nil
			local waitStep = IAQuestPositionResolver ~= nil
				and type(IAQuestPositionResolver.getPreviousMatchingWaitStep) == "function"
				and IAQuestPositionResolver.getPreviousMatchingWaitStep(runtime, meetStep) or nil
			if waitStep ~= nil then
				local waitKey = tostring(waitStep.id)
				pose = runtime.questStepPositions ~= nil and runtime.questStepPositions[waitKey] or nil
				if pose == nil then
					local waitContext = copyTable(requestContext)
					waitContext.questStepId = waitStep.id
					pose = self:_resolveStepPose(waitStep, waitContext)
					if pose ~= nil then
						runtime.questStepPositions = runtime.questStepPositions or {}
						runtime.questStepPositions[waitKey] = pose
					end
				end
			end
			if pose == nil then
				pose = self:_resolveStepPose(meetStep, requestContext)
			end
			if pose ~= nil and pose.x ~= nil and pose.z ~= nil then
				meeting.position = {
					x = pose.x,
					y = pose.y,
					z = pose.z,
					rotationY = pose.rotationY or pose.rotation or 0,
				}
			end
		end
	end

	if meeting.situation == nil and meeting.position ~= nil then
		if meeting.mode == "npc_current" then
			-- Borrow the NPC's own situation and swap in the quest conversation, so the NPC keeps
			-- doing what they were doing while the player travels to them. Restored on release.
			local ownSituation = meetingGiver.activeSituation
			if ownSituation ~= nil then
				if meeting.originalConversation == nil then
					meeting.originalConversation = ownSituation.conversation
				end
				local questConv = loadStepConversation(meetStep, meetingGiver)
				if questConv ~= nil then
					ownSituation.conversation = questConv
				end
				meeting.situation = ownSituation
			else
				-- No live situation: fall back to spawning a quest situation at the NPC position.
				meeting.situation = createQuestSituation(meetingGiver, meeting.position, meetStep)
			end
		else
			meeting.situation = createQuestSituation(meetingGiver, meeting.position, meetStep)
		end
		if meeting.situation ~= nil and meeting.mode ~= "npc_current" then
			playGestureBestEffort(meetingGiver, meetStep.gestureClip or "greet")
		end
	end

	local situation = meeting.situation
	local conv = situation ~= nil and situation.conversation or nil

	-- Fallback for quests whose conversation has not been authored yet: complete the meeting
	-- gracefully instead of leaving the step stuck forever. Voice/text can be added later without
	-- changing quest logic.
	if situation ~= nil and conv == nil and meeting.conversationMissingHandled ~= true then
		meeting.conversationMissingHandled = true
		meeting.complete = true
		meeting.state = "done"
		debug(string.format("meeting completed without conversation quest=%s character=%s", tostring(runtime.id), tostring(meetingGiver.id)))
		return
	end

	-- The conversation is opened by the player via the standard keybind flow
	-- (IANeighbours:onStartConversation -> situation:startConversation), which is only available
	-- while the player stands near the NPC. Track open -> close to drive the ~1-minute resume
	-- timer; nothing is started here, so there is no immediate-conversation bug.
	if conv ~= nil and conv.dialog ~= nil then
		meeting.conversationOpened = true
		meeting.state = "conversation"
	elseif meeting.conversationOpened == true then
		meeting.resumeAtWallClockSec = getWallClockSec() + IAQuestMeeting.MEETING_RESUME_DELAY_SEC
		meeting.state = "waiting"
	end

	-- After ~1 minute following the conversation close, release the NPC back to normal life.
	if meeting.state == "waiting" then
		if getWallClockSec() >= (meeting.resumeAtWallClockSec or 0) then
			endQuestSituation(meetingGiver, meeting)
			meeting.complete = true
			meeting.state = "done"
			debug(string.format("meeting finished quest=%s character=%s", tostring(runtime.id), tostring(meetingGiver.id)))
		end
	end
end

--- Per-frame phone-call logic: builds the conversation, rings the player via the existing
--- IANeighbours phone flow, then tracks answer + close to publish phoneCallActive/Completed.
--- Drop the runtime phone state of a step that is no longer current. A dialling outgoing call is
--- cancelled so it cannot ring on top of the next step (only happens when a run is advanced past a
--- phone step without completing the call, e.g. a console/test skip).
local function discardPhone(runtime, phone)
	if phone ~= nil and phone.conversation ~= nil and IANeighbours ~= nil then
		if type(IANeighbours.isOutgoingCallPendingForConversation) == "function"
			and IANeighbours.isOutgoingCallPendingForConversation(phone.conversation)
			and type(IANeighbours.cancelOutgoingQuestCompletionCall) == "function" then
			IAsafeCall("IAQuestMeeting.cancelCompletionCall",
				IANeighbours.cancelOutgoingQuestCompletionCall, "quest_phone_step_advanced")
		end
	end
	if runtime ~= nil then
		runtime.questPhone = nil
	end
end

--- R24 / M8 (defect: "calling emma doesnt do really anything, i get into the smalltalk menu but
--- there is nothing about the quest topic"): the player may dial the step's contact through the
--- contact list instead of the "<Call name>" quest button. That funnel
--- (IAPhoneDialogGUI.dialContact -> IAPhoneDialogGUI.loadContactHelloConversation ->
--- IANeighbours.startOutgoingQuestCall) always puts the generic greeting
--- `conversations/<id>/hello/<n>` into `IANeighbours._outgoingCallPayload.conversation`, so
--- IAConversation.beginPhoneCallMenuFlow sees a greeting payload (phonePendingTree stays nil) and
--- the call is greeting -> smalltalk menu. The quest conversation then never becomes the call,
--- IAQuestMeeting never sees `active`/`answered` for it and the step can never complete.
---
--- While a <playerDial> step waits for the dial, such a plain greeting dial of the step's contact is
--- re-pointed at the step's quest conversation before the call connects (the outgoing call connects
--- OUTGOING_CALL_CONNECT_DELAY_SEC after dialling), so the very same
--- beginPhoneCallMenuFlow path plays greeting -> quest conversation -> menu.
---
--- Only generic hello/hello_in greeting dials are claimed: missed-call callbacks (their conversation
--- carries `phoneMissedCallback`), quest completion calls and every other payload keep their own
--- conversation, and a plain call to a contact without a pending <playerDial> step is untouched.
-- @param table phone runtime questPhone state of the current step
-- @param table caller IANeighbour the step calls
-- @param table|nil conv the step's loaded quest conversation
-- @return boolean true when the dialling call now carries the quest conversation
local function claimContactDialForQuestCall(phone, caller, conv)
	if phone == nil or phone.playerDial ~= true or phone.completed == true or conv == nil then
		return false
	end
	if caller == nil or caller.id == nil or IANeighbours == nil then
		return false
	end
	local payload = IANeighbours._outgoingCallPayload
	if payload == nil or payload.conversation == nil or payload.conversation == conv then
		return false
	end
	if tostring(payload.neighbourId) ~= tostring(caller.id) then
		return false
	end
	if IAConversation == nil or type(IAConversation.isHelloConversationDir) ~= "function" then
		return false
	end
	local genericDir = payload.conversation.conversationDir
	if IAConversation.isHelloConversationDir(genericDir, tostring(caller.id)) ~= true then
		return false
	end
	payload.conversation = conv
	phone.awaitingPlayerDial = false
	phone.dialRequested = true
	debug(string.format("contact-list dial claimed for quest call step=%s character=%s greeting=%s conversation=%s",
		tostring(phone.stepId), tostring(caller.id), tostring(genericDir), tostring(conv.conversationDir)))
	return true
end

function IAQuestMeeting:_syncPhone(runtime, context)
	local phoneIndex, phoneStep = IAQuestMeeting.getPendingStepByType(runtime, "phone_call")
	if phoneIndex == nil then
		discardPhone(runtime, runtime ~= nil and runtime.questPhone or nil)
		return
	end

	local currentIndex = tonumber(runtime.currentStepIndex) or 0
	if phoneStep.background == true then
		-- Background call: rings while the quest is active. When <startAfter> is set, the ring timer
		-- is anchored to that step being reached instead of quest start.
		if type(runtime.isBackgroundStepArmed) == "function" and not runtime:isBackgroundStepArmed(phoneStep) then
			return
		end
	elseif currentIndex < phoneIndex then
		return
	end

	local giver = getQuestGiver(runtime)
	if giver == nil then
		return
	end
	-- R16: a phone step may name the person calling (<character>); without it the giver calls.
	local caller = resolveStepNeighbour(runtime, phoneStep, giver)
	if caller == nil then
		return
	end

	-- Wait for the in-world meeting conversation to close before ringing, so the phone dialog
	-- never stacks on top of the still-open meeting dialog. The quest conversation now lives on
	-- the meeting's "quest" situation (situation.conversation).
	local meeting = runtime.questMeeting
	local meetingConv = meeting ~= nil and meeting.situation ~= nil and meeting.situation.conversation or nil
	if meetingConv ~= nil and meetingConv.dialog ~= nil then
		return
	end

	local phone = runtime.questPhone
	if phone ~= nil and (phone.stepIndex ~= phoneIndex or phone.stepId ~= phoneStep.id) then
		-- The previous call step is done; drop its state (and any dialling call) and arm this step.
		discardPhone(runtime, phone)
		phone = nil
	end
	if phone == nil then
		-- Optional <ringDelay> (real seconds) before the call starts ringing. The timer begins
		-- once the phone step is reached and the on-foot meeting dialog has closed.
		local ringDelay = tonumber(phoneStep.ringDelay) or 0
		phone = {
			stepIndex = phoneIndex,
			stepId = phoneStep.id,
			neighbourId = tostring(caller.id),
			ringAtWallClockSec = getWallClockSec() + ringDelay,
			-- R24: remembered so a plain contact-list dial of this contact can be claimed for the
			-- step's quest conversation (claimContactDialForQuestCall) instead of the smalltalk menu.
			playerDial = phoneStep.playerDial == true,
		}
		runtime.questPhone = phone
		if ringDelay > 0 then
			debug(string.format("phone ring scheduled in %.0fs quest=%s character=%s", ringDelay, tostring(runtime.id), tostring(caller.id)))
		end
	end

	local conv = phone.conversation
	if conv == nil then
		-- Load only: the conversation must NOT start while ringing. IANeighbours starts it
		-- (IANeighbours.answerIncomingPhoneFromPayload) when the player actually answers the call.
		conv = loadStepConversation(phoneStep, caller)
		phone.conversation = conv
	end

	-- R24 / M8: the player dialled this contact from the contact list (generic hello conversation as
	-- the payload) while the <playerDial> step waits — re-point the dial at the quest conversation
	-- before it connects. Runs before `dialling`/`active` are computed, so this frame already sees
	-- the quest conversation as the pending call.
	claimContactDialForQuestCall(phone, caller, conv)

	-- <outgoing>true</outgoing>: the PLAYER calls the step's character. The historical default
	-- (incoming ring) stays unchanged for background reminder calls.
	-- R17: <playerDial>true</playerDial> refines that to "the player presses the phone contact
	-- button" — nothing dials automatically; see getPendingPlayerDial / dialPendingPlayerCall.
	local outing = phoneStep.outgoing == true
	local playerDial = phoneStep.playerDial == true
	local dialling = false
	-- R24: a <playerDial> step dials through the player as well (quest button or contact list), so its
	-- dialling call must be recognised even when <outgoing> is not authored — otherwise `answered`
	-- would never be set for the step conversation.
	if (outing or playerDial) and IANeighbours ~= nil and type(IANeighbours.isOutgoingCallPendingForConversation) == "function" then
		dialling = IANeighbours.isOutgoingCallPendingForConversation(conv) == true
	end
	local ringing = IANeighbours ~= nil and IANeighbours._incomingPhonePayload ~= nil and IANeighbours._incomingPhonePayload.conversation == conv or false
	local active = IANeighbours ~= nil and IANeighbours.activeStandalonePhoneConversation == conv or false

	if active then
		phone.answered = true
	end
	phone.active = (ringing or active or dialling)
	phone.awaitingPlayerDial = playerDial == true and phone.completed ~= true and not dialling and not ringing and not active
	-- Repaint an already open phone screen once when the contact button becomes available (the
	-- player may have opened the phone before the step was armed).
	if phone.awaitingPlayerDial == true and phone.awaitingDialAnnounced ~= true then
		phone.awaitingDialAnnounced = true
		if IAPhoneDialogGUI ~= nil and type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
			IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
		end
	end

	-- Detect the end of the call BEFORE the ring attempt below. Otherwise the frame the call ends
	-- (ringing/dialling/active all false) would re-ring immediately once the retry delay elapsed.
	if phone.completed ~= true and phone.answered == true and not active and not ringing and not dialling then
		phone.completed = true
		phone.active = false
		phone.awaitingPlayerDial = false
		debug(string.format("phone completed quest=%s character=%s", tostring(runtime.id), tostring(caller.id)))
	end

	-- Start the call once the conversation is ready and no call for it is pending, active or done.
	if playerDial then
		-- R17: wait for the player to press the contact button in IAPhoneDialogGUI. No timer, no
		-- automatic dial — the step stays open until the real call happened.
		if phone.awaitingPlayerDial and phone.dialRequested ~= true then
			debug(string.format("phone waiting for player dial quest=%s character=%s", tostring(runtime.id), tostring(caller.id)))
		end
	elseif phone.completed ~= true and conv ~= nil and not ringing and not active and not dialling then
		local now = getWallClockSec()
		if now >= (phone.ringAtWallClockSec or 0)
			and now >= (phone.lastRingAttemptAtWallClockSec or 0) + IAQuestMeeting.PHONE_RETRY_DELAY_SEC then
			phone.lastRingAttemptAtWallClockSec = now
			if outing then
				if IANeighbours ~= nil and type(IANeighbours.startOutgoingQuestCall) == "function" then
					local ok = IANeighbours.startOutgoingQuestCall(caller, conv)
					if ok then
						debug(string.format("phone dialling quest=%s character=%s", tostring(runtime.id), tostring(caller.id)))
					end
				end
			elseif IANeighbours ~= nil and type(IANeighbours.tryShowIncomingPhoneRing) == "function" then
				local ok = IANeighbours.tryShowIncomingPhoneRing(caller, {
					neighbourId = caller.id,
					neighbourName = caller.name,
					conversation = conv,
					skipGlobalInboundWallClock = true,
				})
				if ok then
					debug(string.format("phone ringing quest=%s character=%s", tostring(runtime.id), tostring(caller.id)))
				end
			end
		end
	end
end

--- The active quest runtime whose current phone_call step waits for the player to press the phone
--- contact button (R17 <playerDial>true</playerDial>).
-- @return table|nil { runtime, step, neighbour, conversation, questId, stepId, phone }
function IAQuestMeeting.getPendingPlayerDial()
	-- A call is already running (incoming ring, dialling outgoing call or live conversation):
	-- the contact button must not offer a second dial.
	if IANeighbours ~= nil then
		if IANeighbours._outgoingCallPayload ~= nil
			or IANeighbours._incomingPhonePayload ~= nil
			or IANeighbours.activeStandalonePhoneConversation ~= nil then
			return nil
		end
	end
	local runtimes = nil
	if IANeighbours ~= nil then
		if IANeighbours.questManager ~= nil and type(IANeighbours.questManager.runtimes) == "table" then
			runtimes = IANeighbours.questManager.runtimes
		elseif type(IANeighbours.questRuntimes) == "table" then
			runtimes = IANeighbours.questRuntimes
		end
	end
	if runtimes == nil then
		return nil
	end
	for _, runtime in ipairs(runtimes) do
		if runtime ~= nil and runtime.status == "active" and runtime.definition ~= nil then
			local phoneIndex, phoneStep = IAQuestMeeting.getPendingStepByType(runtime, "phone_call")
			if phoneIndex ~= nil and phoneStep ~= nil and phoneStep.playerDial == true then
				local currentIndex = tonumber(runtime.currentStepIndex) or 0
				local reached = currentIndex >= phoneIndex
				if phoneStep.background == true and type(runtime.isBackgroundStepArmed) == "function" then
					reached = runtime:isBackgroundStepArmed(phoneStep)
				end
				local phone = runtime.questPhone
				if reached and phone ~= nil and tostring(phone.stepId) == tostring(phoneStep.id)
					and phone.completed ~= true then
					local giver = getQuestGiver(runtime)
					local caller = giver ~= nil and resolveStepNeighbour(runtime, phoneStep, giver) or nil
					if caller ~= nil then
						return {
							runtime = runtime,
							step = phoneStep,
							neighbour = caller,
							conversation = phone.conversation,
							questId = runtime.id,
							stepId = phoneStep.id,
							phone = phone,
						}
					end
				end
			end
		end
	end
	return nil
end

--- Player pressed the phone contact button (IAPhoneDialogGUI): start the outgoing quest call for
--- the pending <playerDial> step through the existing outgoing-call flow
--- (IANeighbours.startOutgoingQuestCall -> startOutgoingQuestCompletionCall).
-- @return boolean true when the call started dialling
function IAQuestMeeting.dialPendingPlayerCall()
	local pending = IAQuestMeeting.getPendingPlayerDial()
	if pending == nil or pending.phone == nil then
		return false
	end
	if IANeighbours == nil or type(IANeighbours.startOutgoingQuestCall) ~= "function" then
		return false
	end
	local conv = pending.phone.conversation
	if conv == nil then
		conv = loadStepConversation(pending.step, pending.neighbour)
		pending.phone.conversation = conv
	end
	if conv == nil then
		debug("dial aborted: conversation could not be loaded")
		return false
	end
	local ok = IANeighbours.startOutgoingQuestCall(pending.neighbour, conv)
	pending.phone.dialRequested = ok == true
	if ok then
		pending.phone.awaitingPlayerDial = false
		debug(string.format("player dial quest=%s character=%s", tostring(pending.questId), tostring(pending.neighbour.id)))
	end
	return ok == true
end

--- Idempotent per-frame hook (called by IAQuestManager:update for active runtimes).
function IAQuestMeeting:sync(runtime, context)
	if runtime == nil or runtime.status ~= "active" then
		return
	end
	self:_syncMeeting(runtime, context)
	self:_syncPhone(runtime, context)
end

--- Cleanup when the run ends (completed, failed, reset). Returns the NPC to the situation system.
function IAQuestMeeting:release(runtime, finishState)
	if runtime == nil then
		return
	end

	local giver = getQuestGiver(runtime)
	local meeting = runtime.questMeeting
	-- R16: the meeting NPC may differ from the giver (<character> on the meet step).
	if meeting ~= nil and meeting.giver ~= nil then
		giver = meeting.giver
	end
	if meeting ~= nil and meeting.state ~= "done" and meeting.situation ~= nil then
		-- Keep the NPC for a short grace period after the quest closes instead of despawning
		-- mid-goodbye. The situation teardown is delegated to tickGrace() (called every frame by
		-- IAQuestManager:update), so it also works after the runtime has left "active".
		meeting.graceUntilSec = getWallClockSec() + IAQuestMeeting.MEETING_CLOSE_GRACE_SEC
		meeting.gracePending = true
		IAQuestMeeting._pendingGrace[#IAQuestMeeting._pendingGrace + 1] = {
			giver = giver,
			meeting = meeting,
			untilSec = meeting.graceUntilSec,
		}
		runtime.questMeeting = nil
		debug(string.format("meeting grace scheduled for %.0fs quest=%s character=%s",
			IAQuestMeeting.MEETING_CLOSE_GRACE_SEC, tostring(runtime.id), tostring(giver ~= nil and giver.id or "?")))
	else
		if meeting ~= nil then
			endQuestSituation(giver, meeting)
		end
		runtime.questMeeting = nil
		if giver ~= nil then
			giver.questMeetingConversation = nil
			giver.questMeetingActive = nil
		end
	end

	runtime.questPhone = nil
end

--- Per-frame grace teardown (called by IAQuestManager:update for every frame, also after the run
--- left "active"): once the grace period has elapsed the NPC is released back to normal life.
function IAQuestMeeting:tickGrace()
	local pending = IAQuestMeeting._pendingGrace
	if pending == nil or #pending == 0 then
		return
	end
	local now = getWallClockSec()
	local remaining = {}
	for _, entry in ipairs(pending) do
		if entry ~= nil and entry.meeting ~= nil and entry.meeting.gracePending == true then
			if now >= (entry.untilSec or 0) then
				endQuestSituation(entry.giver, entry.meeting)
				entry.meeting.gracePending = nil
				entry.meeting.state = "done"
				debug("meeting grace elapsed; NPC released")
			else
				remaining[#remaining + 1] = entry
			end
		end
	end
	IAQuestMeeting._pendingGrace = remaining
end

return IAQuestMeeting
