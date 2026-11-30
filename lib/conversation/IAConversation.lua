--
-- IAConversation: loads conversation data from a directory (XML + sound files),
-- builds tree by id/previousId, plays voice via createAndPlayVoiceSample (2D or 3D from NPC), cleans up via deleteVoiceSample.
-- The dialog is the subtitle display: it must stay visible for the entire conversation so the player can read each line.
-- Uses the mod's IAConversationDialog (lib/gui/IAConversationDialog.xml) to avoid conflict with the game's ConversationDialog.
--
IAConversation = {}
IAConversation._mt = Class(IAConversation)

IAConversation.CONVERSATION_DIALOG_NAME = "IAConversationDialog"
--- Pause (ms) after a voice line finishes before the next clip starts (sequential lines in the same conversation).
IAConversation.VOICE_LINE_GAP_MILLISECONDS = 500
--- Read time for a line that has NO playable voice clip (no voice pack, missing file, audio engine
--- refused the sample). R19 replaced the former fixed 15 s hold with a reading speed, so an
--- unvoiced tree (the 39 `hello/` variants) advances at a natural pace instead of stalling.
--- R19 fix: ~95 ms per character (a comfortable reading pace for a full subtitle line), clamped to
--- 2.8 s minimum (so a one-word line does not flash by) and 9 s maximum (so a long paragraph does not
--- stall the tree). With a playable voice clip the clip length is used instead - unchanged.
IAConversation.VOICE_MISSING_READ_MS_PER_CHAR = 95
IAConversation.VOICE_MISSING_READ_MIN_MILLISECONDS = 2800
IAConversation.VOICE_MISSING_READ_MAX_MILLISECONDS = 9000
IAConversation.DEBUG_UI_SOUND = IANeighbours.debug
--- Log ESC/dialog close path: `IAConversationDialog:onClose` and `onExternalDialogClose` (set true to trace).
IAConversation.DEBUG_DIALOG_ON_CLOSE = false
--- Looping ambient noise played for a standalone phone call: starts when the call is answered and stops when it ends (hang_up.ogg). One file is picked at random per call.
IAConversation.PHONE_BACKGROUND_SOUNDS = IAConversationAssets.PHONE_BACKGROUND_SOUNDS
--- Volume for the looping phone background noise. Kept low so NPC voice lines stay clearly audible over it.
IAConversation.PHONE_BACKGROUND_VOLUME = 1
--- Shipped conversation.xml trees live here under the mod directory (`g_currentModDirectory`). Not the dev-only `conversation_generation/` source folder.
IAConversation.MOD_CONVERSATIONS_ROOT = "conversations"
--- Master toggle for "functional" smalltalk menu entries that trigger gameplay actions instead of
-- pure dialogue (e.g. the Mayor's Land Office buy/sell flow). Disabled for now while those
-- features are still being finished; set to true to re-enable them.
IAConversation.ENABLE_FUNCTIONAL_SMALLTALKS = false
--- Goodbye mini-conversations live per character under `conversations/{charId}/goodbye/{1..MAX_GOODBYE_VARIANTS}`.
-- One variant is picked at random when the player clicks Goodbye (see pickRandomGoodbyeDirectory).
IAConversation.MAX_GOODBYE_VARIANTS = 40
--- Greeting mini-conversations live per character under `conversations/{charId}/hello/{1..MAX_HELLO_VARIANTS}`.
-- Every standalone phone call starts with one of them, see
-- IANeighbours.answerIncomingPhoneFromPayload -> IAConversation.beginPhoneCallMenuFlow.
-- `hello/` is the OUTGOING variant (the player calls, the NPC picks up and the player apologises for
-- disturbing); `hello_in/` is the INCOMING variant (the character rang, so the NPC speaks first as the
-- caller). Both share the same slot numbering and are picked by IAConversation.pickGreetingDirectory.
IAConversation.MAX_HELLO_VARIANTS = 40
--- Folder names of the two greeting directions below `conversations/{charId}/`.
IAConversation.HELLO_FOLDER_OUT = "hello"
IAConversation.HELLO_FOLDER_IN = "hello_in"
--- Call directions (same values as IANeighbours.CALL_DIRECTION_*): "in" = the character rang,
--- "out" = the player dialled. No neighbour dependency, so the greeting helpers stay testable.
IAConversation.CALL_DIRECTION_IN = "in"
IAConversation.CALL_DIRECTION_OUT = "out"
--- Character-independent missed-call greeting. Two variants, picked by whether the missed call still
--- has a deliverable concern (R38 / C1): `1` = the concern replays ("Here's what I wanted:"), `2` =
--- nothing left to deliver (short apology, then the normal menu). Played when the player calls back a
--- contact whose ring was not answered. Missing content falls back to `1` and then to the i18n line
--- `gui_phone_missed_callback_greeting` (see buildMissedCallGreetingConversation).
IAConversation.HELLO_MISSED_DIR = "conversations/hello_missed"
--- Reference NPC voice that character-independent content is recorded with (helper/voice_config.json
--- "referenceVoices" variant 1, male in de and en). `helper/generate_conversation_voices.ps1` picks a
--- SINGLE variant per first path folder, so `conversations/hello_missed/<n>/` only ever holds
--- `<lang>_<gender>_1_<entryId>.ogg`. The runtime still resolves the calling character's own voice
--- (neighbour:getVoiceId(), ids 1-21) first and returns to this reference recording when the pack has
--- no clip for that contact (see buildSharedVoicePath / playVoice).
IAConversation.SHARED_VOICE_ID = 1
IAConversation.SHARED_VOICE_GENDER = "male"
--- Character-independent player line for the phone menu entry "How can I help you?"
--- (`conversations/phone_help/{1..MAX_PHONE_HELP_VARIANTS}/conversation.xml`, one player line per
--- variant). Played BEFORE the quest offer tree so pressing that entry behaves like every other menu
--- option: the player speaks first, the NPC answers with the request (see
--- IAConversation:startPhoneQuestOffer). Missing content keeps the old "offer plays immediately"
--- behaviour, so a call never depends on this folder.
IAConversation.PHONE_HELP_DIR = "conversations/phone_help"
IAConversation.MAX_PHONE_HELP_VARIANTS = 3
--- Main-menu option ids that the engine adds to a phone call (R19 / M2). The smalltalk entries keep
-- their `smalltalk:<charId>/<n>` ids; these two are engine-owned:
---   quest_help -> "How can I help you?" (only while a quest of the character is startable)
---   hangup     -> ends the call with hang_up.ogg (in-world conversations keep Goodbye instead)
IAConversation.PHONE_MENU_QUEST_HELP_ID = "quest_help"
IAConversation.PHONE_MENU_HANGUP_ID = "hangup"
--- Per-character shared folder for dynamic voice variable clips (field numbers, hectares, job types).
-- Lives at `conversations/dynamic/<characterId>/<DYNAMIC_SHARED_FOLDER>/` so the same clips can be reused
-- across all dynamic topics for that character without duplicating files per topic folder.
IAConversation.DYNAMIC_SHARED_FOLDER = "shared"
--- Global folder for player-speaker dynamic variable clips: the player voice is the same across all
-- characters (male / voiceId 0), so we store these clips exactly once instead of duplicating them
-- per character. Lives at `conversations/dynamic/<DYNAMIC_PLAYER_FOLDER>/<DYNAMIC_SHARED_FOLDER>/`
-- (e.g. `conversations/dynamic/player/shared/`). The generator helper writes here too; see
-- helper/generate_dynamic_conversation_voices.ps1.
IAConversation.DYNAMIC_PLAYER_FOLDER = "player"
--- [character#index][situationId] = { variantFolderId, ... } — filled by IAXMLHelper:loadConversationsStructureRegistry (character uses XML `index`, not `id`).
IAConversation.situationVariantIds = {}
--- conversation folder name (neighbour.id) → character `index` from conversations-structure.xml (for path lookup).
IAConversation.structureCharacterIndexByFolderId = {}
--- [dynamicCharIndex][topicId] = { variantFolderId, ... } — filled by IAXMLHelper:loadConversationsStructureRegistry from <dynamicConversationsData>.
IAConversation.dynamicSituationVariantIds = {}
--- dynamic conversation folder name (neighbour.id) → character `index` from conversations-structure.xml <dynamicConversationsData>.
IAConversation.structureDynamicCharacterIndexByFolderId = {}

--- Condition evaluators for the smalltalk <conditions> block, keyed by lower-case condition type.
-- Each evaluator receives the parsed condition table { type = string, value = string|nil } and
-- returns a boolean. Register additional types via IAConversation.registerConditionEvaluator.
IAConversation.CONDITION_EVALUATORS = {}

--- Safe i18n text lookup with English fallback.
-- @param key string i18n key (e.g. "ia_landOffice_welcome")
-- @param fallback string English text to use when g_i18n is nil or key is missing
-- @return string localized text
local function _i18n(key, fallback)
	if g_i18n ~= nil and g_i18n.getText ~= nil then
		return g_i18n:getText(key)
	end
	return fallback
end

--- Phone-call flow diagnostics (R19 / M2): printed with `IANeighbours.debug`, and always emitted into
--- the structured test log while a harness scenario runs, so the flow evidence survives with debug off.
-- @param string methodName e.g. "IAConversation:startPhoneQuestOffer"
-- @param string message human-readable line
-- @param string event structured-log event name (category "phone")
-- @param table|nil data extra structured-log fields
local function _logPhoneCall(methodName, message, event, data)
	if IANeighbours ~= nil and IANeighbours.debug == true then
		IAprintDebug(methodName, message, nil, nil, nil)
	end
	if IATestRunner ~= nil and type(IATestRunner.emit) == "function" then
		local payload = { msg = tostring(message or "") }
		if type(data) == "table" then
			for k, v in pairs(data) do
				payload[k] = v
			end
		end
		IATestRunner.emit("phone", event or methodName, payload)
	end
end

function IAConversation.new()
	local self = setmetatable({}, IAConversation._mt)
	self.currentSample = nil
	self.uiSample = nil
	self.phoneBackgroundSample = nil  -- looping ambient noise during a standalone phone call
	self.hasGrantedConversationScore = false
	self.entriesById = {}
	self.entriesByPreviousId = {}
	self.conversationDir = nil  -- mod-relative path, e.g. MOD_CONVERSATIONS_ROOT .. "/27"
	self.playbackQueue = {}     -- ordered list of mod-relative paths to play (sample by sample)
	self.currentId = nil       -- id of current node (single-NPC flow); nil at choice points
	self.nextOptions = nil     -- list of entries when at choice point (player must select)
	self.isChoicePoint = false -- true when nextOptions is set and option view should be shown
	self.pendingAutoAdvance = false -- set when 1:1 playback just finished so situation can advance once
	self.advanceDelay = 0           -- countdown after a line ends; at least VOICE_LINE_GAP_MILLISECONDS before the next voice
	self.dialogController = nil -- set when conversation is active (addMessage)
	self.npcName = "Neighbour" -- sender name for NPC lines
	self.dialog = nil         -- the dialog window (for closing)
	self.situation = nil     -- reference for cleanup (situation.activeDialog/dialogController)
	self.mainMenuOptions = nil  -- pre-loaded at init: { id, text, conversationDir } for smalltalks + Goodbye
	self._mainMenuOptions = nil -- snapshot when main menu is shown (for selectOption lookup)
	self.playedSmalltalkIds = {} -- set of smalltalk option IDs already played in this conversation instance (avoids repeats)
	--- True while the Goodbye farewell conversation plays; ends the dialog instead of returning to the main menu.
	self.pendingGoodbyeClose = false
	--- Last NPC relationship from before the farewell was loaded (farewell loading clears _lastNpcRelationship).
	self._goodbyePriorRelationship = nil
	--- True once a Goodbye farewell has completed. On the next start() this conversation goes straight to the
	-- main menu (smalltalks + Goodbye) instead of replaying the loaded tree (which would be the farewell entries).
	self.farewellCompleted = false
	--- Optional function(entry) -> boolean; false hides player choice lines at choice points.
	self.entryAvailabilityFilter = nil
	-- Optional runtime callbacks: keyed by string entry id (from dynamic / runtime-built trees)
	self.entryPlaybackEndCallbacks = nil
	self.entrySelectImmediateCallbacks = nil
	self._activePlaybackQueueItem = nil
	--- "plus" | "minus" | nil — relationship attribute of the last NPC line shown (goodbye outcome).
	self._lastNpcRelationship = nil
	--- True when started from contract phone (no IASituation); IANeighbours clears active ref on close/stop.
	self.isStandalonePhoneCall = false
	--- R19 / M2 phone-call flow: true while this standalone call uses greeting -> main menu
	--- (smalltalks + "How can I help you?" + "Hang up"). Contract field-mission offers keep it false,
	--- so their tree still hangs up at its end.
	self.phoneMenuEnabled = false
	--- "greeting" | "content" | "menu" — which part of the phone call flow is playing right now.
	self.phoneCallPhase = nil
	--- Payload tree (quest step / offer conversation) that plays after the greeting, snapped up by
	--- captureTree() before the greeting is loaded and restored when the greeting ends.
	self.phonePendingTree = nil
	--- True while the pending tree is the concern of an incoming quest-offer ring (greeting -> concern
	--- -> menu). The end of the greeting logs the concern as phone/call_offer_open and clears it.
	self.phonePendingQuestOffer = false
	--- Quest offer the incoming call was made for (payload.questOffer.questId); preferred when the
	--- player picks "How can I help you?" in the menu.
	self.phonePendingQuestId = nil
	--- Entry id of the engine-injected decline line of the currently open offer tree (nil otherwise).
	self.phoneDeclineEntryId = nil
	--- True once any phone-style line plays (standalone call or "phone" voice effect); used to play the hang-up sound when the call is force-closed (ESC).
	self.isPhoneCallConversation = false
		--- R26 / A3: explicit "this tree is a quest conversation" marker for trees that have no
		--- `conversations/<charId>/quest/<questId>/…` folder (embedded `<offer>`/`<conversationEntries>`).
		--- nil = not set, the loaded directory + situation decide (see isQuestConversation()).
		self.questConversationFlag = nil
		return self
	end

--- Build a display text from embedded quest conversation entries ({ textEn, textDe, text }).
local function IAConversation_pickEmbeddedText(entry)
	local textByCode = {}
	if entry ~= nil then
		if entry.textEn ~= nil and entry.textEn ~= "" then textByCode["en"] = entry.textEn end
		if entry.textDe ~= nil and entry.textDe ~= "" then textByCode["de"] = entry.textDe end
	end
	local fallback = entry ~= nil and (entry.text or (entry.textEn or "")) or ""
	return IAConversation.pickLocalizedText(nil, textByCode, fallback)
end

--- Load a conversation from parsed embedded entries (quest XML <offer>/<conversationEntries>).
--- Mirrors parseConversationXmlToEntryTables: root NPC remap, player root re-parenting, and the
--- same entry fields the runtime consumes (speaker, relationship, startQuest, voice path).
--- @param table entries array of { id, previousId, speaker, textEn, textDe, text, relationship, startQuest }
--- @param string|nil npcName display name for NPC lines (defaults to the current self.npcName)
--- @return boolean true when at least one entry was loaded
function IAConversation:loadFromEntries(entries, npcName)
	if entries == nil then
		return false
	end
	self.entriesById = {}
	self.entriesByPreviousId = {}
	local firstRootNpcIdStr = nil
	for _, e in ipairs(entries) do
		if e ~= nil and e.id ~= nil then
			local speaker = e.speaker ~= nil and string.lower(tostring(e.speaker)) or "npc"
			local previousId = tonumber(e.previousId) or 0
			local skipEntry = false
			if previousId == 0 then
				local role = IAConversation._speakerRole(speaker)
				if role == "npc" then
					if firstRootNpcIdStr ~= nil then
						skipEntry = true
					else
						firstRootNpcIdStr = tostring(e.id)
					end
				elseif role == "player" and firstRootNpcIdStr ~= nil then
					previousId = tonumber(firstRootNpcIdStr)
				end
			end
			if not skipEntry then
				local entry = {
					id = tostring(e.id),
					previousId = previousId,
					speaker = speaker,
					text = IAConversation_pickEmbeddedText(e),
					filename = nil,
					voiceEffect = nil,
					relationship = e.relationship,
				}
				if e.startQuest ~= nil and e.startQuest ~= "" then
					entry.startQuest = e.startQuest
				end
				self.entriesById[entry.id] = entry
				if self.entriesByPreviousId[previousId] == nil then
					self.entriesByPreviousId[previousId] = {}
				end
				table.insert(self.entriesByPreviousId[previousId], entry)
			end
		end
	end
	if npcName ~= nil and npcName ~= "" then
		self.npcName = npcName
	end
	return next(self.entriesById) ~= nil
end

--- Play a short 2D UI sound from the mod folder (best-effort).
function IAConversation:playUiSound(relativePath, volume)
	if IANeighbours == nil or IANeighbours.dir == nil or relativePath == nil or relativePath == "" then
		if IAConversation.DEBUG_UI_SOUND then
			IAprintConsole("IAConversation:playUiSound", "abort (missing baseDir/relativePath): baseDir=" .. tostring(IANeighbours and IANeighbours.dir) .. " path=" .. tostring(relativePath))
		end
		return
	end
	local fileName = Utils.getFilename(relativePath, IANeighbours.dir)
	if fileName == nil or fileName == "" or not fileExists(fileName) then
		if IAConversation.DEBUG_UI_SOUND then
			IAprintDebug("IAConversation:playUiSound", "file missing: " .. tostring(fileName) .. " (rel=" .. tostring(relativePath) .. ")")
		end
		return
	end
	if self.uiSample ~= nil then
		if IAConversation.DEBUG_UI_SOUND then
			IAprintDebug("IAConversation:playUiSound", "deleting previous uiSample=" .. tostring(self.uiSample))
		end
		delete(self.uiSample)
		self.uiSample = nil
	end
	local sample = createSample("IAConversation_ui")
	if sample == nil or sample == 0 then
		if IAConversation.DEBUG_UI_SOUND then
			IAprintConsole("IAConversation:playUiSound", "createSample failed")
		end
		return
	end
	if not loadSample(sample, fileName, false) then
		if IAConversation.DEBUG_UI_SOUND then
			IAprintConsole("IAConversation:playUiSound", "loadSample failed: sample=" .. tostring(sample) .. " file=" .. tostring(fileName))
		end
		delete(sample)
		return
	end
	playSample(sample, 1, volume or 1, 0, 0, 0)
	self.uiSample = sample
	if IAConversation.DEBUG_UI_SOUND then
		IAprintDebug("IAConversation:playUiSound", "playing: sample=" .. tostring(sample) .. " file=" .. tostring(fileName) .. " vol=" .. tostring(volume or 1))
	end
end

--- Start the looping background noise for a standalone phone call (one random file from PHONE_BACKGROUND_SOUNDS).
--- No-op if already playing or if no valid file is found. Stopped by stopPhoneBackgroundSound() when the call ends.
function IAConversation:playPhoneBackgroundSound()
	if self.phoneBackgroundSample ~= nil then
		return
	end
	if IANeighbours == nil or IANeighbours.dir == nil then
		return
	end
	local choices = IAConversation.PHONE_BACKGROUND_SOUNDS
	if choices == nil or #choices == 0 then
		return
	end
	local relativePath = choices[math.random(1, #choices)]
	local fileName = Utils.getFilename(relativePath, IANeighbours.dir)
	if fileName == nil or fileName == "" or not fileExists(fileName) then
		if IAConversation.DEBUG_UI_SOUND then
			IAprintDebug("IAConversation:playPhoneBackgroundSound", "file missing: " .. tostring(fileName) .. " (rel=" .. tostring(relativePath) .. ")")
		end
		return
	end
	local sample = createSample("IAConversation_phone_background")
	if sample == nil or sample == 0 then
		return
	end
	if not loadSample(sample, fileName, false) then
		delete(sample)
		return
	end
	-- 0 loops = repeat the clip until stopPhoneBackgroundSound() deletes it.
	playSample(sample, 0, IAConversation.PHONE_BACKGROUND_VOLUME, 0, 0, 0)
	self.phoneBackgroundSample = sample
	if IAConversation.DEBUG_UI_SOUND then
		IAprintDebug("IAConversation:playPhoneBackgroundSound", "playing: sample=" .. tostring(sample) .. " file=" .. tostring(fileName))
	end
end

--- Stop and release the looping phone-call background noise (best-effort, safe to call when not playing).
function IAConversation:stopPhoneBackgroundSound()
	if self.phoneBackgroundSample ~= nil then
		delete(self.phoneBackgroundSample)
		self.phoneBackgroundSample = nil
	end
end

--- Get opening NPC line from a conversation directory (first root NPC: previousId=0, duplicate root NPCs skipped). Used at init to build main menu labels.
-- @param conversationDir string Mod-relative path, e.g. "conversations/smalltalk/job/farmer/1"
-- @return table|nil { id, text, filename } or nil if not found
function IAConversation.getFirstEntryFromDirectory(conversationDir)
	if IANeighbours.dir == nil or conversationDir == nil or conversationDir == "" then
		return nil
	end
	local xmlPath = Utils.getFilename(conversationDir .. "/conversation.xml", IANeighbours.dir)
	if not fileExists(xmlPath) then
		return nil
	end
	local xmlFile = loadXMLFile("IAConversationFirstEntry", xmlPath)
	if xmlFile == nil then
		return nil
	end
	local rootKey = "conversation"
	local entryIndex = 0
	local firstRootNpcIdStr = nil
	while true do
		local entryKey = rootKey .. ".entry(" .. entryIndex .. ")"
		local id = getXMLString(xmlFile, entryKey .. "#id", nil)
		if id == nil then
			break
		end
		local previousId = getXMLString(xmlFile, entryKey .. "#previousId", "0")
		local speaker = getXMLString(xmlFile, entryKey .. "#speaker", "npc")
		local prevIdNum = tonumber(previousId)
		if prevIdNum == nil then
			prevIdNum = 0
		end
		if prevIdNum == 0 then
			local role = IAConversation._speakerRole(speaker)
			if role == "npc" then
				if firstRootNpcIdStr == nil then
					firstRootNpcIdStr = id
					local text = IAConversation._resolveEntryText(xmlFile, entryKey, nil)
					local filename = getXMLString(xmlFile, entryKey .. "#filename", nil)
					delete(xmlFile)
					return { id = id, text = text or "", filename = filename }
				end
			end
		end
		entryIndex = entryIndex + 1
	end
	delete(xmlFile)
	return nil
end

--- Read the optional top-level <conditions> block of a conversation XML.
-- Layout: <conversation><conditions><condition type="weather" value="sunny"/></conditions>...</conversation>
-- A slot without the block has no conditions (always available).
-- @param number xmlFile handle
-- @return table array of { type = string, value = string|nil }; empty when the block is absent
function IAConversation.readConditionsFromXmlFile(xmlFile)
	local conditions = {}
	if xmlFile == nil then
		return conditions
	end
	local index = 0
	while true do
		local key = "conversation.conditions.condition(" .. index .. ")"
		local condType = getXMLString(xmlFile, key .. "#type", nil)
		if condType == nil or condType == "" then
			break
		end
		table.insert(conditions, {
			type = condType,
			value = getXMLString(xmlFile, key .. "#value", nil)
		})
		index = index + 1
	end
	return conditions
end

--- Read a smalltalk slot in one pass: opening PLAYER line (previousId=0) plus its <conditions>.
-- @param conversationDir string Mod-relative path, e.g. "conversations/18/smalltalk/1"
-- @return table|nil { id, text, filename, conditions = { { type, value }, ... } } or nil if no player-first entry
function IAConversation.readSmalltalkSlot(conversationDir)
	if IANeighbours == nil or IANeighbours.dir == nil or conversationDir == nil or conversationDir == "" then
		return nil
	end
	local xmlPath = Utils.getFilename(conversationDir .. "/conversation.xml", IANeighbours.dir)
	if not fileExists(xmlPath) then
		return nil
	end
	local xmlFile = loadXMLFile("IAConversationSmalltalkSlot", xmlPath)
	if xmlFile == nil then
		return nil
	end
	local conditions = IAConversation.readConditionsFromXmlFile(xmlFile)
	local result = nil
	local entryIndex = 0
	while true do
		local entryKey = "conversation.entry(" .. entryIndex .. ")"
		local id = getXMLString(xmlFile, entryKey .. "#id", nil)
		if id == nil then
			break
		end
		local previousId = getXMLString(xmlFile, entryKey .. "#previousId", "0")
		local speaker = getXMLString(xmlFile, entryKey .. "#speaker", "npc")
		local prevIdNum = tonumber(previousId)
		if prevIdNum == nil then
			prevIdNum = 0
		end
		if prevIdNum == 0 and IAConversation._speakerRole(speaker) == "player" then
			local text = IAConversation._resolveEntryText(xmlFile, entryKey, nil)
			local filename = getXMLString(xmlFile, entryKey .. "#filename", nil)
			result = { id = id, text = text or "", filename = filename, conditions = conditions }
			break
		end
		entryIndex = entryIndex + 1
	end
	delete(xmlFile)
	return result
end

--- Get opening PLAYER line from a conversation directory (first root player entry with previousId=0).
-- Used for smalltalk to have the player initiate the conversation.
-- @param conversationDir string Mod-relative path, e.g. "conversations/18/smalltalk/1"
-- @return table|nil { id, text, filename } or nil if not found
function IAConversation.getFirstPlayerEntryFromDirectory(conversationDir)
	local slot = IAConversation.readSmalltalkSlot(conversationDir)
	if slot == nil then
		return nil
	end
	return { id = slot.id, text = slot.text, filename = slot.filename }
end

--- Register a condition evaluator for the smalltalk <conditions> block.
-- @param string condType condition type (matched case-insensitively)
-- @param function evaluatorFn function(condition) -> boolean
-- @return boolean whether the evaluator was registered
function IAConversation.registerConditionEvaluator(condType, evaluatorFn)
	if condType == nil or condType == "" or type(evaluatorFn) ~= "function" then
		return false
	end
	IAConversation.CONDITION_EVALUATORS[string.lower(tostring(condType))] = evaluatorFn
	return true
end

--- Decide whether one condition is currently satisfied. Unknown types/handler errors fail open (true).
-- @param table|nil condition { type = string, value = string|nil }
-- @return boolean
function IAConversation.isConditionSatisfied(condition)
	if condition == nil or condition.type == nil or condition.type == "" then
		return true
	end
	local key = string.lower(tostring(condition.type))
	local evaluator = IAConversation.CONDITION_EVALUATORS[key]
	if evaluator == nil then
		IAprintDebug("IAConversation.isConditionSatisfied", "unknown condition type='" .. tostring(condition.type) .. "' (fail open)", nil, nil, nil)
		return true
	end
	local ok, result = IAsafeCall("IAConversation.isConditionSatisfied", evaluator, condition)
	if not ok then
		IAprintDebug("IAConversation.isConditionSatisfied", "evaluator error for type='" .. key .. "': " .. tostring(result) .. " (fail open)", nil, nil, nil)
		return true
	end
	local satisfied = result == true
	IAprintDebug("IAConversation.isConditionSatisfied", ("type='%s' value='%s' -> %s"):format(tostring(condition.type), tostring(condition.value), tostring(satisfied)), nil, nil, nil)
	return satisfied
end

--- Decide whether all conditions are satisfied. An empty/nil list means "available".
-- @param table|nil conditions array of { type, value }
-- @return boolean
function IAConversation.areConditionsSatisfied(conditions)
	if conditions == nil then
		return true
	end
	for _, condition in ipairs(conditions) do
		if not IAConversation.isConditionSatisfied(condition) then
			return false
		end
	end
	return true
end

--- True when the current weather is clear/sunny: sun on and neither raining nor hailing.
-- Uses the game's own environment flag (isSunOn) and weather getters; WeatherType/objectIndex are not
-- comparable (forecastItems[].objectIndex is a per-season object index, not the WeatherType enum).
-- @return boolean
function IAConversation.isWeatherSunny()
	local environment = g_currentMission ~= nil and g_currentMission.environment or nil
	local weather = environment ~= nil and environment.weather or nil
	if weather == nil then
		IAprintDebug("IAConversation.isWeatherSunny", "weather nil -> false", nil, nil, nil)
		return false
	end
	if environment.isSunOn == false then
		IAprintDebug("IAConversation.isWeatherSunny", "isSunOn=false -> false", nil, nil, nil)
		return false
	end
	local result = not IAConversation.isWeatherRainingOrHailing()
	IAprintDebug("IAConversation.isWeatherSunny", ("isSunOn=true -> %s"):format(tostring(result)), nil, nil, nil)
	return result
end

--- True when it is currently raining.
-- @return boolean
function IAConversation.isWeatherRaining()
	local environment = g_currentMission ~= nil and g_currentMission.environment or nil
	local weather = environment ~= nil and environment.weather or nil
	if weather == nil or type(weather.getIsRaining) ~= "function" then
		IAprintDebug("IAConversation.isWeatherRaining", ("weather=%s hasGetIsRaining=%s -> false"):format(tostring(weather ~= nil), tostring(weather ~= nil and
			type(weather.getIsRaining))), nil, nil, nil)
		return false
	end
	local ok, raining = IAsafeCall("IAConversation.isWeatherRaining", weather.getIsRaining, weather)
	local result = ok and raining == true
	IAprintDebug("IAConversation.isWeatherRaining", ("getIsRaining() ok=%s raw=%s -> %s"):format(tostring(ok), tostring(raining), tostring(result)), nil, nil, nil)
	return result
end

--- True when it is currently hailing. Uses the game's own weather getter (same object that provides getIsRaining()).
-- @return boolean
function IAConversation.isWeatherHailing()
	local environment = g_currentMission ~= nil and g_currentMission.environment or nil
	local weather = environment ~= nil and environment.weather or nil
	if weather == nil or type(weather.getIsHailing) ~= "function" then
		IAprintDebug("IAConversation.isWeatherHailing", ("weather=%s hasGetIsHailing=%s -> false"):format(tostring(weather ~= nil), tostring(weather ~= nil and
			type(weather.getIsHailing))), nil, nil, nil)
		return false
	end
	local ok, hailing = IAsafeCall("IAConversation.isWeatherHailing", weather.getIsHailing, weather)
	local result = ok and hailing == true
	IAprintDebug("IAConversation.isWeatherHailing", ("getIsHailing() ok=%s raw=%s -> %s"):format(tostring(ok), tostring(hailing), tostring(result)), nil, nil, nil)
	return result
end

--- True when it is raining or hailing. Smalltalk treats rain and hail as the same "wet weather" case.
-- @return boolean
function IAConversation.isWeatherRainingOrHailing()
	local raining = IAConversation.isWeatherRaining()
	local hailing = IAConversation.isWeatherHailing()
	local result = raining or hailing
	IAprintDebug("IAConversation.isWeatherRainingOrHailing", ("raining=%s hailing=%s -> %s"):format(tostring(raining), tostring(hailing), tostring(result)), nil, nil, nil)
	return result
end

--- Built-in "weather" condition evaluator. Supported values: "sunny" (default), "rain"/"raining"/"hail",
-- "dry"/"not_rain"/"not_raining". Rain and hail are treated as the same case. Unknown values fail open.
-- @param table condition { type = "weather", value = string|nil }
-- @return boolean
function IAConversation.conditionWeather(condition)
	local value = condition ~= nil and condition.value or nil
	value = value ~= nil and string.lower(tostring(value)) or "sunny"
	if value == "sunny" then
		local result = IAConversation.isWeatherSunny()
		IAprintDebug("IAConversation.conditionWeather", ("value='sunny' -> %s"):format(tostring(result)), nil, nil, nil)
		return result
	elseif value == "rain" or value == "raining" or value == "hail" then
		local result = IAConversation.isWeatherRainingOrHailing()
		IAprintDebug("IAConversation.conditionWeather", ("value='%s' -> %s"):format(tostring(value), tostring(result)), nil, nil, nil)
		return result
	elseif value == "dry" or value == "not_rain" or value == "not_raining" then
		local result = not IAConversation.isWeatherRainingOrHailing()
		IAprintDebug("IAConversation.conditionWeather", ("value='%s' -> %s"):format(tostring(value), tostring(result)), nil, nil, nil)
		return result
	end
	IAprintDebug("IAConversation.conditionWeather", "unknown weather value='" .. tostring(value) .. "' (fail open)", nil, nil, nil)
	return true
end

IAConversation.registerConditionEvaluator("weather", IAConversation.conditionWeather)

--- Built-in "quest" condition evaluator: `value` is a quest id and the condition is satisfied
-- while that quest can be offered (exists, not completed/failed, vehicles free, start conditions met).
-- Used to show a smalltalk that hands out a quest only while the quest is actually startable.
-- Fails open when no quest manager is available (e.g. test harness) so content is not hidden.
-- @param table condition { type = "quest", value = string|nil quest id }
-- @return boolean
function IAConversation.conditionQuest(condition)
	local questId = condition ~= nil and condition.value or nil
	if questId == nil or questId == "" then
		IAprintDebug("IAConversation.conditionQuest", "no quest id -> true (fail open)", nil, nil, nil)
		return true
	end
	local manager = IANeighbours ~= nil and IANeighbours.questManager or nil
	if manager == nil or type(manager.isQuestStartable) ~= "function" then
		IAprintDebug("IAConversation.conditionQuest", ("no quest manager for '%s' -> true (fail open)"):format(tostring(questId)), nil, nil, nil)
		return true
	end
	local ok, startable = IAsafeCall("IAConversation.conditionQuest", manager.isQuestStartable, manager, questId)
	if not ok then
		IAprintDebug("IAConversation.conditionQuest", ("isQuestStartable error for '%s': %s (fail open)"):format(tostring(questId), tostring(startable)), nil, nil, nil)
		return true
	end
	IAprintDebug("IAConversation.conditionQuest", ("quest '%s' startable -> %s"):format(tostring(questId), tostring(startable)), nil, nil, nil)
	return startable == true
end

IAConversation.registerConditionEvaluator("quest", IAConversation.conditionQuest)

--- In-game month (1..12) used by the `month`/`season` condition evaluators, or nil when the
-- environment is unavailable (the evaluators then fail open). This is the single overridable
-- accessor: tests stub it instead of moving the game clock, and no other code reads the month via
-- getEnvironmentMonth1to12() for conditions.
-- @return number|nil
function IAConversation.getCurrentMonth()
	if type(getEnvironmentMonth1to12) ~= "function" then
		return nil
	end
	local ok, month = IAsafeCall("IAConversation.getEnvironmentMonth1to12", getEnvironmentMonth1to12)
	if not ok or month == nil then
		return nil
	end
	month = tonumber(month)
	if month == nil or month < 1 or month > 12 then
		return nil
	end
	return math.floor(month)
end

--- 3-letter English month abbreviations (lower-case) → month number, for `month` condition values.
IAConversation.MONTH_ABBREVIATIONS = {
	jan = 1, feb = 2, mar = 3, apr = 4, may = 5, jun = 6,
	jul = 7, aug = 8, sep = 9, oct = 10, nov = 11, dec = 12,
}

--- Season → months, as documented in docs/architecture.md.
-- winter 12,1,2 · spring 3,4,5 · summer 6,7,8 · autumn 9,10,11
IAConversation.SEASON_MONTHS = {
	winter = { 12, 1, 2 },
	spring = { 3, 4, 5 },
	summer = { 6, 7, 8 },
	autumn = { 9, 10, 11 },
}

--- Accepted synonyms for a season name ("fall" == "autumn").
IAConversation.SEASON_ALIASES = {
	fall = "autumn",
}

--- Parse a `month` condition value into a set of month numbers.
-- Accepts comma-separated month numbers ("1,2,12") and/or 3-letter English month abbreviations
-- ("jan,feb,dec", case-insensitive), with optional surrounding spaces, plus a single value.
-- @param string|nil value the raw condition value
-- @return table|nil set { [month] = true } or nil when the value cannot be parsed (caller fails open)
function IAConversation.parseMonthSet(value)
	if value == nil then
		return nil
	end
	local text = string.lower(tostring(value))
	local result = {}
	local count = 0
	for token in string.gmatch(text, "[^,]+") do
		local part = string.gsub(token, "^%s*(.-)%s*$", "%1")
		if part ~= "" then
			local month = nil
			local numeric = tonumber(part)
			if numeric ~= nil then
				if numeric == math.floor(numeric) and numeric >= 1 and numeric <= 12 then
					month = math.floor(numeric)
				else
					return nil
				end
			else
				month = IAConversation.MONTH_ABBREVIATIONS[part]
				if month == nil then
					return nil
				end
			end
			if not result[month] then
				result[month] = true
				count = count + 1
			end
		end
	end
	if count == 0 then
		return nil
	end
	return result
end

--- Resolve a `season` condition value to its canonical season name.
-- @param string|nil value "winter"/"spring"/"summer"/"autumn", with "fall" accepted as autumn
-- @return string|nil canonical season name, or nil when unknown (caller fails open)
function IAConversation.resolveSeasonName(value)
	if value == nil then
		return nil
	end
	local name = string.gsub(string.lower(tostring(value)), "^%s*(.-)%s*$", "%1")
	name = IAConversation.SEASON_ALIASES[name] or name
	if IAConversation.SEASON_MONTHS[name] == nil then
		return nil
	end
	return name
end

--- Canonical season name for a month number (1..12), or nil for an invalid month.
-- @param number|nil month
-- @return string|nil
function IAConversation.getSeasonForMonth(month)
	month = tonumber(month)
	if month == nil then
		return nil
	end
	for name, months in pairs(IAConversation.SEASON_MONTHS) do
		for _, m in ipairs(months) do
			if m == month then
				return name
			end
		end
	end
	return nil
end

--- Built-in "month" condition evaluator. `value` is a comma-separated month list, e.g. "1,2,12"
-- or "jan,feb,dec" (also a single value). Satisfied when the current in-game month is in the list.
-- Unknown/unparsable values and a missing month source fail open (true).
-- @param table condition { type = "month", value = string|nil }
-- @return boolean
function IAConversation.conditionMonth(condition)
	local value = condition ~= nil and condition.value or nil
	local months = IAConversation.parseMonthSet(value)
	if months == nil then
		IAprintDebug("IAConversation.conditionMonth", "unknown month value='" .. tostring(value) .. "' (fail open)", nil, nil, nil)
		return true
	end
	local month = IAConversation.getCurrentMonth()
	if month == nil then
		IAprintDebug("IAConversation.conditionMonth", ("no current month for value='%s' (fail open)"):format(tostring(value)), nil, nil, nil)
		return true
	end
	local result = months[month] == true
	IAprintDebug("IAConversation.conditionMonth", ("month=%s value='%s' -> %s"):format(tostring(month), tostring(value), tostring(result)), nil, nil, nil)
	return result
end

IAConversation.registerConditionEvaluator("month", IAConversation.conditionMonth)

--- Built-in "season" condition evaluator. `value` is winter|spring|summer|autumn ("fall" is
-- accepted as a synonym for autumn). Mapping: winter 12,1,2 · spring 3,4,5 · summer 6,7,8 ·
-- autumn 9,10,11. Unknown values and a missing month source fail open (true).
-- @param table condition { type = "season", value = string|nil }
-- @return boolean
function IAConversation.conditionSeason(condition)
	local value = condition ~= nil and condition.value or nil
	local season = IAConversation.resolveSeasonName(value)
	if season == nil then
		IAprintDebug("IAConversation.conditionSeason", "unknown season value='" .. tostring(value) .. "' (fail open)", nil, nil, nil)
		return true
	end
	local month = IAConversation.getCurrentMonth()
	if month == nil then
		IAprintDebug("IAConversation.conditionSeason", ("no current month for value='%s' (fail open)"):format(tostring(value)), nil, nil, nil)
		return true
	end
	local current = IAConversation.getSeasonForMonth(month)
	local result = current == season
	IAprintDebug("IAConversation.conditionSeason", ("month=%s current=%s value='%s' -> %s"):format(tostring(month), tostring(current), tostring(value), tostring(result)), nil, nil, nil)
	return result
end

IAConversation.registerConditionEvaluator("season", IAConversation.conditionSeason)

--- Collect every smalltalk item found on disk for a character, with condition availability.
-- @param charId string|nil the character/neighbour ID; returns an empty list if nil or empty
-- @return table array of { id, text, conversationDir, conditions, available }
function IAConversation.collectSmalltalkItemsForCharacter(charId)
	local items = {}
	if charId == nil or charId == "" then
		return items
	end
	local maxSmalltalks = 20
	local base = IAConversation.MOD_CONVERSATIONS_ROOT .. "/" .. tostring(charId) .. "/smalltalk"
	for n = 1, maxSmalltalks do
		local dir = base .. "/" .. tostring(n)
		local slot = IAConversation.readSmalltalkSlot(dir)
		if slot ~= nil then
			local conditions = slot.conditions or {}
			local available = IAConversation.areConditionsSatisfied(conditions)
			local condDesc = ""
			for _, c in ipairs(conditions) do
				condDesc = condDesc .. ("%s=%s "):format(tostring(c.type or "?"), tostring(c.value or ""))
			end
			if condDesc == "" then
				condDesc = "(none)"
			end
			IAprintDebug(
				"IAConversation.collectSmalltalkItemsForCharacter",
				("slot=%s available=%s conditions=%s text='%s'"):format(
					tostring(n), tostring(available), condDesc,
					tostring(slot.text and slot.text:sub(1, 40) or "")),
				nil, nil, nil)
			table.insert(items, {
				id = "smalltalk:" .. tostring(charId) .. "/" .. tostring(n),
				text = slot.text or "",
				conversationDir = dir,
				conditions = conditions,
				available = available
			})
		end
	end
	return items
end

--- Build main menu options (available smalltalks by character ID + Goodbye) for a given character.
-- Scans conversations/{charId}/smalltalk/{1..20}/ and skips items whose <conditions> are not met.
-- Conditions are evaluated at call time, so weather availability is always current.
-- @param charId string|nil the character/neighbour ID; returns empty options if nil or empty
-- @param excludeIds table|nil set of smalltalk option ids to exclude (e.g. already played this instance)
-- @param includeGoodbye boolean|nil defaults to true; phone calls pass false (they add "Hang up")
-- @return table { { id, text, conversationDir }, ... } with up to 3 random smalltalks and goodbye
function IAConversation.buildSmalltalkOptionsForCharacter(charId, excludeIds, includeGoodbye)
	if charId == nil or charId == "" then
		return {}
	end
	local options = {}
	for _, item in ipairs(IAConversation.collectSmalltalkItemsForCharacter(charId)) do
		if item.available and (excludeIds == nil or not excludeIds[item.id]) then
			table.insert(options, {
				id = item.id,
				text = item.text or "",
				conversationDir = item.conversationDir
			})
		end
	end
	-- Randomly select up to 3 smalltalk options when more than 3 exist
	if #options > 3 then
		-- Fisher-Yates shuffle, then take last 3
		for i = #options, 1, -1 do
			local j = math.random(1, i)
			options[i], options[j] = options[j], options[i]
		end
		options = { options[#options - 2], options[#options - 1], options[#options] }
	end
	-- Add Land Office option for Mayor (character ID 14) — functional smalltalk, gated by flag
	if IAConversation.ENABLE_FUNCTIONAL_SMALLTALKS and charId == "14" then
		table.insert(options, { id = "landOffice", text = _i18n("ia_landOffice_title", "Land Office"), conversationDir = nil })
	end
	if includeGoodbye ~= false then
		-- R26 / A4: Goodbye is the FIRST entry of the menu (it used to be the last one), so leaving
		-- the conversation is always the top row. The smalltalk shuffle above is untouched - the
		-- option is inserted after it, so Goodbye never takes part in the random selection.
		table.insert(options, 1, { id = "goodbye", text = _i18n("ia_goodbye", "Goodbye"), conversationDir = nil })
	end
	local optionIds = {}
	for _, o in ipairs(options) do
		table.insert(optionIds, tostring(o.id))
	end
	IAprintDebug("IAConversation.buildSmalltalkOptionsForCharacter", ("charId=%s options=%s"):format(tostring(charId), table.concat(optionIds, ", ")), nil, nil, nil)
	return options
end

--- First quest of a neighbour that can be started right now (existing offer order of
--- IAQuestManager:getOfferableQuestsForNeighbour, filtered by isQuestStartable).
-- @param table|nil neighbour IANeighbour
-- @param string|nil preferredQuestId quest to pick first (e.g. the one the incoming call offered)
-- @return table|nil IAQuestRuntime
function IAConversation.findStartableQuestForNeighbour(neighbour, preferredQuestId)
	if neighbour == nil or neighbour.id == nil then
		return nil
	end
	local manager = IANeighbours ~= nil and IANeighbours.questManager or nil
	if manager == nil or type(manager.getOfferableQuestsForNeighbour) ~= "function"
		or type(manager.isQuestStartable) ~= "function" then
		return nil
	end
	local candidates = manager:getOfferableQuestsForNeighbour(neighbour) or {}
	if preferredQuestId ~= nil and preferredQuestId ~= "" then
		for _, runtime in ipairs(candidates) do
			if runtime ~= nil and runtime.definition ~= nil and runtime.definition.id ~= nil
				and tostring(runtime.definition.id) == tostring(preferredQuestId)
				and manager:isQuestStartable(runtime.definition.id, neighbour.id) then
				return runtime
			end
		end
	end
	for _, runtime in ipairs(candidates) do
		if runtime ~= nil and runtime.definition ~= nil and runtime.definition.id ~= nil
			and manager:isQuestStartable(runtime.definition.id, neighbour.id) then
			return runtime
		end
	end
	return nil
end

--- Main menu of a standalone phone call (R19 / M2): the character's smalltalks, plus
--- "How can I help you?" while a quest of theirs is startable and "Hang up" instead of Goodbye.
-- Options are rebuilt from disk on every menu open, so weather/quest availability is current.
-- @param table|nil neighbour the called character
-- @param table|nil excludeIds smalltalk ids already played in this call
-- @param string|nil preferredQuestId quest the "help" entry should offer first
-- @return table list of { id, text, conversationDir }
function IAConversation.buildPhoneMainMenuOptions(neighbour, excludeIds, preferredQuestId)
	local charId = neighbour ~= nil and neighbour.id ~= nil and tostring(neighbour.id) or nil
	local options = IAConversation.buildSmalltalkOptionsForCharacter(charId, excludeIds, false)
	local startableQuest = IAConversation.findStartableQuestForNeighbour(neighbour, preferredQuestId)
	if startableQuest ~= nil then
		table.insert(options, {
			id = IAConversation.PHONE_MENU_QUEST_HELP_ID,
			text = _i18n("gui_phone_menu_help", "How can I help you?"),
			conversationDir = nil
		})
	end
	-- R26 / A4: "Hang up" is the phone menu's Goodbye, so it takes the same first slot
	-- (the in-world menu puts Goodbye first, see buildSmalltalkOptionsForCharacter).
	table.insert(options, 1, {
		id = IAConversation.PHONE_MENU_HANGUP_ID,
		text = _i18n("gui_phone_hangup", "Hang up"),
		conversationDir = nil
	})
	local optionIds = {}
	for _, o in ipairs(options) do
		table.insert(optionIds, tostring(o.id))
	end
	IAprintDebug("IAConversation.buildPhoneMainMenuOptions", ("charId=%s quest=%s options=%s"):format(
		tostring(charId), tostring(startableQuest ~= nil and startableQuest.id or "none"),
		table.concat(optionIds, ", ")), nil, nil, nil)
	return options
end

--- Rebuild this conversation's main menu options from disk, re-evaluating weather conditions at call time
-- and excluding smalltalks already played in this conversation instance. Stores the result in
-- self.mainMenuOptions so showMainMenu() always reflects the current weather.
function IAConversation:refreshMainMenuOptions()
	if self.phoneMenuEnabled == true then
		local neighbour = self.neighbour or (self.situation ~= nil and self.situation.neighbour or nil)
		self.mainMenuOptions = IAConversation.buildPhoneMainMenuOptions(neighbour, self.playedSmalltalkIds, self.phonePendingQuestId)
		local optionIds = {}
		local hasHelp, hasHangup = false, false
		for _, o in ipairs(self.mainMenuOptions or {}) do
			table.insert(optionIds, tostring(o.id))
			if o.id == IAConversation.PHONE_MENU_QUEST_HELP_ID then hasHelp = true end
			if o.id == IAConversation.PHONE_MENU_HANGUP_ID then hasHangup = true end
		end
		_logPhoneCall("IAConversation:refreshMainMenuOptions",
			("phone call menu: %s options (%s)"):format(tostring(#(self.mainMenuOptions or {})), table.concat(optionIds, ", ")),
			"call_menu", { optionCount = #(self.mainMenuOptions or {}), optionIds = table.concat(optionIds, ","),
			hasHelp = tostring(hasHelp), hasHangup = tostring(hasHangup) })
		return
	end
	local situation = self.situation
	local neighbour = situation ~= nil and situation.neighbour or nil
	local charId = neighbour ~= nil and neighbour.id ~= nil and tostring(neighbour.id) or nil
	if charId == nil or charId == "" then
		self.mainMenuOptions = {}
		IAprintDebug("IAConversation:refreshMainMenuOptions", "no neighbour/charId -> empty options", nil, nil, nil)
		return
	end
	self.mainMenuOptions = IAConversation.buildSmalltalkOptionsForCharacter(charId, self.playedSmalltalkIds)
	IAprintDebug("IAConversation:refreshMainMenuOptions", ("charId=%s rebuilt %s options"):format(charId, tostring(#self.mainMenuOptions)), nil, nil, nil)
end

--- Collect mod-relative goodbye conversation directories for a character (conversations/{charId}/goodbye/{1..MAX}).
-- Mirrors collectSmalltalkItemsForCharacter: only slots with a conversation.xml on disk are returned.
-- @param charId string|nil the character/neighbour ID; returns an empty list if nil or empty
-- @return table array of mod-relative dirs, e.g. { "conversations/11/goodbye/1", ... }
function IAConversation.collectGoodbyeConversationDirs(charId)
	local dirs = {}
	if IANeighbours == nil or IANeighbours.dir == nil or charId == nil or charId == "" then
		return dirs
	end
	local base = IAConversation.MOD_CONVERSATIONS_ROOT .. "/" .. tostring(charId) .. "/goodbye"
	for n = 1, IAConversation.MAX_GOODBYE_VARIANTS do
		local dir = base .. "/" .. tostring(n)
		if fileExists(Utils.getFilename(dir .. "/conversation.xml", IANeighbours.dir)) then
			table.insert(dirs, dir)
		end
	end
	return dirs
end

--- Pick one random goodbye conversation directory for a character.
-- @param charId string|nil the character/neighbour ID
-- @return string|nil mod-relative dir, or nil when the character has no goodbye variants
function IAConversation.pickRandomGoodbyeDirectory(charId)
	local dirs = IAConversation.collectGoodbyeConversationDirs(charId)
	if #dirs == 0 then
		return nil
	end
	return dirs[math.random(1, #dirs)]
end

--- Collect mod-relative greeting conversation directories for a character
--- (conversations/{charId}/{folderName}/{1..MAX}) with only slots that really have a conversation.xml.
-- Mirrors collectGoodbyeConversationDirs.
-- @param charId string|nil the character/neighbour ID; returns an empty list if nil or empty
-- @param string|nil folderName "hello" (default, outgoing) or "hello_in" (incoming)
-- @return table array of mod-relative dirs, e.g. { "conversations/11/hello/1", ... }
function IAConversation.collectHelloConversationDirs(charId, folderName)
	local dirs = {}
	if IANeighbours == nil or IANeighbours.dir == nil or charId == nil or charId == "" then
		return dirs
	end
	local folder = folderName ~= nil and tostring(folderName) or IAConversation.HELLO_FOLDER_OUT
	local base = IAConversation.MOD_CONVERSATIONS_ROOT .. "/" .. tostring(charId) .. "/" .. folder
	for n = 1, IAConversation.MAX_HELLO_VARIANTS do
		local dir = base .. "/" .. tostring(n)
		if fileExists(Utils.getFilename(dir .. "/conversation.xml", IANeighbours.dir)) then
			table.insert(dirs, dir)
		end
	end
	return dirs
end

--- Pick one greeting conversation directory for a character and call direction (R19).
--- INCOMING call (the character rang and the player answered): `conversations/<id>/hello_in/<n>`, the
--- NPC is the caller. Falls back to `hello/<n>` (outgoing content) and then to nil, so a character
--- without `hello_in` content keeps working exactly as before.
--- OUTGOING call (player dialled from the contact list): `hello/<n>` only.
-- @param string|nil charId character/neighbour id
-- @param string|nil direction IANeighbours.CALL_DIRECTION_IN ("in") or CALL_DIRECTION_OUT ("out"); default "in"
-- @return string|nil dir mod-relative greeting dir
-- @return string|nil source "hello_in" | "hello" (the folder the dir came from)
function IAConversation.pickGreetingDirectory(charId, direction)
	if charId == nil or charId == "" then
		return nil, nil
	end
	local outgoing = direction == IAConversation.CALL_DIRECTION_OUT
	if not outgoing then
		local inDirs = IAConversation.collectHelloConversationDirs(charId, IAConversation.HELLO_FOLDER_IN)
		if #inDirs > 0 then
			return inDirs[math.random(1, #inDirs)], IAConversation.HELLO_FOLDER_IN
		end
	end
	local outDirs = IAConversation.collectHelloConversationDirs(charId, IAConversation.HELLO_FOLDER_OUT)
	if #outDirs > 0 then
		return outDirs[math.random(1, #outDirs)], IAConversation.HELLO_FOLDER_OUT
	end
	return nil, nil
end

--- Pick one random greeting conversation directory for a character (one variant per call).
-- @param string|nil charId the character/neighbour ID
-- @param string|nil direction see pickGreetingDirectory
-- @return string|nil mod-relative dir, or nil when the character has no greeting variants
function IAConversation.pickRandomHelloDirectory(charId, direction)
	local dir = IAConversation.pickGreetingDirectory(charId, direction)
	return dir
end

--- True when a mod-relative conversation dir is one of the character's greeting variants.
-- Accepts both directions (`hello/` and `hello_in/`).
-- @param conversationDir string|nil mod-relative dir, e.g. "conversations/11/hello/2"
-- @param charId string|nil the character/neighbour ID
-- @return boolean
function IAConversation.isHelloConversationDir(conversationDir, charId)
	if conversationDir == nil or charId == nil or charId == "" then
		return false
	end
	local base = IAConversation.MOD_CONVERSATIONS_ROOT .. "/" .. tostring(charId) .. "/"
	local dir = tostring(conversationDir)
	for _, folder in ipairs({ IAConversation.HELLO_FOLDER_OUT, IAConversation.HELLO_FOLDER_IN }) do
		local prefix = base .. folder .. "/"
		if string.sub(dir, 1, #prefix) == prefix then
			return true
		end
	end
	return false
end

--- Collect the mod-relative dirs of the character-independent "How can I help you?" player lines
--- (`conversations/phone_help/{1..MAX_PHONE_HELP_VARIANTS}`), only slots that really have a
--- conversation.xml. Character independent on purpose: the line is the player's, so it is the same
--- sentence for every contact.
-- @return table array of mod-relative dirs, e.g. { "conversations/phone_help/1", ... }
function IAConversation.collectPhoneHelpDirs()
	local dirs = {}
	if IANeighbours == nil or IANeighbours.dir == nil then
		return dirs
	end
	for n = 1, IAConversation.MAX_PHONE_HELP_VARIANTS do
		local dir = IAConversation.PHONE_HELP_DIR .. "/" .. tostring(n)
		if fileExists(Utils.getFilename(dir .. "/conversation.xml", IANeighbours.dir)) then
			table.insert(dirs, dir)
		end
	end
	return dirs
end

--- Pick one of the "How can I help you?" player lines at random (R19 fix: the menu entry speaks
--- before the NPC's offer starts). Mirrors pickGreetingDirectory/MAX_HELLO_VARIANTS.
-- @return string|nil mod-relative dir, nil when no phone_help content is installed
function IAConversation.pickPhoneHelpDirectory()
	local dirs = IAConversation.collectPhoneHelpDirs()
	if #dirs == 0 then
		return nil
	end
	return dirs[math.random(1, #dirs)]
end

--- True when `conversationDir` is one of the phone_help variants (used by the test harness to prove
--- the player line - and not the offer - is the tree that plays first).
-- @param string|nil conversationDir mod-relative dir, e.g. "conversations/phone_help/2"
-- @return boolean
function IAConversation.isPhoneHelpConversationDir(conversationDir)
	if conversationDir == nil then
		return false
	end
	local prefix = IAConversation.PHONE_HELP_DIR .. "/"
	local dir = tostring(conversationDir)
	return string.sub(dir, 1, #prefix) == prefix
end

--- True when a mod-relative conversation dir belongs to a quest conversation, i.e. lives below
--- `conversations/<charId>/quest/<questId>/<step>/` (R26 / A3). Plain conversations — smalltalk,
--- hello/hello_in greetings, goodbye farewells, phone_help, dynamic topics and the per-situation
--- conversations — never match, so their menu behaviour stays untouched.
-- @param string|nil conversationDir e.g. "conversations/1/quest/mary_dinner_together/dinner"
-- @return boolean
function IAConversation.isQuestConversationDir(conversationDir)
	if type(conversationDir) ~= "string" then
		return false
	end
	local dir = conversationDir
	if dir == "" then
		return false
	end
	dir = string.gsub(dir, "\\", "/")
	dir = string.lower(dir)
	dir = string.gsub(dir, "^/+", "")
	dir = string.gsub(dir, "/+$", "")
	if dir == "" then
		return false
	end
	-- Slashes on both ends so a folder that is only "quest/1" matches and "myquest/1" does not.
	return string.find("/" .. dir .. "/", "/quest/", 1, true) ~= nil
end

--- Mark this conversation as a quest conversation (or clear the marker with false). Used where the
--- tree has no quest folder on disk (embedded `<offer>` / `<conversationEntries>` trees). Trees
--- loaded from a directory reset the marker, so the directory decides again (see captureTree /
--- restoreTree, which carry the marker with the tree snapshot).
-- @param boolean isQuest
function IAConversation:setQuestConversation(isQuest)
	self.questConversationFlag = isQuest == true
end

--- True when the tree currently loaded is a quest conversation (R26 / A3): in-world its end closes
--- the dialog instead of opening the smalltalk main menu, and during a standalone phone call it
--- returns to the in-call menu (R37 / A4).
-- Detection order:
--   1. the explicit marker set by setQuestConversation (embedded quest trees),
--   2. the loaded directory (`conversations/<charId>/quest/<questId>/…`),
--   3. an in-world quest situation (`IASituation` config id/type "quest", see IAQuestMeeting),
--      which covers quest step conversations whose entries are embedded in the quest XML.
-- @return boolean
function IAConversation:isQuestConversation()
	if self.questConversationFlag ~= nil then
		return self.questConversationFlag == true
	end
	if IAConversation.isQuestConversationDir(self.conversationDir) then
		return true
	end
	local situation = self.situation
	local config = situation ~= nil and situation.config or nil
	if config ~= nil
		and (tostring(config.id or "") == "quest" or tostring(config.type or "") == "quest") then
		return true
	end
	return false
end

--- Map languageIndex (from g_currentMission.userManager.masterUsers[1].languageIndex) to "de" or "en".
-- FS25 typical mapping: 0 = English, 1 = German, 2 = French, etc.
-- @param languageIndex number
-- @return string "de" or "en"
function IAConversation._languageIndexToCode(languageIndex)
	if languageIndex == nil then
		return "en"
	end
	local idx = tonumber(languageIndex)
	if idx == nil then
		return "en"
	end
	-- 1 = German in FS language list, 0 = English
	if idx == 1 then
		return "de"
	end
	return "en"
end

--- Normalize voice_pack_version.xml#language to "de" or "en"; nil if attribute missing/empty (then game language is used).
-- @param raw string|nil
-- @return string|nil
function IAConversation._normalizeVoicePackLanguage(raw)
	if raw == nil or raw == "" then
		return nil
	end
	local l = string.lower(tostring(raw))
	l = string.match(l, "^%s*(.-)%s*$") or l
	if l == "" then
		return nil
	end
	if string.sub(l, 1, 2) == "de" then
		return "de"
	end
	return "en"
end

--- Get current voice language for file pattern: "de" or "en". Voice pack XML overrides game when loaded.
--- Delegates to `getDisplayLanguageCode` (in IAHelper.lua) so audio paths follow the same
--- game UI language as text and `g_i18n:getText()`-driven variable substitution.
-- @return string
function IAConversation._getVoicePackLanguage()
	if IANeighbours ~= nil and IANeighbours.voicePackLanguage ~= nil and IANeighbours.voicePackLanguage ~= "" and IANeighbours.voicePackLoaded == true then
		return IANeighbours.voicePackLanguage
	end
	return getDisplayLanguageCode()
end

--- Get voice gender for speaker for file pattern: "male" or "female". NPC uses neighbour gender; player is forced to "male" for now.
-- @param string speaker "npc" or "player"
-- @param IANeighbour|nil neighbour neighbour for NPC gender (ignored for player)
-- @return string
function IAConversation._getVoiceGender(speaker, neighbour)
	speaker = speaker and string.lower(tostring(speaker)) or "npc"
	if speaker == "player" then
		-- Player gender detection disabled for now: always use "male" until female player voice files exist.
		-- Re-enable by inspecting g_localPlayer.graphicsComponent.baseStyle.xmlFilename
		-- (contains "playerm" → male, "playerf" → female).
		return "male"
	end
	if neighbour ~= nil and neighbour.gender ~= nil then
		return string.lower(tostring(neighbour.gender))
	end
	return "male"
end

--- Build mod-relative voice file path from conversation dir: {language}_{gender}_{voiceId}_{entryId}.ogg.
-- Player lines use voice id 0. NPC lines use neighbour:getVoiceId().
-- @param self table
-- @param entry table { id, speaker, ... } — entry.id is the conversation XML entry id (last segment of filename).
-- @return string|nil mod-relative path or nil if conversationDir missing
function IAConversation:_getVoicePath(entry)
	if self.conversationDir == nil or entry == nil or entry.id == nil then
		return nil
	end
	local speaker = entry.speaker and string.lower(tostring(entry.speaker)) or "npc"
	local lang = IAConversation._getVoicePackLanguage()
	-- Standalone phone calls have no situation; the caller stores the neighbour directly on the
	-- conversation so the NPC line resolves the correct voice (gender + voice id) instead of the
	-- generic fallback (which has no voice files for most characters -> silent NPC lines).
	local neighbour = self.situation ~= nil and self.situation.neighbour or self.neighbour or nil
	local gender = IAConversation._getVoiceGender(speaker, neighbour)
	local voiceId = 1
	if speaker == "player" then
		voiceId = 0
	elseif neighbour ~= nil and neighbour.getVoiceId ~= nil then
		voiceId = neighbour:getVoiceId()
	end
	local filename = string.format("%s_%s_%d_%s.ogg", lang, gender, voiceId, tostring(entry.id))
	return self.conversationDir .. "/" .. filename
end

--- Mod-relative path of the shared reference recording of the same line, or nil when the path is not
--- a per-character clip. Rewrites `{lang}_{gender}_{voiceId}_{suffix}.ogg` to
--- `{lang}_<SHARED_VOICE_GENDER>_<SHARED_VOICE_ID>_{suffix}.ogg` in the same folder.
--- Character-independent trees (missed-call greeting) exist once but are asked for every contact, so
--- 20 of 21 neighbours would build a filename that was never recorded; playVoice retries with this
--- path instead of playing nothing.
-- @param string|nil relativePath mod-relative clip path, e.g. "conversations/hello_missed/1/de_female_21_2.ogg"
-- @return string|nil fallback path, nil when nothing can be derived
function IAConversation.buildSharedVoicePath(relativePath)
	if relativePath == nil or relativePath == "" then
		return nil
	end
	local dir, name = string.match(tostring(relativePath), "^(.*[/\\])([^/\\]+)$")
	if dir == nil or name == nil then
		return nil
	end
	local stem, ext = string.match(name, "^(.+)%.([Oo][Gg][Gg])$")
	if stem == nil then
		stem, ext = string.match(name, "^(.+)%.([Ww][Aa][Vv])$")
	end
	if stem == nil then
		return nil
	end
	local lang, _gender, voiceId, suffix = string.match(stem, "^(%a+)_(%a+)_(%d+)_(.+)$")
	if lang == nil or voiceId == nil or suffix == nil then
		return nil
	end
	local numericVoiceId = tonumber(voiceId)
	-- 0 is the player voice and SHARED_VOICE_ID is the reference NPC voice: nothing to fall back to.
	if numericVoiceId == nil or numericVoiceId == 0 or numericVoiceId == IAConversation.SHARED_VOICE_ID then
		return nil
	end
	return string.format("%s%s_%s_%d_%s.%s", dir, lang, IAConversation.SHARED_VOICE_GENDER,
		IAConversation.SHARED_VOICE_ID, suffix, ext)
end

--- Pick the subtitle text for the active game UI language from a set of language-coded
--- candidates. `candidates` is an ordered list of language codes (exact code, regional
--- fallback, then "en"); `textByCode` maps code -> resolved text (non-empty). Falls back to
--- `textFallback` (#text) and finally "". The result is sanitized for the bitmap font.
--- Voice pack language affects audio filenames only (`_getVoicePackLanguage`), not which
--- text_<code> attribute is shown — subtitles always follow the game UI language.
-- @param table|nil candidates ordered language codes (defaults to getSubtitleLanguageCandidates())
-- @param table|nil textByCode map language code -> text
-- @param string|nil textFallback generic #text attribute
-- @return string
function IAConversation.pickLocalizedText(candidates, textByCode, textFallback)
	if candidates == nil then
		candidates = getSubtitleLanguageCandidates()
	end
	if textByCode ~= nil then
		for _, code in ipairs(candidates) do
			local t = textByCode[code]
			if t ~= nil and t ~= "" then
				return IAConversation._sanitizeDisplayText(tostring(t))
			end
		end
	end
	if textFallback ~= nil and textFallback ~= "" then
		return IAConversation._sanitizeDisplayText(tostring(textFallback))
	end
	return ""
end

--- Decode the Unicode codepoint from the first byte of a UTF-8 sequence in s.
-- Returns codepoint (decimal number), byteLength. Returns nil, 1 on invalid lead byte.
local function _iaUtf8CodepointAt(s, start)
	local b = string.byte(s, start)
	if b == nil then return nil, 0 end
	if b < 0x80 then return b, 1 end
	if b < 0xC0 then return nil, 1 end
	if b < 0xE0 then
		local b2 = string.byte(s, start + 1)
		if b2 == nil then return nil, 1 end
		return ((b - 0xC0) * 64) + (b2 - 0x80), 2
	end
	if b < 0xF0 then
		local b2 = string.byte(s, start + 1)
		local b3 = string.byte(s, start + 2)
		if b2 == nil or b3 == nil then return nil, 1 end
		return ((b - 0xE0) * 4096) + ((b2 - 0x80) * 64) + (b3 - 0x80), 3
	end
	if b < 0xF8 then
		local b2 = string.byte(s, start + 1)
		local b3 = string.byte(s, start + 2)
		local b4 = string.byte(s, start + 3)
		if b2 == nil or b3 == nil or b4 == nil then return nil, 1 end
		return ((b - 0xF0) * 262144) + ((b2 - 0x80) * 4096) + ((b3 - 0x80) * 64) + (b4 - 0x80), 4
	end
	return nil, 1
end

--- Table of { utf8Bytes, asciiReplacement, label } — ordered so longer patterns match first.
local IA_CONVERSATION_SANITIZE_RULES = {
	{ "\226\128\152", "'",  "U+2018 LEFT SINGLE QUOTATION MARK" },
	{ "\226\128\153", "'",  "U+2019 RIGHT SINGLE QUOTATION MARK" },
	{ "\226\128\156", "\"", "U+201C LEFT DOUBLE QUOTATION MARK" },
	{ "\226\128\157", "\"", "U+201D RIGHT DOUBLE QUOTATION MARK" },
	{ "\226\128\148", "-",  "U+2014 EM DASH" },
	{ "\226\128\147", "-",  "U+2013 EN DASH" },
	{ "\226\128\166", "...","U+2026 HORIZONTAL ELLIPSIS" },
	{ "\226\128\145", "-",  "U+2011 NON-BREAKING HYPHEN" },
	{ "\226\128\162", "-",  "U+2022 BULLET" },
}

--- Replace Unicode typographic characters with ASCII equivalents for font compatibility.
-- The game's bitmap texture fonts only support a limited character set (ASCII + Latin-1).
-- Smart quotes, em dashes, ellipses, and other typographic characters from AI-generated
-- conversation text cause "Character 'XXXX' not found in texture font" warnings and
-- display as missing glyphs. This normalizes them to safe ASCII at the last step before
-- the engine renders the text.
-- When IANeighbours.debug is true, each substitution is logged with the codepoint,
-- hex representation, replacement, and surrounding text context.
-- @param text string
-- @return string
function IAConversation._sanitizeDisplayText(text)
	if text == nil or text == "" then
		return text or ""
	end

	-- Debug pass: scan for non-ASCII characters and report what will be replaced
	if IANeighbours ~= nil and IANeighbours.debug then
		local i = 1
		local len = #text
		while i <= len do
			local cp, clen = _iaUtf8CodepointAt(text, i)
			if cp == nil then
				i = i + 1
			elseif cp < 128 then
				i = i + 1
			else
				-- Look up whether this is a known typographic character
				local matchedLabel = nil
				local matchedReplacement = nil
				for _, rule in ipairs(IA_CONVERSATION_SANITIZE_RULES) do
					if string.sub(text, i, i + #rule[1] - 1) == rule[1] then
						matchedLabel = rule[3]
						matchedReplacement = rule[2]
						clen = #rule[1]
						break
					end
				end
				if matchedLabel ~= nil then
					local hex = string.format("U+%04X", cp)
					local ctxStart = math.max(1, i - 12)
					local ctxEnd = math.min(len, i + clen + 12)
					local context = string.sub(text, ctxStart, ctxEnd)
					IAprintDebug("IAConversation._sanitizeDisplayText", 
						"replacing codepoint " ..
						tostring(cp) .. " (" .. hex .. " / " .. matchedLabel ..
						") → '" .. matchedReplacement .. "'  near: \"" .. context .. "\"")
				end
				i = i + math.max(clen, 1)
			end
		end
	end

	-- Apply all replacements
	for _, rule in ipairs(IA_CONVERSATION_SANITIZE_RULES) do
		text = string.gsub(text, rule[1], rule[2])
	end

	-- Catch-all: strip any remaining 3+ byte UTF-8 sequences that the Latin-1 bitmap font cannot
	-- render (Latin-1 characters are 2-byte sequences C2 80 – C3 BF and are preserved).
	-- Skip this for scripts that legitimately use 3-byte glyphs (CJK / Vietnamese): the game's
	-- active font supports those when the UI language is one of them.
	local displayLang = getDisplayLanguageCode()
	local preserveThreeByte = (displayLang == "jp" or displayLang == "kr" or displayLang == "ct" or displayLang == "vi")
	if not preserveThreeByte then
		text = string.gsub(text, "[\224-\244][\128-\191][\128-\191]+", " ")
	end

	return text
end

--- Resolve display text for an entry: prefer text_<code> by game UI language, fallback to #text_en then #text.
-- @param xmlFile number
-- @param entryKey string e.g. "conversation.entry(0)"
-- @param _conversationInstance table|nil unused, for future use
-- @return string
function IAConversation._resolveEntryText(xmlFile, entryKey, _conversationInstance)
	local candidates = getSubtitleLanguageCandidates()
	local textByCode = {}
	for _, code in ipairs(candidates) do
		local t = getXMLString(xmlFile, entryKey .. "#text_" .. code, "")
		if t ~= nil and t ~= "" then
			textByCode[code] = t
		end
	end
	local textFallback = getXMLString(xmlFile, entryKey .. "#text", "")
	return IAConversation.pickLocalizedText(candidates, textByCode, textFallback)
end

--- Resolve the displayable text for one variable placeholder.
--- Symbolic variables (jobType, vehicleNameWithArticle, extraRefillNote) take their text from
--- the voice catalog per-language attributes (`text_<code>`, falling back to `text` = English);
--- raw-string variables (fieldNumber, fieldNumbers, totalHectares, situationId) substitute
--- their value verbatim.
--- @param string varName placeholder name (case-sensitive, matches variableMap key)
--- @param any value variableMap[varName]
--- @param table|nil voiceCatalog merged catalog (see IANeighbourDynamicConversationData)
--- @param string langCode subtitle language code ("en", "de", "it", ...)
local function resolveVariablePlaceholderText(varName, value, voiceCatalog, langCode)
	if value == nil then
		return ""
	end
	local rawValue = tostring(value)
	if voiceCatalog == nil or voiceCatalog.variables == nil then
		return rawValue
	end
	local entries = voiceCatalog.variables[string.lower(tostring(varName))]
	if entries == nil then
		return rawValue
	end
	local lookupKey = string.lower(rawValue)
	local entry = entries[lookupKey]
	if entry == nil then
		local n = tonumber(rawValue)
		if n ~= nil then
			entry = entries[n]
		end
	end
	if entry == nil then
		return rawValue
	end
	langCode = langCode or "en"
	local catText = entry["text_" .. langCode]
	if catText == nil or catText == "" then
		catText = entry.text
	end
	if catText == nil or catText == "" then
		return rawValue
	end
	return catText
end

--- Replace {key} placeholders in a string. Catalog-backed placeholders pull their text from
--- the voice catalog (per language); raw placeholders substitute their variableMap value.
--- Placeholders whose variableMap value is nil/empty are stripped (replaced with ""), so an
--- optional fragment like " {extraRefillNote}" disappears cleanly when the variable is unset.
--- @param text string|nil source text
--- @param variableMap table|nil map of placeholder name -> value
--- @param voiceCatalog table|nil merged voice catalog
--- @param langCode string subtitle language code ("en", "de", "it", ...)
--- @return string
function IAConversation.applyVariablePlaceholdersToString(text, variableMap, voiceCatalog, langCode)
	if text == nil then
		return ""
	end
	langCode = langCode or "en"
	local s = tostring(text)
	return (s:gsub("%{([%w_]+)%}", function(placeholderName)
		local value = variableMap and variableMap[placeholderName] or nil
		if value == nil or value == "" then
			return ""
		end
		return resolveVariablePlaceholderText(placeholderName, value, voiceCatalog, langCode)
	end))
end

--- Mod-relative shared folder for dynamic variable clips of a given character
-- (e.g. `conversations/dynamic/21/shared`). Returns nil when neighbour/id is missing.
-- @param IANeighbour|nil neighbour
-- @return string|nil
function IAConversation.getDynamicSharedDirForNeighbour(neighbour)
	if neighbour == nil or neighbour.id == nil then
		return nil
	end
	return IAConversation.MOD_CONVERSATIONS_ROOT
		.. "/dynamic/" .. tostring(neighbour.id)
		.. "/" .. IAConversation.DYNAMIC_SHARED_FOLDER
end

--- Mod-relative shared folder for dynamic variable clips spoken by the player.
-- Lives at `conversations/dynamic/player/shared/` (independent of neighbour id) because the
-- player voice is the same across all characters (male / voiceId 0), so a single copy on disk
-- is reused by every dynamic conversation.
-- @return string
function IAConversation.getDynamicPlayerSharedDir()
	return IAConversation.MOD_CONVERSATIONS_ROOT
		.. "/dynamic/" .. IAConversation.DYNAMIC_PLAYER_FOLDER
		.. "/" .. IAConversation.DYNAMIC_SHARED_FOLDER
end

--- Mod-relative per-topic folder for dynamic named/static clips spoken by the player.
-- Derived from the resolved character topic dir by replacing the `<characterId>` segment with
-- `<DYNAMIC_PLAYER_FOLDER>` while preserving any trailing variant subdir, so each variant can
-- have its own player audio recordings. The same player audio is still reused across every
-- neighbour for the same topic+variant combination.
--   conversations/dynamic/18/field_mission_offer            -> conversations/dynamic/player/field_mission_offer
--   conversations/dynamic/18/field_mission_offer/2          -> conversations/dynamic/player/field_mission_offer/2
-- The generator helper writes the corresponding `<lang>_male_0_<suffix>.ogg` files here too;
-- see helper/generate_dynamic_conversation_voices.ps1.
-- @param string|nil resolvedRelDir mod-relative path to the topic folder (or variant subdir)
-- @return string|nil
function IAConversation.getDynamicPlayerTopicDirFromResolvedDir(resolvedRelDir)
	if resolvedRelDir == nil or resolvedRelDir == "" then
		return nil
	end
	-- Expected layout: conversations/dynamic/<charId>/<topic>[/<variant>]. Replace the
	-- <charId> segment with DYNAMIC_PLAYER_FOLDER, preserving any variant subdir that follows.
	--   conversations/dynamic/18/field_mission_offer       -> conversations/dynamic/player/field_mission_offer
	--   conversations/dynamic/18/field_mission_offer/2     -> conversations/dynamic/player/field_mission_offer/2
	local replaced = string.gsub(resolvedRelDir, "^(.-/dynamic/)[^/\\]+", "%1" .. IAConversation.DYNAMIC_PLAYER_FOLDER)
	return replaced
end

--- Mod-relative path for one voice segment clip (same pattern as _getVoicePath but custom suffix stem).
-- @param IANeighbour|nil neighbour
-- @param string conversationDir mod-relative folder containing the ogg
-- @param string suffix filename stem before .ogg (no extension)
-- @param string|nil speaker "player" uses player voice id 0; otherwise neighbour voice id
function IAConversation.buildModRelativeVoiceSegmentPath(neighbour, conversationDir, suffix, speaker)
	if IANeighbours == nil or IANeighbours.dir == nil or conversationDir == nil or suffix == nil or suffix == "" then
		return nil
	end
	speaker = speaker and string.lower(tostring(speaker)) or "npc"
	local lang = IAConversation._getVoicePackLanguage()
	local gender = IAConversation._getVoiceGender(speaker, neighbour)
	local voiceId = 1
	if speaker == "player" then
		voiceId = 0
	elseif neighbour ~= nil and neighbour.getVoiceId ~= nil then
		voiceId = neighbour:getVoiceId()
	end
	-- Suffix is lowercased so paths match files written by helper/generate_dynamic_conversation_voices.ps1
	-- which always saves filenames as <lang>_<gender>_<voiceId>_<suffix>.ogg in lowercase. Without this,
	-- mixed-case segment ids like "dm_jobType" would build "..._dm_jobType.ogg" while disk has "..._dm_jobtype.ogg".
	local suffixLower = string.lower(tostring(suffix))
	local rel = string.format("%s_%s_%d_%s.ogg", lang, gender, voiceId, suffixLower)
	if string.sub(conversationDir, -1) == "/" or string.sub(conversationDir, -1) == "\\" then
		return conversationDir .. rel
	end
	return conversationDir .. "/" .. rel
end

--- Build the voice clip suffix list for one numeric value using the merged FieldNumber catalog.
--- Returns an array (often 1 element) so the conversation engine can queue several clips
--- back-to-back for one logical line. When the value has its own catalog entry the result is
--- the single matching suffix (e.g. 100 -> { "fld_100" }, 50 -> { "fld_50" }). Otherwise the
--- value is decomposed into thousands + hundreds + 1..99 pieces matching the catalog grid
--- (e.g. 245 -> { "fld_200", "fld_45" }, 1234 -> { "fld_1000", "fld_200", "fld_34" }).
--- Values outside [numericMin, numericMax] are clamped first, which keeps the previous behaviour
--- for very large hectare/field numbers that go beyond the catalog (still produce something
--- speakable instead of silence).
local function lookupNumericFieldSuffixes(voiceCatalog, n)
	if voiceCatalog == nil or voiceCatalog.variables == nil then
		return {}
	end
	local entries = voiceCatalog.variables[IANeighbourDynamicConversationData.NUMERIC_CATALOG_KEY]
	if entries == nil then
		return {}
	end
	if n == nil then
		n = voiceCatalog.numericMin
	end
	if n == nil then
		return {}
	end
	if voiceCatalog.numericMin ~= nil and n < voiceCatalog.numericMin then n = voiceCatalog.numericMin end
	if voiceCatalog.numericMax ~= nil and n > voiceCatalog.numericMax then n = voiceCatalog.numericMax end

	local function appendSuffixIfPresent(list, key)
		local entry = entries[key]
		if entry ~= nil and entry.suffix ~= nil and entry.suffix ~= "" then
			table.insert(list, entry.suffix)
			return true
		end
		return false
	end

	-- Exact catalog entry: play a single dedicated clip (1..99, 100, 200, ..., 1000).
	local exact = entries[n]
	if exact ~= nil and exact.suffix ~= nil and exact.suffix ~= "" then
		return { exact.suffix }
	end

	-- No exact entry (e.g. 145, 245, ..., 1234): combine the hundred (and thousand) voice line
	-- with the 1..99 voice line so the playback queue gets one clip per piece, played
	-- back-to-back (multi-segment lines skip the inter-line pause in IAConversation:update).
	local suffixes = {}
	if n >= 1000 then
		local thousands = math.floor(n / 1000) * 1000
		appendSuffixIfPresent(suffixes, thousands)
		n = n - thousands
	end
	if n >= 100 then
		local hundreds = math.floor(n / 100) * 100
		appendSuffixIfPresent(suffixes, hundreds)
		n = n - hundreds
	end
	if n > 0 then
		appendSuffixIfPresent(suffixes, n)
	end
	return suffixes
end

--- Resolve one segment definition into the list of voice clip suffixes to play, in order.
--- Uses a per-character voice catalog (see data/IANeighbourDynamicConversationVoices.xml).
--- segmentDef: { type="static"|"named"|"variable", suffix?, id?, name? }
--- voiceCatalog: { named={}, variables={ [varNameLower]={ [valueKey]={ suffix, text, textDe } } }, numericMin, numericMax }
--- "named" segments use #id directly as the suffix by default (no catalog entry required);
--- a catalog `<named id=".." suffix=".."/>` entry only acts as an optional override.
--- "variable" segments look up the catalog table whose name matches the segment's `name`
--- attribute (case-insensitive). Numeric variables (fieldNumber / fieldNumbers / totalHectares)
--- share the single `<FieldNumber>` table and are clamped into its [numericMin, numericMax] range.
--- Returns an array; the typical static / named / symbolic-variable case is one element, but
--- numeric variables can split into multiple pieces (e.g. 245 -> { "fld_200", "fld_45" }) so
--- the engine plays "two hundred" followed by "forty five" back-to-back as two queued clips
--- of the same logical entry.
function IAConversation.resolveVoiceCatalogSuffixes(segmentDef, variableMap, voiceCatalog)
	if segmentDef == nil then
		return {}
	end
	local typ = string.lower(tostring(segmentDef.type or ""))
	if typ == "static" then
		local suf = segmentDef.suffix
		if suf ~= nil and suf ~= "" then
			return { tostring(suf) }
		end
		return {}
	end
	if typ == "named" then
		local id = segmentDef.id and tostring(segmentDef.id) or ""
		if id == "" then
			return {}
		end
		if voiceCatalog ~= nil and voiceCatalog.named ~= nil then
			local suf = voiceCatalog.named[id]
			if suf ~= nil and suf ~= "" then
				return { tostring(suf) }
			end
		end
		return { id }
	end
	if typ ~= "variable" or voiceCatalog == nil then
		return {}
	end
	local rawName = IAtrim(segmentDef.name)
	if rawName == "" then
		return {}
	end
	local lookupName = string.lower(rawName)
	if IANeighbourDynamicConversationData.NUMERIC_VARIABLE_NAMES[lookupName] then
		local value = variableMap and (variableMap[rawName] or variableMap[lookupName])
		local n = tonumber(value)
		if n ~= nil then
			n = math.floor(n + 0.5)
		end
		return lookupNumericFieldSuffixes(voiceCatalog, n)
	end
	local entries = voiceCatalog.variables and voiceCatalog.variables[lookupName]
	if entries == nil then
		return {}
	end
	local value = variableMap and (variableMap[rawName] or variableMap[lookupName])
	if value == nil or value == "" then
		return {}
	end
	local entry = entries[string.lower(tostring(value))]
	if entry == nil or entry.suffix == nil or entry.suffix == "" then
		return {}
	end
	return { tostring(entry.suffix) }
end

--- Read optional voice segment definitions from conversation.xml under an entry.
function IAConversation.readVoiceSegmentDefsFromXml(xmlFile, entryKey)
	local defs = {}
	local sIndex = 0
	while true do
		local sKey = entryKey .. ".voiceSegments.segment(" .. sIndex .. ")"
		local typ = getXMLString(xmlFile, sKey .. "#type", nil)
		if typ == nil or typ == "" then
			break
		end
		typ = string.lower(IAtrim(typ))
		if typ == "static" then
			table.insert(defs, { type = "static", suffix = getXMLString(xmlFile, sKey .. "#suffix", "") })
		elseif typ == "named" then
			-- Accept #id (canonical) and #name (typo-tolerant: some dynamic conversation XMLs write
			-- `<segment type="named" name="dm_outro"/>` instead of `id="dm_outro"`; both mean the same).
			local namedId = getXMLString(xmlFile, sKey .. "#id", "")
			if namedId == nil or namedId == "" then
				namedId = getXMLString(xmlFile, sKey .. "#name", "")
			end
			table.insert(defs, { type = "named", id = namedId or "" })
		elseif typ == "variable" then
			table.insert(defs, { type = "variable", name = getXMLString(xmlFile, sKey .. "#name", "") })
		end
		sIndex = sIndex + 1
	end
	return defs
end

--- Parse conversation.xml into entry maps (same rules as loadFromDirectory for root NPC / player remap).
-- @param xmlFile number loadXMLFile handle
-- @param string resolvedRelDir mod-relative path to folder containing conversation.xml (used for voice paths)
-- @param table|nil dynamicOpts if set: { variableMap, neighbour, voiceCatalog, callbacksByAction }
-- @return entriesById, entriesByPreviousId, playbackEndCallbacks|nil, selectImmediateCallbacks|nil
function IAConversation.parseConversationXmlToEntryTables(xmlFile, resolvedRelDir, dynamicOpts)
	local entriesById = {}
	local entriesByPreviousId = {}
	local playbackEndCallbacks = nil
	local selectImmediateCallbacks = nil
	if dynamicOpts ~= nil and dynamicOpts.callbacksByAction ~= nil then
		playbackEndCallbacks = {}
		selectImmediateCallbacks = {}
	end

	local rootKey = "conversation"
	local entryIndex = 0
	local firstRootNpcIdStr = nil
	while true do
		local entryKey = rootKey .. ".entry(" .. entryIndex .. ")"
		local id = getXMLString(xmlFile, entryKey .. "#id", nil)
		if id == nil then
			break
		end
		local previousId = getXMLString(xmlFile, entryKey .. "#previousId", "0")
		local speaker = getXMLString(xmlFile, entryKey .. "#speaker", "npc")
		local textResolved
		if dynamicOpts ~= nil and dynamicOpts.variableMap ~= nil then
			local varMap = dynamicOpts.variableMap
			local catalog = dynamicOpts.voiceCatalog
			local candidates = getSubtitleLanguageCandidates()
			local textByCode = {}
			for _, code in ipairs(candidates) do
				local raw = getXMLString(xmlFile, entryKey .. "#text_" .. code, "")
				local resolved = IAConversation.applyVariablePlaceholdersToString(raw, varMap, catalog, code)
				if resolved ~= nil and resolved ~= "" then
					textByCode[code] = resolved
				end
			end
			local textFb = IAConversation.applyVariablePlaceholdersToString(getXMLString(xmlFile, entryKey .. "#text", ""), varMap, catalog, "en")
			textResolved = IAConversation.pickLocalizedText(candidates, textByCode, textFb)
		else
			textResolved = IAConversation._resolveEntryText(xmlFile, entryKey, nil)
		end
		local filename = getXMLString(xmlFile, entryKey .. "#filename", nil)
		local voiceEffect = getXMLString(xmlFile, entryKey .. "#voiceEffect", nil)
		local relationship = getXMLString(xmlFile, entryKey .. "#relationship", nil)
		if relationship ~= nil then
			relationship = string.lower(tostring(relationship))
			if relationship == "" then
				relationship = nil
			end
		end
		-- Optional: start a quest once this line finished playing (see _startQuestFromEntryId).
		local startQuest = IAtrim(getXMLString(xmlFile, entryKey .. "#startQuest", ""))
		local prevIdNum = tonumber(previousId)
		if prevIdNum == nil then
			prevIdNum = 0
		end
		local skipEntry = false
		if prevIdNum == 0 then
			local role = IAConversation._speakerRole(speaker)
			if role == "npc" then
				if firstRootNpcIdStr ~= nil then
					skipEntry = true
				else
					firstRootNpcIdStr = id
				end
			elseif role == "player" then
				-- Only re-parent player entries under the first NPC root when there is one.
				-- Smalltalk / player-first conversations have no NPC root, so keep previousId=0
				-- so startFrom(0) can find the first entry.
				if firstRootNpcIdStr ~= nil then
					prevIdNum = tonumber(firstRootNpcIdStr)
				end
			end
		end
		if not skipEntry then
			local entry = {
				id = id,
				previousId = prevIdNum,
				speaker = speaker and string.lower(speaker) or "npc",
				text = textResolved or "",
				filename = filename,
				voiceEffect = voiceEffect,
				relationship = relationship
			}
			if startQuest ~= "" then
				entry.startQuest = startQuest
			end
			if dynamicOpts ~= nil and dynamicOpts.neighbour ~= nil and dynamicOpts.voiceCatalog ~= nil then
				local segDefs = IAConversation.readVoiceSegmentDefsFromXml(xmlFile, entryKey)
				if #segDefs > 0 then
					local sharedDir = IAConversation.getDynamicSharedDirForNeighbour(dynamicOpts.neighbour)
					local playerSharedDir = IAConversation.getDynamicPlayerSharedDir()
					local playerTopicDir = IAConversation.getDynamicPlayerTopicDirFromResolvedDir(resolvedRelDir)
					local isPlayerEntry = entry.speaker == "player"
					local voiceSegments = {}
					for _, segDef in ipairs(segDefs) do
						local suffixes = IAConversation.resolveVoiceCatalogSuffixes(segDef, dynamicOpts.variableMap, dynamicOpts.voiceCatalog)
						if suffixes ~= nil and #suffixes > 0 then
							-- Variable clips (field numbers, hectares, job types, ...) are reused across topics.
							-- NPC variable clips are kept per-character (different voice / gender / id per neighbour).
							-- Player variable clips are global (same male / voiceId 0 voice for every character)
							-- so they live under a single `conversations/dynamic/player/shared/` folder.
							-- NPC named/static clips stay in the topic folder (per-character voice).
							-- Player named/static clips are identical across all characters that share the
							-- same topic, so they live once under `conversations/dynamic/player/<topic>/`
							-- and are reused by every neighbour at runtime.
							local segDir = resolvedRelDir
							local segType = segDef.type and string.lower(tostring(segDef.type)) or ""
							if segType == "variable" then
								if isPlayerEntry and playerSharedDir ~= nil then
									segDir = playerSharedDir
								elseif sharedDir ~= nil then
									segDir = sharedDir
								end
							elseif isPlayerEntry and playerTopicDir ~= nil and (segType == "named" or segType == "static") then
								segDir = playerTopicDir
							end
							-- One XML <segment> may resolve to several clips (numeric variables above 100
							-- decompose into hundred + 1..99 sub-segments). Push each as its own voice
							-- segment so they queue and play back-to-back as part of the same logical line.
							for _, suf in ipairs(suffixes) do
								local p = IAConversation.buildModRelativeVoiceSegmentPath(dynamicOpts.neighbour, segDir, suf, entry.speaker)
								if p ~= nil then
									IAprintDebug("buildModRelativeVoiceSegmentPath", "p: "..p, nil, nil, nil)
									table.insert(voiceSegments, { path = p })
								end
							end
						end
					end
					if #voiceSegments > 0 then
						entry.voiceSegments = voiceSegments
					end
				end
				local cbEnd = IAtrim(getXMLString(xmlFile, entryKey .. "#callbackOnPlaybackEnd", ""))
				local cbSel = IAtrim(getXMLString(xmlFile, entryKey .. "#callbackOnSelectImmediate", ""))
				-- Expose action names on the entry so entryAvailabilityFilter (e.g. IAMissionBorrow)
				-- can decide per option whether it should be hidden at choice points.
				if cbEnd ~= "" then
					entry.callbackOnPlaybackEnd = cbEnd
				end
				if cbSel ~= "" then
					entry.callbackOnSelectImmediate = cbSel
				end
				if cbEnd ~= "" and dynamicOpts.callbacksByAction ~= nil and dynamicOpts.callbacksByAction[cbEnd] ~= nil then
					playbackEndCallbacks[tostring(id)] = dynamicOpts.callbacksByAction[cbEnd]
				end
				if cbSel ~= "" and dynamicOpts.callbacksByAction ~= nil and dynamicOpts.callbacksByAction[cbSel] ~= nil then
					selectImmediateCallbacks[tostring(id)] = dynamicOpts.callbacksByAction[cbSel]
				end
			end
			entriesById[id] = entry
			if entriesByPreviousId[prevIdNum] == nil then
				entriesByPreviousId[prevIdNum] = {}
			end
			table.insert(entriesByPreviousId[prevIdNum], entry)
		end
		entryIndex = entryIndex + 1
	end

	if playbackEndCallbacks ~= nil and next(playbackEndCallbacks) == nil then
		playbackEndCallbacks = nil
	end
	if selectImmediateCallbacks ~= nil and next(selectImmediateCallbacks) == nil then
		selectImmediateCallbacks = nil
	end
	return entriesById, entriesByPreviousId, playbackEndCallbacks, selectImmediateCallbacks
end

--- Check if a dialog is registered (game Gui uses .guis table, not hasGui).
local function hasGui(gui, name)
	return gui ~= nil and gui.guis ~= nil and gui.guis[name] ~= nil
end

--- Ensure the mod's IAConversationDialog is available (load from mod gui so layout and click work).
-- @return boolean true if the dialog can be shown
function IAConversation.ensureConversationDialogLoaded()
	if hasGui(g_gui, IAConversation.CONVERSATION_DIALOG_NAME) then
		return true
	end
	local baseDir = IANeighbours.dir
	if baseDir == nil then
		if IANeighbours.debug then
			IAprintDebug("IAConversation:ensureConversationDialogLoaded", "IANeighbours.dir is nil")
		end
		return false
	end
	local path = baseDir .. IAConversationAssets.DIALOG_XML
	-- loadGui expects a controller *instance* (it calls controller:addElement(gui)); passing the class causes nil .elements
	local controller = IAConversationDialog.new(g_gui)
	g_gui:loadGui(path, IAConversation.CONVERSATION_DIALOG_NAME, controller, false)
	return hasGui(g_gui, IAConversation.CONVERSATION_DIALOG_NAME)
end

--- Start conversation; show subtitle dialog immediately and keep it visible for the whole conversation.
-- @param previousId number e.g. 0 for start
-- @param npcName string name for NPC lines
-- @param situation IASituation (for setSituation and for clearing activeDialog/dialogController on stop)
function IAConversation:start(previousId, npcName, situation)
	if not IAConversation.ensureConversationDialogLoaded() then
		if IANeighbours.debug then
				IAprintConsole("IAConversation:start", "IAConversationDialog not available")
			end
		return
	end
	self.dialogController = nil
	self.dialog = nil
	self.npcName = npcName and npcName or "Neighbour"
	self.situation = situation
	-- A standalone call is always a phone call; non-standalone conversations become phone calls once a "phone" voice line is queued/played.
	self.isPhoneCallConversation = self.isStandalonePhoneCall == true
	-- Standalone phone call: loop ambient background noise from answer until the call ends (hang_up.ogg).
	if self.isStandalonePhoneCall == true then
		--self:playPhoneBackgroundSound() --disabled for now
	end
	-- After a completed Goodbye the loaded tree is the farewell entries; re-entering should not replay them.
	if self.farewellCompleted then
		-- showMainMenu() rebuilds the options from disk (fresh weather conditions) and excludes played smalltalks.
		self:showMainMenu()
		return
	end
	self:startFrom(previousId)
	--IAprintDebug("IAConversation:start", "previousId=" .. tostring(previousId) .. " npcName=" .. tostring(npcName) .. " situation=" .. tostring(situation))
	if self._lastState then
		--IAprintDebug("IAConversation:start", "_lastState=" .. tostring(self._lastState))
		self:_showDialog(self._lastState)
		-- Start first line playback after dialog is visible so first line appears in UI
		self:_playNextInQueue()
	end
end

--- Show or update the subtitle dialog. Opens at first call, then updates state.messages (current line). Never hidden until stop().
 -- So the dialog does not freeze player controls, we set needInput=false on the dialog target before showDialog (Gui only enters menu context when needInput is nil or true).
-- @param state table with .messages (from _buildStateFromEntries)
function IAConversation:_showDialog(state)
	--IAprintDebug("IAConversation:_showDialog", "state=" .. tostring(state))
	if not IAConversation.ensureConversationDialogLoaded() then
		return
	end
	--IAprintDebug("IAConversation:_showDialog", "self.dialog=" .. tostring(self.dialog))
	if self.dialog == nil then
		--IAprintDebug("IAConversation:_showDialog", "self.dialog is nil")
		local gui = g_gui.guis and g_gui.guis[IAConversation.CONVERSATION_DIALOG_NAME]
		if gui and gui.target then
			gui.target.needInput = false  -- keep player movable while dialog is open
		end
		self.dialog = g_gui:showDialog(IAConversation.CONVERSATION_DIALOG_NAME)
		if self.dialog == nil then
			return
		end
		-- Show mouse cursor and center it so player can click Skip/options while still moving
		if g_inputBinding then
			self._cursorVisibleBeforeDialog = g_inputBinding.getShowMouseCursor and g_inputBinding:getShowMouseCursor()
			--IAprintDebug("IAConversation:_showDialog", "_cursorVisibleBeforeDialog=" .. tostring(self._cursorVisibleBeforeDialog))
			if g_inputBinding.setShowMouseCursor then
				g_inputBinding:setShowMouseCursor(true)
				--IAprintDebug("IAConversation:_showDialog", "setShowMouseCursor true")
			end
		end
		if wrapMousePosition then
			wrapMousePosition(0.5, 0)
		end
		if self.dialog.target ~= nil then
			self.dialogController = self.dialog.target
			if self.dialogController.setSituation and self.situation ~= nil then
				self.dialogController:setSituation(self.situation)
			end
			if self.dialogController.setNpcName then
				self.dialogController:setNpcName(self.npcName)
			end
			if self.dialogController.setDialog then
				self.dialogController:setDialog(self.dialog)
			end
			-- Wire advance: button overlay and conversation box (RoundCorner) so click anywhere on text area advances
			local conversation = self
			local function wireAdvance(element)
				if element then
					element.onClickCallback = function()
						conversation:requestAdvanceToNextLine()
					end
				end
			end
			wireAdvance(self.dialogController.clickToAdvanceButton or (self.dialog.getDescendantByName and self.dialog:getDescendantByName("clickToAdvanceButton")))
		end
		if self.situation ~= nil then
			self.situation.activeDialog = self.dialog
			self.situation.dialogController = self.dialogController
		end
	end
	if state and state.messages then
		self:_applyState(state)
	end
	if state ~= nil then
		self:_updateOptionButtons(state)
		-- Keep self in sync with the dialog state (selectOption passes a partial state without re-running _buildStateFromEntries).
		-- Otherwise self.isChoicePoint stays true after picking an option and requestAdvanceToNextLine() ignores clicks.
		if state.isChoicePoint == true then
			self.isChoicePoint = true
			if state.nextOptions ~= nil then
				self.nextOptions = state.nextOptions
			end
			self.currentId = nil
		elseif state.isChoicePoint == false then
			self.isChoicePoint = false
			self.nextOptions = nil
			if state.currentId ~= nil then
				self.currentId = state.currentId
			else
				self.currentId = nil
			end
		end
	end
end

--- After subtitle dialog closes: we always forced cursor visible for Skip/options — hide for on-foot gameplay.
function IAConversation._hideMouseCursorAfterConversation()
	if g_inputBinding ~= nil and g_inputBinding.setShowMouseCursor then
		--IAprintDebug("IAConversation._hideMouseCursorAfterConversation", "setShowMouseCursor false")
		g_inputBinding:setShowMouseCursor(false)
	end
end

--- Hide the dialog. Only used from stop(); we do not hide between lines (dialog is the subtitle display).
function IAConversation:_hideDialog()
	if self.dialog == nil then
		return
	end
	--IAprintDebug("IAConversation:_hideDialog", "_cursorVisibleBeforeDialog=" .. tostring(self._cursorVisibleBeforeDialog))
	IAConversation._hideMouseCursorAfterConversation()
	self._cursorVisibleBeforeDialog = nil
	g_gui:closeDialog(self.dialog)
	self.dialog = nil
	self.dialogController = nil
	if self.situation ~= nil then
		self.situation.activeDialog = nil
		self.situation.dialogController = nil
	end
end

--- True while IAConversationDialog is shown (in-world or phone); used by IANeighbours.refreshActiveConversationState.
function IAConversation:hasSubtitleDialogOpen()
	return self.dialog ~= nil
end

--- Set the current subtitle line in the dialog (id="textElement"). Tries dialogController.textElement then dialog:getDescendantByName.
function IAConversation:setCurrentSubtitle(text)
	local t = text and tostring(text) or ""
	local textEl = nil
	if self.dialogController ~= nil and self.dialogController.textElement ~= nil then
		textEl = self.dialogController.textElement
	end
	if (textEl == nil or not textEl.setText) and self.dialog ~= nil and self.dialog.getDescendantByName then
		textEl = self.dialog:getDescendantByName("textElement")
	end
	if textEl ~= nil and textEl.setText then
		textEl:setText(t)
	end
	if self.dialogController and self.dialogController.updateTextBoxHeight then
		local choiceFromSituation = self.situation ~= nil and self.situation.isChoicePoint == true and self.situation.nextOptions ~= nil and #self.situation.nextOptions > 0
		local choiceFromSelf = self.isChoicePoint == true and self.nextOptions ~= nil and #self.nextOptions > 0
		self.dialogController:updateTextBoxHeight(choiceFromSituation or choiceFromSelf)
	end
end

--- Set speaker name label (NPC name or "Player") and subtitle text. Call when switching who is speaking.
-- @param speaker string "npc" or "player"
-- @param text string subtitle text
function IAConversation:setCurrentSpeakerAndSubtitle(speaker, text)
	local displayName = self.npcName or "Neighbour"
	if speaker == "player" then
		displayName = "You"
	end
	if self.dialogController ~= nil and self.dialogController.setNpcName then
		self.dialogController:setNpcName(displayName)
	end
	self:setCurrentSubtitle(text)
end

--- Apply state to dialog: set speaker and current subtitle from last message (used when opening/updating dialog state).
function IAConversation:_applyState(state)
	if state == nil then
		return
	end
	if state.messages == nil or #state.messages == 0 then
		-- Player-only choice points leave messages empty; last NPC line was already shown by playback — do not clear.
		if state.isChoicePoint == true then
			return
		end
		self:setCurrentSpeakerAndSubtitle("npc", "")
		return
	end
	local lastMsg = state.messages[#state.messages]
	local speaker = (lastMsg.speaker and string.lower(tostring(lastMsg.speaker))) or "npc"
	self:setCurrentSpeakerAndSubtitle(speaker, lastMsg.text)
end

--- Update option buttons from state: same procedure as IADialogGUI addMessage – clone template into ScrollingLayout, set text, wire click; clear like clearChatHistory.
function IAConversation:_updateOptionButtons(state)
	if self.dialog == nil or self.dialogController == nil then
		return
	end
	local scrollingLayout = self.dialogController.optionsScrollingLayout
	local optionButtonTemplate = self.dialogController.optionButtonTemplate
	local optionBoxBackground = self.dialogController.optionBoxBackground
	if scrollingLayout == nil or optionButtonTemplate == nil then
		return
	end
	-- Clear all option clones (keep only the template), same as IADialogGUI clearChatHistory
	local elementsToRemove = {}
	if scrollingLayout.elements then
		for i = 1, #scrollingLayout.elements do
			local el = scrollingLayout.elements[i]
			if el ~= optionButtonTemplate and (el.id == nil or el.id ~= "optionButtonTemplate") then
				table.insert(elementsToRemove, el)
			end
		end
	end
	for _, el in ipairs(elementsToRemove) do
		if scrollingLayout.removeElement then
			scrollingLayout:removeElement(el)
		else
			el:unlinkElement()
		end
		el:delete()
	end
	if optionButtonTemplate.setVisible then
		optionButtonTemplate:setVisible(false)
	end
	local showOptions = state.isChoicePoint and state.nextOptions and #state.nextOptions > 0
	if optionBoxBackground and optionBoxBackground.setVisible then
		optionBoxBackground:setVisible(showOptions)
	end
	if scrollingLayout.setVisible then
		scrollingLayout:setVisible(showOptions)
	end
	-- Hide Skip button when choices are visible
	local skipBtn = self.dialogController.clickToAdvanceButton
	if skipBtn and skipBtn.setVisible then
		skipBtn:setVisible(not showOptions)
	end
	if showOptions then
		for _, entry in ipairs(state.nextOptions) do
			-- Same procedure as IADialogGUI addMessage: clone template into scrolling layout
			local clone = optionButtonTemplate:clone(scrollingLayout, false, false)
			if clone == nil then
				break
			end
			local entryId = entry.id
			local textEl = clone:getDescendantByName("text")
			if textEl and textEl.setText then
				textEl:setText(entry.text or "")
			end
			local rowBg = clone.elements and clone.elements[1]
			local guiButton = rowBg and rowBg.elements and rowBg.elements[1]
			if guiButton then
				guiButton.optionEntryId = entryId
				if textEl then
					textEl.optionEntryId = entryId
				end
				guiButton.onClickCallback = function(_, index)
					local id = type(index) == "table" and index.optionEntryId or nil
					if id and self.situation and self.situation.selectConversationOption then
						self.situation:selectConversationOption(id)
					elseif id then
						self:selectOption(id)
					end
				end
				-- Grow the green row background and item box to the button's wrapped text height.
				local btnH = guiButton.size and guiButton.size[2]
				if btnH and btnH > 0 then
					local pad = 10 / (g_referenceScreenHeight or 1080)
					if rowBg and rowBg.setSize then
						rowBg:setSize(rowBg.size[1], btnH + pad)
					end
					if clone and clone.setSize then
						clone:setSize(clone.size[1], btnH + 2 * pad)
					end
				end
			end

			clone:setVisible(true)
			if clone.invalidateLayout then
				clone:invalidateLayout()
			end
		end
		if scrollingLayout.invalidateLayout then
			scrollingLayout:invalidateLayout()
		end
		-- Scroll to top so first options are visible (IADialogGUI scrolls to bottom for chat; here we want top)
		if scrollingLayout.scrollTo then
			scrollingLayout:scrollTo(0, true, false)
		end

		self.dialogController:updateTextBoxHeight(showOptions)
	end
end

--- Resolve mod-relative conversation directory: either `.../situation/conversation.xml` (no variant subfolder),
-- or `.../situation/<variant>/` using variant ids from conversations-structure.xml (random pick if several).
-- @param situationBaseDir string Mod-relative path without variant, e.g. "conversations/17/6"
-- @return string|nil resolved mod-relative path, or nil if nothing loadable
function IAConversation.resolveRandomSituationVariantDirectory(situationBaseDir)
	local baseDir = IANeighbours.dir
	if baseDir == nil or situationBaseDir == nil or situationBaseDir == "" then
		return nil
	end
	local legacyPath = Utils.getFilename(situationBaseDir .. "/conversation.xml", baseDir)
	if fileExists(legacyPath) then
		return situationBaseDir
	end
	local norm = string.gsub(situationBaseDir, "\\", "/")
	local root = string.gsub(IAConversation.MOD_CONVERSATIONS_ROOT, "\\", "/")
	local folderCharId, sitId = string.match(norm, "^" .. root .. "/([^/]+)/([^/]+)$")
	if folderCharId ~= nil and sitId ~= nil then
		local structIndex = IAConversation.structureCharacterIndexByFolderId[folderCharId]
		local byChar = structIndex ~= nil and IAConversation.situationVariantIds[structIndex] or nil
		local variantList = byChar ~= nil and byChar[sitId] or nil
		if variantList ~= nil and #variantList > 0 then
			local pick = variantList[math.random(1, #variantList)]
			return situationBaseDir .. "/" .. tostring(pick)
		end
	end
	return nil
end

--- Resolve a random variant using the <dynamicConversationsData> structure registry.
-- Parses "conversations/dynamic/<charId>/<topic>" from baseRelDir, looks up
-- IAConversation.dynamicSituationVariantIds[charIndex][topicId] for registered variant ids,
-- and returns baseRelDir .. "/" .. <pickedVariantId>.
-- Returns nil when no structure entry exists for this char/topic.
-- @param string baseRelDir mod-relative e.g. conversations/dynamic/18/field_mission_offer
-- @return string|nil
function IAConversation.resolveDynamicConversationVariantDirectoryFromStructure(baseRelDir)
	if baseRelDir == nil or baseRelDir == "" then
		return nil
	end
	-- Parse path: conversations/dynamic/<charId>/<topic>
	local norm = string.gsub(baseRelDir, "\\", "/")
	local folderCharId, topicId = string.match(norm, "^conversations/dynamic/([^/]+)/([^/]+)$")
	if folderCharId == nil or topicId == nil then
		return nil
	end
	local structIndex = IAConversation.structureDynamicCharacterIndexByFolderId[folderCharId]
	local byChar = structIndex ~= nil and IAConversation.dynamicSituationVariantIds[structIndex] or nil
	local variantList = byChar ~= nil and byChar[topicId] or nil
	if variantList ~= nil and #variantList > 0 then
		local pick = variantList[math.random(1, #variantList)]
		return baseRelDir .. "/" .. tostring(pick)
	end
	return nil
end

--- Resolve a random variant directory for both static (conversations/{charId}/{situationId}/) and
-- dynamic (conversations/dynamic/{charId}/{topic}/) conversations.
-- Resolution order: 1) flat conversation.xml at baseRelDir, 2) structure registry (conversations-structure.xml),
-- 3) filesystem scan of subfolders 1..40. Auto-detects static vs dynamic from path pattern.
-- @param string baseRelDir mod-relative e.g. "conversations/17/6" or "conversations/dynamic/18/field_mission_offer"
-- @return string|nil resolved mod-relative path with variant, or nil if nothing loadable
function IAConversation._resolveVariantDirectory(baseRelDir)
	local baseDir = IANeighbours.dir
	if baseDir == nil or baseRelDir == nil or baseRelDir == "" then
		return nil
	end
	-- Flat legacy: conversation.xml directly at baseRelDir (no variant subfolder)
	local legacyPath = Utils.getFilename(baseRelDir .. "/conversation.xml", baseDir)
	if fileExists(legacyPath) then
		return baseRelDir
	end
	-- Auto-detect static vs dynamic by path pattern
	local norm = string.gsub(baseRelDir, "\\", "/")
	local isDynamic = string.find(norm, "/dynamic/", 1, true) ~= nil
	-- Try structure registry (zip-safe, from conversations-structure.xml)
	if isDynamic then
		local structResult = IAConversation.resolveDynamicConversationVariantDirectoryFromStructure(baseRelDir)
		if structResult ~= nil then
			return structResult
		end
	else
		-- resolveRandomSituationVariantDirectory handles both flat & registry; re-call after flat check
		local staticResult = IAConversation.resolveRandomSituationVariantDirectory(baseRelDir)
		if staticResult ~= nil and staticResult ~= baseRelDir then
			return staticResult
		end
	end
	-- Common fallback: scan subfolders 1..40 for conversation.xml (legacy filesystem scan)
	local variants = {}
	for i = 1, 40 do
		local sub = baseRelDir .. "/" .. tostring(i)
		local xp = Utils.getFilename(sub .. "/conversation.xml", baseDir)
		if fileExists(xp) then
			table.insert(variants, sub)
		end
	end
	if #variants == 0 then
		return nil
	end
	return variants[math.random(1, #variants)]
end

--- Load conversation from a directory: read conversation.xml, fill entriesById and entriesByPreviousId.
-- When dynamicOpts is provided, enables {placeholder} variable substitution and voiceSegments resolution
-- (unifying the former loadDynamicConversationFromDirectory path into a single loading function).
-- @param conversationDir string Mod-relative path, e.g. "conversations/27" or "conversations/dynamic/18/field_mission_offer"
-- @param pickRandomSituationVariant boolean|nil if true, resolve variant subfolder randomly (auto-detects static vs dynamic)
-- @param dynamicOpts table|nil { variableMap, neighbour, voiceCatalog, callbacksByAction } — nil for static conversations
-- @return boolean success
function IAConversation:loadFromDirectory(conversationDir, pickRandomSituationVariant, dynamicOpts)
	local resolvedDir = conversationDir
	if pickRandomSituationVariant then
		if IANeighbours.debug then
			local tag = dynamicOpts ~= nil and "[dynamic] " or "[situation] "
			IAprintDebug("IAConversation:loadFromDirectory", tag .. "random variant mode, base path: " .. tostring(conversationDir))
		end
		resolvedDir = IAConversation._resolveVariantDirectory(conversationDir)
		if resolvedDir == nil then
			if IANeighbours.debug then
				local tag = dynamicOpts ~= nil and "[dynamic] " or "[situation] "
				IAprintConsole("IAConversation:loadFromDirectory", tag .. "FAILED: no conversation.xml and no structure entry for: " .. tostring(conversationDir))
			end
			return false
		end
		if IANeighbours.debug then
			IAprintDebug("IAConversation:loadFromDirectory", "resolved conversation dir: " .. tostring(resolvedDir))
		end
	else
		if IANeighbours.debug then
			IAprintDebug("IAConversation:loadFromDirectory", "loading: " .. tostring(conversationDir))
		end
	end

	self.conversationDir = resolvedDir
	-- A tree loaded from disk carries its own type: the directory decides (R26 / A3), so a marker
	-- set for a previous embedded tree must not leak into this one.
	self.questConversationFlag = nil
	self.entriesById = {}
	self.entriesByPreviousId = {}
	self.entryPlaybackEndCallbacks = nil
	self.entrySelectImmediateCallbacks = nil
	self._lastNpcRelationship = nil

	local baseDir = IANeighbours.dir
	if baseDir == nil then
		if IANeighbours.debug then
			IAprintConsole("IAConversation:loadFromDirectory", "FAILED: IANeighbours.dir is nil")
		end
		return false
	end
	local xmlPath = Utils.getFilename(resolvedDir .. "/conversation.xml", baseDir)
	if not fileExists(xmlPath) then
		if IANeighbours.debug then
			IAprintConsole("IAConversation:loadFromDirectory", "FAILED: file not found: " .. tostring(xmlPath))
		end
		return false
	end
	if IANeighbours.debug then
		IAprintDebug("IAConversation:loadFromDirectory", "reading XML: " .. tostring(xmlPath))
	end

	local xmlFile = loadXMLFile("IAConversation", xmlPath)
	if xmlFile == nil then
		if IANeighbours.debug then
			IAprintConsole("IAConversation:loadFromDirectory", "FAILED: loadXMLFile returned nil for: " .. tostring(xmlPath))
		end
		return false
	end

	local byId, byPrev, pb, sel = IAConversation.parseConversationXmlToEntryTables(xmlFile, resolvedDir, dynamicOpts)
	self.entriesById = byId
	self.entriesByPreviousId = byPrev
	if dynamicOpts ~= nil then
		self.entryPlaybackEndCallbacks = pb
		self.entrySelectImmediateCallbacks = sel
	end
	delete(xmlFile)
	if IANeighbours.debug then
		local tag = ""
		if dynamicOpts ~= nil then
			tag = "[dynamic] "
		elseif pickRandomSituationVariant then
			tag = "[situation] "
		end
		local cnt = 0
		for _ in pairs(byId) do
			cnt = cnt + 1
		end
		IAprintDebug("IAConversation:loadFromDirectory", tag .. "OK: " .. tostring(cnt) .. " entries | mod-relative dir: " .. tostring(resolvedDir) .. " | xml: " .. tostring(xmlPath))
	end
	return true
end

--- Thin wrapper around loadFromDirectory for backward compatibility. Builds the dynamicOpts table
-- from the individual parameters and delegates to the unified loadFromDirectory.
-- @param conversationBaseDir string e.g. conversations/dynamic/17/field_mission_offer
-- @param pickRandomSituationVariant boolean|nil if true, pick random subfolder with conversation.xml
-- @param IANeighbour neighbour
-- @param table variableMap keys like fieldNumber, jobType, situationId for {placeholder} substitution
-- @param table voiceCatalog merged catalog for this character
-- @param table|nil callbacksByAction maps XML callbackOn* action strings to functions
-- @return boolean success
function IAConversation:loadDynamicConversationFromDirectory(conversationBaseDir, pickRandomSituationVariant, neighbour, variableMap, voiceCatalog, callbacksByAction)
	local dynamicOpts = {
		variableMap = variableMap or {},
		neighbour = neighbour,
		voiceCatalog = voiceCatalog or {},
		callbacksByAction = callbacksByAction
	}
	return self:loadFromDirectory(conversationBaseDir, pickRandomSituationVariant, dynamicOpts)
end

--- Load conversation graph from a flat array of entry tables (no conversation.xml on disk).
-- Builds entriesById and entriesByPreviousId automatically, and registers any
-- callbackOnSelectImmediate / callbackOnPlaybackEnd functions found on entries.
-- Entry shape: { id, previousId, speaker, text, filename?, voiceEffect?, relationship?,
--                callbackOnSelectImmediate?, callbackOnPlaybackEnd? }
-- @param conversationDir string mod-relative base path for voice files, e.g. conversations/dynamic/field_mission
-- @param entries array of entry tables (id auto-assigned when nil, previousId defaults to 0)
function IAConversation:loadFromRuntimeEntries(conversationDir, entries)
	self.conversationDir = conversationDir
	-- Runtime trees have no quest folder; keep an explicit marker set by the caller (R26 / A3).
	self.entriesById = {}
	self.entriesByPreviousId = {}
	self.entryPlaybackEndCallbacks = {}
	self.entrySelectImmediateCallbacks = {}
	self._lastNpcRelationship = nil

	if entries == nil then
		return
	end

	local autoId = 1
	for _, entry in ipairs(entries) do
		if entry.id == nil then
			entry.id = tostring(autoId)
		end
		local idStr = tostring(entry.id)
		self.entriesById[idStr] = entry

		local prevId = tonumber(entry.previousId) or 0
		if self.entriesByPreviousId[prevId] == nil then
			self.entriesByPreviousId[prevId] = {}
		end
		table.insert(self.entriesByPreviousId[prevId], entry)

		if type(entry.callbackOnSelectImmediate) == "function" then
			self.entrySelectImmediateCallbacks[idStr] = entry.callbackOnSelectImmediate
		end
		if type(entry.callbackOnPlaybackEnd) == "function" then
			self.entryPlaybackEndCallbacks[idStr] = entry.callbackOnPlaybackEnd
		end

		autoId = autoId + 1
	end

	-- Clean up empty callback tables so nil checks elsewhere behave identically
	if next(self.entryPlaybackEndCallbacks) == nil then
		self.entryPlaybackEndCallbacks = nil
	end
	if next(self.entrySelectImmediateCallbacks) == nil then
		self.entrySelectImmediateCallbacks = nil
	end

	if IANeighbours.debug then
		local n = 0
		for _ in pairs(self.entriesById) do
			n = n + 1
		end
		IAprintDebug("IAConversation:loadFromRuntimeEntries", "dir=" .. tostring(conversationDir) .. " entries=" .. tostring(n))
	end
end

--- @param callbackMap table|nil maps string entry id -> function(conversation, situation, entryId)
function IAConversation:setEntryPlaybackEndCallbacks(callbackMap)
	self.entryPlaybackEndCallbacks = callbackMap
end

--- Invoked when the player selects this option (before follow-up playback). Same signature as playback-end callbacks.
-- @param callbackMap table|nil maps string entry id -> function(conversation, situation, entryId)
function IAConversation:setEntrySelectImmediateCallbacks(callbackMap)
	self.entrySelectImmediateCallbacks = callbackMap
end

function IAConversation:_invokeEntryPlaybackEndCallback(entryIdStr)
	if entryIdStr == nil then
		return
	end
	-- Declarative quest trigger: an entry with startQuest="<id>" starts that quest here.
	self:_startQuestFromEntryId(entryIdStr)
	if self.entryPlaybackEndCallbacks == nil then
		return
	end
	local cb = self.entryPlaybackEndCallbacks[tostring(entryIdStr)]
	if cb ~= nil then
		local ok, err = IAsafeCall("IAConversation._invokeEntryPlaybackEndCallback", cb,
			self, self.situation, entryIdStr)
		if not ok and IANeighbours ~= nil and IANeighbours.debug then
			IAprintConsole("IAConversation:_invokeEntryPlaybackEndCallback", "ERROR entryId=" .. tostring(entryIdStr) .. " err=" .. tostring(err))
		end
	end
end

--- Start the quest bound to a conversation entry (XML attribute startQuest="<questId>") after its line finished.
-- No-op when the entry has no startQuest or when no quest manager is available.
-- Uses the manager's regular start path so quest start conditions and availability still apply.
-- @param entryIdStr string|number logical entry id that just finished playing
function IAConversation:_startQuestFromEntryId(entryIdStr)
	local entry = self.entriesById and self.entriesById[tostring(entryIdStr)] or nil
	local questId = entry ~= nil and entry.startQuest or nil
	if questId == nil or questId == "" then
		return
	end
	local manager = IANeighbours ~= nil and IANeighbours.questManager or nil
	if manager == nil or type(manager.startQuestById) ~= "function" then
		IAprintDebug("IAConversation:_startQuestFromEntryId", ("no quest manager for '%s' (entry %s)"):format(tostring(questId), tostring(entryIdStr)), nil, nil, nil)
		return
	end
	local ok, started = IAsafeCall("IAConversation._startQuestFromEntryId", manager.startQuestById,
		manager, questId)
	if ok and started == true then
		IAprintDebug("IAConversation:_startQuestFromEntryId", ("started quest '%s' from entry %s"):format(tostring(questId), tostring(entryIdStr)), nil, nil, nil)
	else
		IAprintDebug(
			"IAConversation:_startQuestFromEntryId",
			("quest '%s' not started from entry %s (ok=%s result=%s)"):format(
				tostring(questId), tostring(entryIdStr), tostring(ok), tostring(started)),
			nil, nil, nil)
	end
end

function IAConversation:_invokeEntrySelectImmediateCallback(entryIdStr)
	if entryIdStr == nil or self.entrySelectImmediateCallbacks == nil then
		return
	end
	local cb = self.entrySelectImmediateCallbacks[tostring(entryIdStr)]
	if cb ~= nil then
		local ok, err = IAsafeCall("IAConversation._invokeEntrySelectImmediateCallback", cb,
			self, self.situation, entryIdStr)
		if not ok and IANeighbours ~= nil and IANeighbours.debug then
			IAprintConsole("IAConversation:_invokeEntrySelectImmediateCallback", "ERROR entryId=" .. tostring(entryIdStr) .. " err=" .. tostring(err))
		end
	end
end

--- Remove queued clips for the same logical line (multi-segment voice) from the front of the queue.
function IAConversation:_flushPlaybackQueueForLogicalEntryId(logicalEntryId)
	if logicalEntryId == nil or self.playbackQueue == nil then
		return
	end
	local idStr = tostring(logicalEntryId)
	while #self.playbackQueue > 0 do
		local first = self.playbackQueue[1]
		if first ~= nil and first.logicalEntryId ~= nil and tostring(first.logicalEntryId) == idStr then
			table.remove(self.playbackQueue, 1)
		else
			break
		end
	end
end

function IAConversation:getEntriesByPreviousId(previousId)
	local list = self.entriesByPreviousId[previousId]
	if list == nil then
		return {}
	end
	return list
end

function IAConversation:getEntryById(id)
	return self.entriesById[id]
end

--- "npc" or "player" for alternation rules (anything non-npc counts as player).
function IAConversation._speakerRole(speaker)
	if speaker == nil then
		return nil
	end
	if string.lower(tostring(speaker)) == "npc" then
		return "npc"
	end
	return "player"
end

--- When several branches share the same previousId, keep only lines for the expected next speaker
-- (npc after player, player after npc). Single-branch flows are unchanged.
function IAConversation:_filterEntriesForAlternation(entries, parentSpeaker)
	if entries == nil or #entries <= 1 then
		return entries
	end
	local parentRole = IAConversation._speakerRole(parentSpeaker)
	if parentRole == nil then
		return entries
	end
	local want = (parentRole == "npc") and "player" or "npc"
	local filtered = {}
	for _, e in ipairs(entries) do
		if IAConversation._speakerRole(e.speaker) == want then
			table.insert(filtered, e)
		end
	end
	if #filtered == 0 then
		return entries
	end
	return filtered
end

--- Build state from entries and fill playback queue. One NPC = 1:1 flow; multiple player lines = choice point;
-- multiple NPC lines = pick one at random (variant lines), no option UI.
-- @param entries array of entry tables
-- @param parentSpeaker string|nil speaker of the entry these rows hang off (for multi-option alternation)
-- @return state { messages = {{ speaker, text }}, currentId, nextOptions, isChoicePoint }
function IAConversation:_filterEntriesByAvailability(entries)
	if entries == nil or self.entryAvailabilityFilter == nil then
		return entries
	end
	local filtered = {}
	for _, e in ipairs(entries) do
		local ok = true
		local okCall, res = IAsafeCall("IAConversation._filterEntriesByAvailability",
			self.entryAvailabilityFilter, e)
		if okCall then
			ok = res ~= false
		end
		if ok then
			table.insert(filtered, e)
		end
	end
	if #filtered == 0 then
		return entries
	end
	return filtered
end

function IAConversation:_buildStateFromEntries(entries, parentSpeaker)
	entries = self:_filterEntriesForAlternation(entries, parentSpeaker)
	entries = self:_filterEntriesByAvailability(entries)
	local state = { messages = {}, currentId = nil, nextOptions = nil, isChoicePoint = false }
	if entries == nil or #entries == 0 then
		self.currentId = nil
		self.nextOptions = nil
		self.isChoicePoint = false
		self.playbackQueue = {}
		return state
	end
	-- Several NPC branches after a player line: random variant, same as a single NPC node (no choices for the player).
	if #entries > 1 then
		local allNpc = true
		for _, e in ipairs(entries) do
			if IAConversation._speakerRole(e.speaker) ~= "npc" then
				allNpc = false
				break
			end
		end
		if allNpc then
			return self:_buildStateFromEntries({ entries[math.random(1, #entries)] }, parentSpeaker)
		end
	end
	-- Single entry: never a choice point (only one path). NPC = queue and play; player = just advance to next node.
	if #entries == 1 then
		local e = entries[1]
		state.currentId = e.id
		state.nextOptions = nil
		state.isChoicePoint = false
		self.currentId = e.id
		self.nextOptions = nil
		self.isChoicePoint = false
		if e.speaker == "npc" or e.speaker == "NPC" then
			state.messages = { { speaker = "npc", text = e.text or "" } }
			IAprintDebug("IAConversation:_buildStateFromEntries", ("[single NPC] id=%s speaker=npc text='%s'"):format(tostring(e.id), tostring(e.text and e.text:sub(1, 50) or "")), nil, nil, nil)
			self:_queueNpcEntriesForPlayback({ e })
		else
			-- Single player entry: play player voice (path by pattern), then advance to next node when done
			state.messages = { { speaker = "player", text = e.text or "" } }
			IAprintDebug("IAConversation:_buildStateFromEntries", ("[single PLAYER] id=%s speaker=player text='%s'"):format(tostring(e.id), tostring(e.text and e.text:sub(1, 50) or "")), nil, nil, nil)
			self:_queueNpcEntriesForPlayback({ e })
			if self.currentSample == nil and #(self.playbackQueue or {}) == 0 then
				self.pendingAutoAdvance = true
			end
		end
		return state
	end
	-- Multiple player entries: choice point; optional NPC preview lines (same previousId) play first, then options
	local npcEntries = {}
	for _, e in ipairs(entries) do
		if e and (e.speaker == "npc" or e.speaker == "NPC") and e.text and e.text ~= "" then
			table.insert(state.messages, { speaker = "npc", text = e.text })
			table.insert(npcEntries, e)
		end
	end
	state.currentId = nil
	state.nextOptions = entries
	state.isChoicePoint = true
	self.currentId = nil
	self.nextOptions = entries
	self.isChoicePoint = true
	self:_queueNpcEntriesForPlayback(npcEntries)
	return state
end

--- Internal: fill playback queue from entries (path, effect, speaker, text). Voice path: {lang}_{gender}_{voiceId}_{entryId}.ogg.
-- Entries may set voiceSegments: array of { path, effect?, speaker? } for one subtitle line split into sequential clips.
-- Does not start playing the first line (caller should call _playNextInQueue after dialog is visible for first line to appear).
function IAConversation:_queueNpcEntriesForPlayback(entries)
	IAprintDebug("IAConversation:_queueNpcEntriesForPlayback", ("entries count: %s"):format(tostring(entries and #entries or 0)), nil, nil, nil)
	self.playbackQueue = {}
	if self.conversationDir == nil or entries == nil then
		return
	end
	for _, e in ipairs(entries) do
		if e then
			local text = e.text and tostring(e.text) or ""
			local logicalId = e.id ~= nil and tostring(e.id) or nil
			local speaker = e.speaker
			if e.voiceEffect ~= nil and string.lower(tostring(e.voiceEffect)) == "phone" then
				self.isPhoneCallConversation = true
			end
			if e.speaker == "npc" or e.speaker == "NPC" then
				self._lastNpcRelationship = e.relationship
			end
			if e.voiceSegments ~= nil and #e.voiceSegments > 0 then
				local n = #e.voiceSegments
				for i, seg in ipairs(e.voiceSegments) do
					if seg ~= nil and seg.path ~= nil and seg.path ~= "" then
						table.insert(self.playbackQueue, {
							path = seg.path,
							effect = seg.effect or e.voiceEffect,
							speaker = seg.speaker or speaker,
							text = text,
							logicalEntryId = logicalId,
							isLastSegment = (i == n)
						})
					end
				end
			else
				local path = self:_getVoicePath(e)
				if path then
					table.insert(self.playbackQueue, {
						path = path,
						effect = e.voiceEffect,
						speaker = speaker,
						text = text,
						logicalEntryId = logicalId,
						isLastSegment = true
					})
				end
			end
		end
	end
	IAprintDebug("IAConversation:_queueNpcEntriesForPlayback", ("playbackQueue size: %s"):format(tostring(#self.playbackQueue)), nil, nil, nil)
end

--- Play the next item in the playback queue (subtitle + voice). Call after dialog is shown so first line appears in UI.
function IAConversation:_playNextInQueue()
	if self.playbackQueue == nil or #self.playbackQueue == 0 then
		return
	end
	local item = self.playbackQueue[1]
	IAprintDebug("_playNextInQueue", "item: "..tostring(item.path), nil, nil, nil)
	table.remove(self.playbackQueue, 1)
	self:_playCurrentLine(item)
end

--- Start conversation from a node (e.g. previousId 0 for root). Queues playback; dialog shown only at choice points.
-- @param previousId number e.g. 0 for start
function IAConversation:startFrom(previousId)
	local prevNum = tonumber(previousId)
	if prevNum == nil then
		prevNum = 0
	end
	local entries = self:getEntriesByPreviousId(prevNum)
	IAprintDebug("IAConversation:startFrom", ("previousId=%s entryCount=%s"):format(tostring(prevNum), tostring(#entries)), nil, nil, nil)
	local parentSpeaker = nil
	if prevNum ~= 0 then
		local pe = self:getEntryById(tostring(previousId)) or self:getEntryById(previousId)
		if pe ~= nil then
			parentSpeaker = pe.speaker
		end
	end
	local state = self:_buildStateFromEntries(entries, parentSpeaker)
	self._lastState = state
	IAprintDebug(
		"IAConversation:startFrom",
		("state built: messages=%s isChoicePoint=%s currentId=%s"):format(
			tostring(#(state.messages or {})), tostring(state.isChoicePoint),
			tostring(state.currentId)),
		nil, nil, nil)
end

--- Advance after player chose an option; play chosen option's voice if present, then show follow-up state. Handles main menu: Goodbye and smalltalk selection.
-- @param chosenEntryId string|number id of the chosen entry (from nextOptions[i].id or main menu)
function IAConversation:selectOption(chosenEntryId)
	local idStr = tostring(chosenEntryId)
	-- Phone call menu (R19 / M2): "Hang up" ends the call, "How can I help you?" opens the offer.
	if idStr == IAConversation.PHONE_MENU_HANGUP_ID then
		self._mainMenuOptions = nil
		_logPhoneCall("IAConversation:selectOption", "hang up: the player ended the call", "call_hangup",
			{ phase = tostring(self.phoneCallPhase) })
		-- R19 iteration 8: a farewell tree (conversations/<char>/goodbye/<n>) plays first; the call is
		-- only hung up when that tree ends (or immediately when there is no farewell content).
		self:startPhoneCallGoodbye()
		return
	end
	if idStr == IAConversation.PHONE_MENU_QUEST_HELP_ID then
		self._mainMenuOptions = nil
		self:startPhoneQuestOffer()
		return
	end
	if idStr == "goodbye" then
		-- Play a short farewell conversation (conversations/{charId}/goodbye/{n}) before closing.
		local neighbour = (self.situation ~= nil) and self.situation.neighbour or nil
		local charId = neighbour ~= nil and neighbour.id ~= nil and tostring(neighbour.id) or nil
		local goodbyeDir = IAConversation.pickRandomGoodbyeDirectory(charId)
		if goodbyeDir ~= nil then
			self._mainMenuOptions = nil
			-- loadFromDirectory() clears _lastNpcRelationship, so keep the smalltalk outcome for the score.
			self._goodbyePriorRelationship = self._lastNpcRelationship
			self.pendingGoodbyeClose = true
			IAprintDebug("IAConversation:selectOption", ("[goodbye] playing farewell dir=%s"):format(tostring(goodbyeDir)), nil, nil, nil)
			if self:loadFromDirectory(goodbyeDir) then
				self:startFrom(0)
				if self._lastState then
					self:_showDialog(self._lastState)
				end
				return
			end
			self.pendingGoodbyeClose = false
		end
		-- No farewell variant on disk (or load failed): keep the previous instant-close behavior.
		self:_finalizeGoodbye()
		return
	end
	-- Land Office: build dynamic farmland trade conversation
	if idStr == "landOffice" then
		self._mainMenuOptions = nil
		if IAConversation.DEBUG_UI_SOUND then
			IAprintDebug("IAConversation:selectOption", "landOffice selected ...")
		end
		-- Build runtime entries for the farmland trade flow
		local entries = {}
		local entryId = 1
		-- Stage 1: NPC greeting
		entries[entryId] = { id = entryId, previousId = 0, speaker = "npc", text = _i18n("ia_landOffice_welcome", "Welcome to the Land Office! What can I help you with?") }
		entryId = entryId + 1
		-- Option A: Buy
		entries[entryId] = { id = entryId, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_buy", "I'd like to buy farmland"), callbackOnSelectImmediate = function()
			-- Query buyable farmlands and present as choices
			local buyable = IAFarmlandTrade.getBuyableFarmlands()
			local buyEntries = {}
			local bid = 1
			-- NPC response: list available
			if #buyable == 0 then
				buyEntries[bid] = { id = bid, previousId = 0, speaker = "npc", text = _i18n("ia_landOffice_noFarmlandsAvailable", "Unfortunately there are no farmlands available for purchase right now.") }
				bid = bid + 1
				buyEntries[bid] = { id = bid, previousId = bid-1, speaker = "player", text = _i18n("ia_landOffice_comeBackLater", "I understand. Let me come back later.") }
			else
				buyEntries[bid] = { id = bid, previousId = 0, speaker = "npc", text = _i18n("ia_landOffice_availableFarmlands", "Here are the available farmlands:") }
				bid = bid + 1
				for _, f in ipairs(buyable) do
					local farmlandId = f.id
					local desc = string.format("Farmland #%s - %.1f ha - $%s", tostring(f.id), f.areaInHa, tostring(f.price))
					buyEntries[bid] = { id = bid, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_buyButton", "Buy") .. " " .. desc, callbackOnSelectImmediate = function()
						-- Confirmation stage
						local confirm = {}
						confirm[1] = { id = 1, previousId = 0, speaker = "npc", text = string.format(_i18n("ia_landOffice_confirm_buy", "Are you sure you want to buy %s?"), desc) }
						confirm[2] = { id = 2, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_confirmYes", "Yes, confirm purchase"), callbackOnSelectImmediate = function()
							local success = IAFarmlandTrade.executeBuyTransaction(farmlandId)
							local result = {}
							if success then
								result[1] = { id = 1, previousId = 0, speaker = "npc", text = string.format(_i18n("ia_landOffice_success_buy", "Congratulations! Farmland #%s is now yours."), tostring(farmlandId)) }
							else
								result[1] = { id = 1, previousId = 0, speaker = "npc", text = _i18n("ia_landOffice_transactionFailed", "I'm sorry, the transaction could not be completed.") }
							end
							result[2] = { id = 2, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_thankYou", "Thank you!") }
							self:loadFromRuntimeEntries(nil, result)
							self:startFrom(0)
							if self._lastState then self:_showDialog(self._lastState) end
						end }
						confirm[3] = { id = 3, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_cancel", "No, cancel") }
						self:loadFromRuntimeEntries(nil, confirm)
						self:startFrom(0)
						if self._lastState then self:_showDialog(self._lastState) end
					end }
					bid = bid + 1
				end
				buyEntries[bid] = { id = bid, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_goBack", "Never mind, go back") }
			end
			self:loadFromRuntimeEntries(nil, buyEntries)
			self:startFrom(0)
			if self._lastState then self:_showDialog(self._lastState) end
		end }
		entryId = entryId + 1
		-- Option B: Sell
		entries[entryId] = { id = entryId, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_sell", "I'd like to sell farmland"), callbackOnSelectImmediate = function()
			local sellable = IAFarmlandTrade.getSellableFarmlands()
			local sellEntries = {}
			local sid = 1
			if #sellable == 0 then
				sellEntries[sid] = { id = sid, previousId = 0, speaker = "npc", text = _i18n("ia_landOffice_noFarmlands", "You don't currently own any farmlands to sell.") }
				sid = sid + 1
				sellEntries[sid] = { id = sid, previousId = sid-1, speaker = "player", text = _i18n("ia_landOffice_alrightThanks", "Alright, thanks.") }
			else
				sellEntries[sid] = { id = sid, previousId = 0, speaker = "npc", text = _i18n("ia_landOffice_yourFarmlands", "Here are the farmlands you own:") }
				sid = sid + 1
				for _, f in ipairs(sellable) do
					local farmlandId = f.id
					local desc = string.format("Farmland #%s - %.1f ha - $%s", tostring(f.id), f.areaInHa, tostring(f.sellPrice))
					sellEntries[sid] = { id = sid, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_sellButton", "Sell") .. " " .. desc, callbackOnSelectImmediate = function()
						local confirm = {}
						confirm[1] = { id = 1, previousId = 0, speaker = "npc", text = string.format(_i18n("ia_landOffice_confirm_sell", "Are you sure you want to sell %s?"), desc) }
						confirm[2] = { id = 2, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_confirmYesSell", "Yes, confirm sale"), callbackOnSelectImmediate = function()
							local success = IAFarmlandTrade.executeSellTransaction(farmlandId)
							local result = {}
							if success then
								result[1] = { id = 1, previousId = 0, speaker = "npc", text = string.format(_i18n("ia_landOffice_success_sell", "Done! Farmland #%s has been sold."), tostring(farmlandId)) }
							else
								result[1] = { id = 1, previousId = 0, speaker = "npc", text = _i18n("ia_landOffice_transactionFailed", "I'm sorry, the transaction could not be completed.") }
							end
							result[2] = { id = 2, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_thankYou", "Thank you!") }
							self:loadFromRuntimeEntries(nil, result)
							self:startFrom(0)
							if self._lastState then self:_showDialog(self._lastState) end
						end }
						confirm[3] = { id = 3, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_cancel", "No, cancel") }
						self:loadFromRuntimeEntries(nil, confirm)
						self:startFrom(0)
						if self._lastState then self:_showDialog(self._lastState) end
					end }
					sid = sid + 1
				end
				sellEntries[sid] = { id = sid, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_goBack", "Never mind, go back") }
			end
			self:loadFromRuntimeEntries(nil, sellEntries)
			self:startFrom(0)
			if self._lastState then self:_showDialog(self._lastState) end
		end }
		entryId = entryId + 1
		-- Option C: Maybe another time
		entries[entryId] = { id = entryId, previousId = 1, speaker = "player", text = _i18n("ia_landOffice_maybeLater", "Maybe another time") }
		-- Load the runtime entries dynamically
		self:loadFromRuntimeEntries(nil, entries)
		self:startFrom(0)
		if self._lastState then
			self:_showDialog(self._lastState)
		end
		return
	end
	if self._mainMenuOptions then
		for _, opt in ipairs(self._mainMenuOptions) do
			if tostring(opt.id) == idStr and opt.conversationDir then
				self._mainMenuOptions = nil
				IAprintDebug("IAConversation:selectOption", ("[smalltalk] selected id=%s conversationDir=%s"):format(idStr, tostring(opt.conversationDir)), nil, nil, nil)
				if self.phoneMenuEnabled == true then
					self.phoneCallPhase = "content"
					_logPhoneCall("IAConversation:selectOption",
						("smalltalk %s -> %s"):format(idStr, tostring(opt.conversationDir)), "call_smalltalk",
						{ optionId = idStr, dir = tostring(opt.conversationDir) })
				end
				-- Track played smalltalk to avoid repeat within this conversation instance
				self.playedSmalltalkIds[idStr] = true
				-- Rebuild mainMenuOptions excluding played smalltalks so that when
				-- the smalltalk tree ends, showMainMenu() shows only unplayed + Goodbye
				local filtered = {}
				for _, o in ipairs(self.mainMenuOptions or {}) do
					if o.id == "goodbye" or not self.playedSmalltalkIds[o.id] then
						table.insert(filtered, o)
					end
				end
				self.mainMenuOptions = filtered
				self:loadFromDirectory(opt.conversationDir)
				self:startFrom(0)
				IAprintDebug(
					"IAConversation:selectOption",
					("[smalltalk] after startFrom - _lastState.messages=%s isChoicePoint=%s"):format(
						tostring(self._lastState and #(self._lastState.messages or {}) or 0),
						tostring(self._lastState and self._lastState.isChoicePoint)),
					nil, nil, nil)
				if self._lastState then
					self:_showDialog(self._lastState)
				end
				return
			end
		end
		self._mainMenuOptions = nil
	end
	local idNum = tonumber(chosenEntryId)
	if idNum == nil then
		return
	end
	local chosenEntry = self:getEntryById(tostring(chosenEntryId)) or self:getEntryById(chosenEntryId)
	local nextEntries = self:getEntriesByPreviousId(idNum)
	if chosenEntry then
		self:_invokeEntrySelectImmediateCallback(tostring(chosenEntryId))
		self.currentId = idNum
		self:_showDialog({ messages = { { speaker = chosenEntry.speaker or "player", text = chosenEntry.text or "" } }, currentId = idNum, nextOptions = nil, isChoicePoint = false })
		self:_queueNpcEntriesForPlayback({ chosenEntry })
		-- If no voice path was found, advance to next node immediately
		if self.currentSample == nil and #(self.playbackQueue or {}) == 0 then
			self.pendingAutoAdvance = true
		end
	else
		local parentEntry = self:getEntryById(tostring(idNum)) or self:getEntryById(idNum)
		local parentSp = parentEntry ~= nil and parentEntry.speaker or nil
		local state = self:_buildStateFromEntries(nextEntries, parentSp)
		self._lastState = state
		self:_showDialog(state)
	end
end

--- End a QUEST conversation (R26 / A3). A quest tree (offer, step or completion conversation under
--- `conversations/<charId>/quest/<questId>/…`) simply ends: no smalltalk menu, no farewell.
--- Phone: an EXPLICIT cancel (any reason other than the normal tree end) still takes the
--- standalone-no-menu exit — `stop(false)` plays hang_up.ogg, closes the dialog and clears the call
--- state (logged as phone/call_quest_end_hangup).
--- In-world: like the Goodbye close — `stop(true)` closes the dialog and resumes the fieldwork — but
--- without a farewell tree and without the smalltalk conversation score (a quest pays through its
--- own reward, see IAQuestRewards).
--- R37 / A4: the ordinary END of a quest tree inside a standalone phone call is NOT routed here any
--- more (it used to hang the whole call up, e.g. when the player declined an offer) — that end goes
--- to `_onPhoneCallTreeEnd`, which keeps the call open and returns to the in-call menu.
-- @param string|nil reason short tag for the log ("tree_end", "phone_cancel")
function IAConversation:_endQuestConversation(reason)
	local dir = tostring(self.conversationDir or "")
	local tag = tostring(reason or "")
	self._mainMenuOptions = nil
	self.nextOptions = nil
	self.isChoicePoint = false
	if self.isStandalonePhoneCall == true or self.phoneMenuEnabled == true then
		_logPhoneCall("IAConversation:_endQuestConversation",
			("quest conversation ended -> hang up (dir=%s reason=%s)"):format(dir, tag),
			"call_quest_end_hangup", { dir = dir, reason = tag })
		self:stop(false)
		return
	end
	IAprintDebug("IAConversation:_endQuestConversation",
		("quest conversation ended -> close dialog (dir=%s reason=%s)"):format(dir, tag), nil, nil, nil)
	self.pendingGoodbyeClose = false
	-- Same close semantics as the Goodbye (dialog closes, player returns to the game, fieldwork
	-- resumes); deliberately NOT _finalizeGoodbye(): no farewell flag, no relationship score.
	self:stop(true)
end

--- Close the conversation after Goodbye: resume fieldwork, then apply the relationship score delta.
-- Uses the farewell conversation's last NPC relationship when present, otherwise the value remembered
-- before the farewell was loaded (so a negative smalltalk outcome is preserved).
function IAConversation:_finalizeGoodbye()
	self.pendingGoodbyeClose = false
	self.farewellCompleted = true
	self._mainMenuOptions = nil
	if IAConversation.DEBUG_UI_SOUND then
		IAprintDebug("IAConversation:_finalizeGoodbye", "goodbye done, playing success UI sound")
	end
	local neighbour = (self.situation ~= nil) and self.situation.neighbour or nil
	local relationship = self._lastNpcRelationship
	if relationship == nil then
		relationship = self._goodbyePriorRelationship
	end
	self._goodbyePriorRelationship = nil
	self:stop(true)
	if (not self.hasGrantedConversationScore) and neighbour ~= nil and neighbour.addScore ~= nil then
		local delta
		if relationship == "minus" then
			delta = -10
		else
			delta = math.random(20, 120)
		end
		neighbour:addScore(delta)
		self.hasGrantedConversationScore = true
	end
end

--- Advance to next node when in 1:1 flow (playback finished). Queues next line and adds its subtitle to the dialog. When no entries (end of path), show main menu instead.
function IAConversation:advanceNext()
	IAprintDebug("IAConversation:advanceNext", ("fired currentId=%s"):format(tostring(self.currentId)), nil, nil, nil)
	self.pendingAutoAdvance = false
	if self.currentId == nil then
		return
	end
	local idNum = tonumber(self.currentId)
	local entries = self:getEntriesByPreviousId(idNum)
	if entries == nil or #entries == 0 then
		-- Phone farewell after "Hang up": the call ends here, it never returns to the menu.
		if self.phoneGoodbyePending then
			IAprintDebug("IAConversation:advanceNext", "no more entries -> phone farewell done", nil, nil, nil)
			self:finishPhoneCallGoodbye()
			return
		end
		if self.pendingGoodbyeClose then
			IAprintDebug("IAConversation:advanceNext", "no more entries -> finalize goodbye", nil, nil, nil)
			self:_finalizeGoodbye()
			return
		end
		-- R26 / A3: a quest conversation ENDS at the end of its tree - no smalltalk menu, no goodbye.
		-- R37 / A4: inside a standalone phone call it must NOT end the call (declining an offer hung
		-- the whole call up); the phone branch below routes that end to _onPhoneCallTreeEnd, which
		-- keeps the call open and returns to the in-call menu.
		if self:isQuestConversation()
			and not (self.phoneMenuEnabled == true and self.isStandalonePhoneCall == true) then
			IAprintDebug("IAConversation:advanceNext", "no more entries -> quest conversation end", nil, nil, nil)
			self:_endQuestConversation("tree_end")
			return
		end
		-- Phone call with the R19 call flow: a finished greeting continues with the payload tree,
		-- a finished smalltalk/offer tree returns to the main menu (the call stays open).
		if self.phoneMenuEnabled == true and self.isStandalonePhoneCall == true then
			IAprintDebug("IAConversation:advanceNext", ("no more entries -> phone call (%s)"):format(tostring(self.phoneCallPhase)), nil, nil, nil)
			self:_onPhoneCallTreeEnd()
			return
		end
		-- A standalone phone call has no in-world main menu: reaching the end of the tree hangs up
		-- (stop() plays hang_up.ogg, closes the dialog and clears the standalone-call state).
		if self.isStandalonePhoneCall == true then
			IAprintDebug("IAConversation:advanceNext", "no more entries -> hang up (standalone phone call)", nil, nil, nil)
			self:stop(false)
			return
		end
		IAprintDebug("IAConversation:advanceNext", "no more entries -> showMainMenu", nil, nil, nil)
		self:showMainMenu()
		return
	end
	local parentEntry = self:getEntryById(tostring(self.currentId)) or self:getEntryById(self.currentId)
	local parentSp = parentEntry ~= nil and parentEntry.speaker or nil
	local state = self:_buildStateFromEntries(entries, parentSp)
	self._lastState = state
	self:_showDialog(state)
	IAprintDebug(
		"IAConversation:advanceNext",
		("state: messages=%s isChoicePoint=%s currentId=%s"):format(
			tostring(#(state.messages or {})), tostring(state.isChoicePoint),
			tostring(state.currentId)),
		nil, nil, nil)
end

--- Show main menu (smalltalks + Goodbye). Rebuilds options from disk so weather conditions are current.
function IAConversation:showMainMenu()
	self:refreshMainMenuOptions()
	local options = self.mainMenuOptions
	IAprintDebug("IAConversation:showMainMenu", ("options count: %s"):format(tostring(options and #options or 0)), nil, nil, nil)
	if options == nil or #options == 0 then
		IAprintDebug("IAConversation:showMainMenu", "NO options left - showing empty state", nil, nil, nil)
		local state = { messages = {}, currentId = nil, nextOptions = nil, isChoicePoint = false }
		self._lastState = state
		self:_showDialog(state)
		return
	end
	self._mainMenuOptions = options
	local state = {
		messages = {},
		currentId = nil,
		nextOptions = options,
		isChoicePoint = true
	}
	self._lastState = state
	self:_showDialog(state)
end

-- ============================================================================
-- R19 / M2: phone call flow (greeting -> main menu -> offer -> back to the menu)
-- ============================================================================

--- Snapshot of the loaded tree (dir, entry maps, callbacks) so a phone call can play the character
--- greeting first and return to the payload tree (quest step / offer) afterwards.
-- @return table|nil snapshot (nil when nothing is loaded)
function IAConversation:captureTree()
	if self.entriesById == nil or next(self.entriesById) == nil then
		return nil
	end
	return {
		conversationDir = self.conversationDir,
		questConversationFlag = self.questConversationFlag,
		entriesById = self.entriesById,
		entriesByPreviousId = self.entriesByPreviousId,
		entryPlaybackEndCallbacks = self.entryPlaybackEndCallbacks,
		entrySelectImmediateCallbacks = self.entrySelectImmediateCallbacks,
		entryAvailabilityFilter = self.entryAvailabilityFilter,
	}
end

--- Re-apply a snapshot taken by captureTree().
-- @param table|nil tree snapshot
-- @return boolean true when a tree was restored
function IAConversation:restoreTree(tree)
	if tree == nil then
		return false
	end
	self.conversationDir = tree.conversationDir
	self.questConversationFlag = tree.questConversationFlag
	self.entriesById = tree.entriesById or {}
	self.entriesByPreviousId = tree.entriesByPreviousId or {}
	self.entryPlaybackEndCallbacks = tree.entryPlaybackEndCallbacks
	self.entrySelectImmediateCallbacks = tree.entrySelectImmediateCallbacks
	self.entryAvailabilityFilter = tree.entryAvailabilityFilter
	return self.entriesById ~= nil and next(self.entriesById) ~= nil
end

--- Put a payload conversation into the R19 phone-call flow: the character greeting plays first, then
--- the payload tree (if any), then the main menu. Contract field-mission offers never come here, so
--- their tree still ends the call at its end.
--- Whoever starts the call states their business: an INCOMING quest-offer ring plays the concern (the
--- payload offer tree) right after the greeting, then the menu. A player-initiated call keeps
--- greeting -> menu -> "How can I help you?" -> offer (its payload carries no questOffer).
--- The greeting depends on the call direction (`payload.callDirection`): an incoming call (the
--- character rang) plays `hello_in/<n>`, an outgoing call (player dialled) plays `hello/<n>`.
--- A callback on a missed call already carries the missed greeting tree and skips this step.
-- @param IAConversation conv the payload conversation (it stays the active call object)
-- @param IANeighbour|nil neighbour the called character
-- @param table|nil payload the answered phone payload (reads callDirection, questOffer.questId)
-- @return boolean true when the greeting tree is now loaded
function IAConversation.beginPhoneCallMenuFlow(conv, neighbour, payload)
	if conv == nil then
		return false
	end
	local charId = neighbour ~= nil and neighbour.id ~= nil and tostring(neighbour.id) or nil
	local direction = payload ~= nil and payload.callDirection == IAConversation.CALL_DIRECTION_OUT
		and IAConversation.CALL_DIRECTION_OUT or IAConversation.CALL_DIRECTION_IN
	-- Incoming quest-offer ring: the caller announces a concern, so the offer tree plays right after
	-- the greeting (whoever starts the call states their business) and the menu follows its end.
	-- The quest id is remembered, so a post-offer "How can I help you?" still points at this quest
	-- (see refreshMainMenuOptions -> buildPhoneMainMenuOptions(preferredQuestId)).
	-- Contract field-mission offers never reach this function.
	local questOfferRing = payload ~= nil and payload.questOffer ~= nil
	conv.phoneMenuEnabled = true
	conv.phoneCallPhase = "greeting"
	conv.phonePendingQuestId = payload ~= nil and payload.questOffer ~= nil and payload.questOffer.questId or nil
	conv.phoneDeclineEntryId = nil
	conv.mainMenuOptions = nil
	conv.playedSmalltalkIds = {}
	-- Missed-call callback: the missed greeting is already loaded and the concern follows it.
	if conv.phoneMissedCallback ~= nil then
		conv.phonePendingTree = nil
		_logPhoneCall("IAConversation.beginPhoneCallMenuFlow",
			("missed-call greeting %s"):format(tostring(conv.conversationDir)), "call_begin",
			{ charId = charId, greeting = tostring(conv.conversationDir), direction = direction,
			source = "hello_missed", questId = tostring(conv.phoneMissedCallback.questId or ""),
			concernFlow = "callback" })
		return true
	end
	-- The payload already carries a greeting (contact-list dial): play it and open the menu.
	if IAConversation.isHelloConversationDir(conv.conversationDir, charId) then
		conv.phonePendingTree = nil
		local payloadSource = IAConversation.HELLO_FOLDER_OUT
		if string.find(tostring(conv.conversationDir), "/" .. IAConversation.HELLO_FOLDER_IN .. "/", 1, true) ~= nil then
			payloadSource = IAConversation.HELLO_FOLDER_IN
		end
		_logPhoneCall("IAConversation.beginPhoneCallMenuFlow",
			("phone/greeting direction=%s slot=%s source=%s"):format(direction,
				tostring(string.match(tostring(conv.conversationDir), "/(%d+)$") or ""), payloadSource),
			"call_begin",
			{ charId = charId, greeting = tostring(conv.conversationDir), direction = direction,
			slot = tostring(string.match(tostring(conv.conversationDir), "/(%d+)$") or ""),
			source = payloadSource, questId = tostring(conv.phonePendingQuestId or ""),
			concernFlow = "menu" })
		return true
	end
	-- Keep the payload tree (quest step / offer conversation) and play a greeting in front of it.
	-- (No `questOfferRing and nil or ...` here: `x and nil or y` always evaluates to y in Lua.)
	if questOfferRing then
		conv.phonePendingQuestOffer = true
		-- R26 / A3: the payload is a quest tree - mark it so the snapshot below remembers the type
		-- across the greeting (see captureTree / restoreTree). Its end returns to the in-call menu
		-- instead of hanging up (R37 / A4, see _onPhoneCallTreeEnd). An offer without a folder
		-- (embedded <offer> entries) carries no quest path.
		if not IAConversation.isQuestConversationDir(conv.conversationDir) then
			conv:setQuestConversation(true)
		end
		-- The incoming concern is the same offer the menu path builds: give it the engine decline too,
		-- so it can be declined while it auto-plays (startPhoneQuestOffer injects it the same way).
		conv:injectPhoneOfferDecline()
	end
	local tree = conv:captureTree()
	conv.phonePendingTree = tree
	local helloDir, greetingSource = IAConversation.pickGreetingDirectory(charId, direction)
	if helloDir ~= nil and conv:loadFromDirectory(helloDir) == true then
		local slot = string.match(tostring(helloDir), "/(%d+)$") or ""
		_logPhoneCall("IAConversation.beginPhoneCallMenuFlow",
			("phone/greeting direction=%s slot=%s source=%s"):format(direction, tostring(slot),
				tostring(greetingSource)),
			"call_begin", { charId = charId, greeting = tostring(helloDir), direction = direction,
			slot = tostring(slot), source = tostring(greetingSource),
			pendingTree = tostring(tree ~= nil and tree.conversationDir or ""),
			questOffer = tostring(questOfferRing),
			concernFlow = questOfferRing and "auto" or "menu",
			questId = tostring(conv.phonePendingQuestId or "") })
		return true
	end
	-- No greeting content: play the payload tree (if any) and open the menu when it ends.
	conv.phonePendingTree = nil
	if tree ~= nil then
		conv:restoreTree(tree)
		conv.phoneCallPhase = "content"
	else
		conv.phoneCallPhase = "menu"
	end
	_logPhoneCall("IAConversation.beginPhoneCallMenuFlow",
		("no greeting for %s - phase %s"):format(tostring(charId), tostring(conv.phoneCallPhase)),
		"call_begin", { charId = charId, greeting = "", direction = direction, source = "none",
		phase = tostring(conv.phoneCallPhase), questId = tostring(conv.phonePendingQuestId or ""),
		concernFlow = questOfferRing and "auto" or "menu" })
	return false
end
--- End of a tree inside a phone call (R19): the greeting continues with the payload tree, every other
--- tree (smalltalk, offer, quest step) returns to the main menu instead of hanging up.
function IAConversation:_onPhoneCallTreeEnd()
	-- Missed-call callback: after the missed greeting the call continues with the original concern.
	if self.phoneMissedCallback ~= nil then
		local context = self.phoneMissedCallback
		self.phoneMissedCallback = nil
		if self:startMissedCallBackConcern(context) then
			return
		end
	end
	if self.phoneCallPhase == "greeting" and self.phonePendingTree ~= nil then
		local tree = self.phonePendingTree
		self.phonePendingTree = nil
		self.phoneCallPhase = "content"
		if self:restoreTree(tree) then
			_logPhoneCall("IAConversation:_onPhoneCallTreeEnd",
				("greeting done -> payload tree %s"):format(tostring(self.conversationDir)), "call_greeting_done",
				{ tree = tostring(self.conversationDir) })
			if self.phonePendingQuestOffer == true then
				self.phonePendingQuestOffer = false
				-- Incoming quest-offer ring: the caller's own concern now speaks. Same event the menu
				-- path logs, so a flow assertion can tell greeting -> concern -> menu from
				-- greeting -> menu -> "How can I help you?" -> concern.
				_logPhoneCall("IAConversation:_onPhoneCallTreeEnd",
					("greeting done -> caller's concern %s (quest %s)"):format(
						tostring(self.conversationDir), tostring(self.phonePendingQuestId)),
					"call_offer_open", { questId = tostring(self.phonePendingQuestId or ""),
					dir = tostring(self.conversationDir), deferred = "true", source = "ring" })
			end
			self:startFrom(0)
			if self._lastState ~= nil then
				self:_showDialog(self._lastState)
			end
			return
		end
		_logPhoneCall("IAConversation:_onPhoneCallTreeEnd", "payload tree empty -> main menu", "call_greeting_done", { tree = "" })
	end
	-- R37 / A4: a quest tree (offer / step / completion conversation) also returns to the in-call
	-- menu - the call stays open, so a declined offer does not hang up the whole call (the player
	-- ends the call through "Hang up"). Logged as its own event so a flow assertion can tell a quest
	-- tree end from a smalltalk tree end.
	if self:isQuestConversation() then
		_logPhoneCall("IAConversation:_onPhoneCallTreeEnd",
			("quest tree end -> main menu (call stays open, dir=%s)"):format(tostring(self.conversationDir)),
			"call_quest_menu_return", { dir = tostring(self.conversationDir),
			questId = tostring(self.phonePendingQuestId or "") })
	end
	self.phoneCallPhase = "menu"
	_logPhoneCall("IAConversation:_onPhoneCallTreeEnd", "tree end -> main menu (call stays open)", "call_menu_return", {})
	self:showMainMenu()
end

--- Engine-provided decline of a quest offer inside a call (R19): a standard player line
--- ("It doesn't fit right now") plus a short NPC reply, hanging off the same node as the authored
--- accept line, so it is always reachable - also when the tree brings its own decline.
-- @return boolean true when the two entries were added
function IAConversation:injectPhoneOfferDecline()
	if self.entriesById == nil then
		return false
	end
	local acceptEntry = nil
	local maxId = 0
	for idStr, entry in pairs(self.entriesById) do
		local idNum = tonumber(entry.id) or tonumber(idStr)
		if idNum ~= nil and idNum > maxId then
			maxId = idNum
		end
		if acceptEntry == nil and entry.startQuest ~= nil and entry.startQuest ~= "" then
			acceptEntry = entry
		end
	end
	if maxId <= 0 then
		return false
	end
	-- Without an accept line the decline hangs off the last node, so the offer cannot dead-end.
	local parentId = acceptEntry ~= nil and (tonumber(acceptEntry.previousId) or 0) or maxId
	local declineId = maxId + 1
	local replyId = maxId + 2
	local decline = {
		id = declineId,
		previousId = parentId,
		speaker = "player",
		text = _i18n("gui_phone_decline_offer", "It doesn't fit right now"),
		phoneInjected = true,
	}
	local reply = {
		id = replyId,
		previousId = declineId,
		speaker = "npc",
		text = _i18n("gui_phone_decline_offer_reply", "Sure, no problem. Maybe another time."),
		phoneInjected = true,
	}
	self.entriesById[tostring(declineId)] = decline
	self.entriesById[tostring(replyId)] = reply
	self.entriesByPreviousId = self.entriesByPreviousId or {}
	if self.entriesByPreviousId[parentId] == nil then
		self.entriesByPreviousId[parentId] = {}
	end
	table.insert(self.entriesByPreviousId[parentId], decline)
	self.entriesByPreviousId[declineId] = { reply }
	self.phoneDeclineEntryId = declineId
	_logPhoneCall("IAConversation:injectPhoneOfferDecline",
		("decline entry %s + reply %s attached to node %s (accept line %s)"):format(
			tostring(declineId), tostring(replyId), tostring(parentId),
			tostring(acceptEntry ~= nil and acceptEntry.id or "none")), "call_decline_injected",
		{ declineId = tostring(declineId), replyId = tostring(replyId), parentId = tostring(parentId),
		acceptId = tostring(acceptEntry ~= nil and acceptEntry.id or "") })
	return true
end

--- Build the greeting conversation of a missed-call callback (R19): the player calls back and asks
--- "Hi, you tried to call me?" - the PLAYER is the caller here, the character answers.
--- Character independent, so the content lives once under `conversations/hello_missed/<variant>/`.
--- R38 / C1: two variants, chosen BEFORE the greeting plays so it never promises content that is
--- gone. `<1>` = the concern is still replayable ("Here's what I wanted:"), `<2>` = nothing left to
--- deliver (short apology, then the normal menu). A missing `<2>` falls back to `<1>`, so an older
--- content install keeps working.
--- Missing content (e.g. a language variant that is still being written) falls back to the same
--- player line from i18n, so a callback never starts a silent call and never speaks with the wrong side.
-- @param IANeighbour|nil neighbour the contact being called back
-- @param boolean|nil hasConcern false = no deliverable concern any more (apology variant)
-- @return IAConversation|nil loaded, not yet started conversation
function IAConversation.buildMissedCallGreetingConversation(neighbour, hasConcern)
	if IANeighbours == nil or IANeighbours.dir == nil then
		return nil
	end
	local conv = IAConversation.new()
	conv.neighbour = neighbour
	conv.isMissedCallGreeting = true
	local wantedVariant = hasConcern ~= false and 1 or 2
	-- Ordered candidates: the variant that matches the content, then the "concern" variant as the
	-- content fallback (a missing apology tree must never silence the callback).
	local candidates = wantedVariant == 1 and { 1 } or { 2, 1 }
	for _, variant in ipairs(candidates) do
		local dir = IAConversation.HELLO_MISSED_DIR .. "/" .. tostring(variant)
		if fileExists(Utils.getFilename(dir .. "/conversation.xml", IANeighbours.dir))
			and conv:loadFromDirectory(dir, false, nil) == true then
			conv.missedGreetingVariant = variant
			_logPhoneCall("IAConversation.buildMissedCallGreetingConversation",
				("missed-call greeting from %s"):format(tostring(dir)), "call_missed_greeting",
				{ dir = tostring(dir), source = "hello_missed", variant = tostring(variant),
				concern = hasConcern ~= false and "yes" or "no" })
			return conv
		end
	end
	local text = _i18n("gui_phone_missed_callback_greeting", "Hi, you tried to call me?")
	-- The player dialled back, so the single fallback line is a PLAYER line (same direction as the XML).
	local entries = { { id = 1, previousId = 0, speaker = "player", text = text } }
	if conv:loadFromEntries(entries, neighbour ~= nil and neighbour.name or nil) == true then
		conv.conversationDir = nil
		conv.missedGreetingVariant = nil
		_logPhoneCall("IAConversation.buildMissedCallGreetingConversation",
			"missed-call greeting from the i18n fallback line", "call_missed_greeting",
			{ dir = tostring(IAConversation.HELLO_MISSED_DIR), source = "i18n_fallback",
			concern = hasConcern ~= false and "yes" or "no" })
		return conv
	end
	return nil
end

--- Resolve what a missed-call callback can still deliver (R38 / C1), before any greeting plays.
--- The single decision used by `IANeighbours.startMissedCallBack` (greeting variant),
--- `IAConversation:startMissedCallBackConcern` (playback) and the stale-marker prune, so the tree
--- that speaks and the tree that follows can never disagree.
--- Order matches the callback: contract = prepared ring tree, then the rebuilt offer from the open
--- contract rows; quest = the offered quest if it is still startable right now.
-- @param table|nil neighbour IANeighbour being called back
-- @param table|nil context { questId, wasContract, offerConversation }
-- @return table|nil concern { kind = "contract", conversation = <IAConversation>, source = "ring"|"rebuilt" }
--         or { kind = "quest", questId = <id> }, nil when nothing is deliverable
function IAConversation.resolveMissedCallBackConcern(neighbour, context)
	context = context or {}
	if neighbour == nil then
		return nil
	end
	if context.wasContract == true then
		-- 1. Same session: the tree built for the missed ring is still at hand.
		local prepared = context.offerConversation
		if prepared ~= nil and prepared.entriesById ~= nil and next(prepared.entriesById) ~= nil then
			return { kind = "contract", conversation = prepared, source = "ring" }
		end
		-- 2. After a savegame reload: rebuild the offer from the neighbour's open contract rows.
		--    Returns nil once the rows are resolved (accepted, expired, 15:00 fallback to AI work).
		if type(neighbour.buildContractOfferConversation) == "function" then
			local rebuilt, mission = neighbour:buildContractOfferConversation()
			if rebuilt ~= nil and rebuilt.entriesById ~= nil and next(rebuilt.entriesById) ~= nil then
				return { kind = "contract", conversation = rebuilt, source = "rebuilt", mission = mission }
			end
		end
		return nil
	end
	local questId = context.questId
	if questId == nil or tostring(questId) == "" then
		return nil
	end
	local runtime = IAConversation.findStartableQuestForNeighbour(neighbour, questId)
	if runtime == nil then
		return nil
	end
	return { kind = "quest", questId = runtime.definition.id }
end

--- Continue a missed-call callback with the concern of the missed ring (R19): the offered quest,
--- the contract offer that rang, or - when neither is available any more - the normal call menu.
--- Contract offers are rebuilt through `IANeighbour:buildContractOfferConversation()` when the prepared
--- tree of the ring is gone (savegame reload), so the player still hears the original offer. The
--- rebuild never rings and consumes no call slot/budget.
--- R38 / C1: a caller that resolved the concern before the greeting (`IANeighbours.startMissedCallBack`)
--- hands it in as `context.resolved`; that result is used first, so greeting and concern always match.
--- @param table|nil context { questId, wasContract, offerConversation, resolved }
-- @return boolean true when a concern tree is now playing (the caller must not open the menu)
function IAConversation:startMissedCallBackConcern(context)
	context = context or {}
	local neighbour = self.neighbour or (self.situation ~= nil and self.situation.neighbour or nil)
	local function playAdopted(sourceLabel, detail)
		self.phoneCallPhase = "content"
		self.phonePendingTree = nil
		local data = { kind = "contract", source = sourceLabel, dir = tostring(self.conversationDir) }
		for key, value in pairs(detail or {}) do
			data[key] = value
		end
		_logPhoneCall("IAConversation:startMissedCallBackConcern",
			("missed_callback kind=contract source=%s dir=%s"):format(sourceLabel,
				tostring(self.conversationDir)), "call_offer_open", data)
		_logPhoneCall("IAConversation:startMissedCallBackConcern",
			("missed_callback kind=contract source=%s"):format(sourceLabel), "missed_callback", data)
		self:startFrom(0)
		if self._lastState ~= nil then
			self:_showDialog(self._lastState)
		end
		return true
	end
	-- R38 / C1: the caller resolved the concern BEFORE the greeting started (the greeting variant
	-- depends on it). Reuse that decision here, so the tree that spoke and the tree that follows can
	-- never disagree - and a rebuilt contract offer is not built twice (it prunes stale rows).
	local resolved = context.resolved
	if resolved ~= nil then
		if resolved.kind == "contract" then
			if resolved.conversation ~= nil and self:adoptConversationTree(resolved.conversation) then
				local fields = resolved.mission ~= nil and resolved.mission.farmlandIds or {}
				return playAdopted(tostring(resolved.source or "ring"), { fields = tostring(#fields) })
			end
		elseif resolved.kind == "quest" and resolved.questId ~= nil then
			context.questId = resolved.questId
		end
	end
	if context.wasContract == true then
		-- 1. Same session: the tree built for the missed ring is still at hand.
		if context.offerConversation ~= nil and self:adoptConversationTree(context.offerConversation) then
			return playAdopted("ring", {})
		end
		-- 2. After a savegame reload: rebuild the offer from the neighbour's open contract rows.
		local rebuilt, mission = nil, nil
		if neighbour ~= nil and type(neighbour.buildContractOfferConversation) == "function" then
			rebuilt, mission = neighbour:buildContractOfferConversation()
		end
		if rebuilt ~= nil and self:adoptConversationTree(rebuilt) then
			local fields = mission ~= nil and mission.farmlandIds or {}
			return playAdopted("rebuilt", { fields = tostring(#fields) })
		end
		_logPhoneCall("IAConversation:startMissedCallBackConcern",
			"missed_callback kind=contract source=empty (no open contract rows) -> main menu",
			"missed_callback", { kind = "contract", source = "empty" })
		return false
	end
	if context.questId ~= nil and tostring(context.questId) ~= "" then
		local runtime = IAConversation.findStartableQuestForNeighbour(neighbour, context.questId)
		if runtime ~= nil then
			_logPhoneCall("IAConversation:startMissedCallBackConcern",
				("missed call quest %s still startable -> offer"):format(tostring(context.questId)),
				"call_missed_callback_offer", { kind = "quest", questId = tostring(context.questId) })
			_logPhoneCall("IAConversation:startMissedCallBackConcern",
				"missed_callback kind=quest source=quest", "missed_callback",
				{ kind = "quest", source = "quest", questId = tostring(context.questId) })
			self.phonePendingQuestId = context.questId
			-- The missed-call greeting already spoke the player's question ("you tried to call me?"),
			-- so the "How can I help you?" line is skipped here.
			self:startPhoneQuestOffer(context.questId, true)
			return self.phoneCallPhase ~= "menu"
		end
	end
	-- Nothing deliverable any more (taken meanwhile, budget/window gate, rows resolved): the marker
	-- must not outlive its concern, otherwise the contact keeps a red "missed call" row forever.
	if neighbour ~= nil and IANeighbours ~= nil and type(IANeighbours.hasMissedCall) == "function"
		and IANeighbours.hasMissedCall(neighbour) and type(IANeighbours.clearMissedCall) == "function" then
		IANeighbours.clearMissedCall(neighbour)
	end
	_logPhoneCall("IAConversation:startMissedCallBackConcern",
		("no replayable concern (quest=%s contract=%s) -> main menu"):format(
			tostring(context.questId), tostring(context.wasContract)),
		"call_missed_callback_none",
		{ questId = tostring(context.questId or ""), wasContract = tostring(context.wasContract) })
	if context.questId ~= nil and tostring(context.questId) ~= "" then
		_logPhoneCall("IAConversation:startMissedCallBackConcern",
			"missed_callback kind=quest source=empty", "missed_callback",
			{ kind = "quest", source = "empty" })
	end
	return false
end

--- Take over the loaded tree of another conversation (same class, e.g. a prepared contract-offer
--- conversation) so it plays inside the running call without swapping the active call object.
-- @param table|nil sourceConv IAConversation whose tree should be adopted
-- @return boolean true when a tree was adopted
function IAConversation:adoptConversationTree(sourceConv)
	if sourceConv == nil or sourceConv.entriesById == nil or next(sourceConv.entriesById) == nil then
		return false
	end
	self.conversationDir = sourceConv.conversationDir
	self.questConversationFlag = sourceConv.questConversationFlag
	self.entriesById = sourceConv.entriesById
	self.entriesByPreviousId = sourceConv.entriesByPreviousId or {}
	self.entryPlaybackEndCallbacks = sourceConv.entryPlaybackEndCallbacks
	self.entrySelectImmediateCallbacks = sourceConv.entrySelectImmediateCallbacks
	self.entryAvailabilityFilter = sourceConv.entryAvailabilityFilter
	return true
end

--- "Hang up" with a farewell (R19 iteration 8): the in-world farewell trees
--- (conversations/{charId}/goodbye/{n}) play first, the call is hung up when that tree ends.
--- Deliberately its own path and flag (`phoneGoodbyePending`): `pendingGoodbyeClose` /
--- `_finalizeGoodbye` belong to the in-world goodbye and would reset the dialog and the relationship
--- score of a conversation this call does not own.
-- @return boolean true when a farewell tree is playing (false = the call already hung up)
function IAConversation:startPhoneCallGoodbye()
	local neighbour = self.neighbour or (self.situation ~= nil and self.situation.neighbour or nil)
	local charId = neighbour ~= nil and neighbour.id ~= nil and tostring(neighbour.id) or nil
	local goodbyeDir = IAConversation.pickRandomGoodbyeDirectory(charId)
	if goodbyeDir == nil or self:loadFromDirectory(goodbyeDir) ~= true then
		IAprintDebug("IAConversation:startPhoneCallGoodbye",
			("no goodbye conversation for %s -> hang up immediately"):format(tostring(charId)), nil, nil, nil)
		_logPhoneCall("IAConversation:startPhoneCallGoodbye",
			("phone/goodbye_hangup none charId=%s"):format(tostring(charId)), "goodbye_hangup_none",
			{ charId = tostring(charId), dir = "" })
		self.phoneGoodbyePending = false
		self:stop(false)
		return false
	end
	self._mainMenuOptions = nil
	self.phoneGoodbyePending = true
	self.phoneCallPhase = "goodbye"
	IAprintDebug("IAConversation:startPhoneCallGoodbye",
		("hang up -> farewell %s"):format(tostring(goodbyeDir)), nil, nil, nil)
	_logPhoneCall("IAConversation:startPhoneCallGoodbye",
		("phone/goodbye_hangup dir=%s"):format(tostring(goodbyeDir)), "goodbye_hangup",
		{ charId = tostring(charId), dir = tostring(goodbyeDir) })
	self:startFrom(0)
	if self._lastState ~= nil then
		self:_showDialog(self._lastState)
	end
	return true
end

--- End of the phone farewell tree: the call is hung up now (stop(false) plays hang_up.ogg).
--- Separate from `_finalizeGoodbye` on purpose - see `startPhoneCallGoodbye`.
function IAConversation:finishPhoneCallGoodbye()
	self.phoneGoodbyePending = false
	_logPhoneCall("IAConversation:finishPhoneCallGoodbye",
		("phone/goodbye_done dir=%s"):format(tostring(self.conversationDir)), "goodbye_done",
		{ dir = tostring(self.conversationDir) })
	self:stop(false)
end

--- "How can I help you?": play the first startable quest offer of the character in this call. The
-- accept line keeps its startQuest attribute; every tree end returns to the main menu.
-- R19 fix ("the player's own line is never spoken"): the menu entry is a *player* line, so the
-- character-independent `conversations/phone_help/<n>` tree plays first and the offer tree follows
-- when that line ends (`_onPhoneCallTreeEnd` continues with `phonePendingTree`, the same mechanism the
-- greetings use). Without `phone_help` content the offer plays immediately, exactly as before.
-- @param string|nil questId quest to offer first (missed-call callback context); nil picks the first startable one
-- @param boolean|nil skipHelpLine true = do not play the "How can I help you?" line (missed-call callback,
--        where the missed greeting already asked the player's question)
function IAConversation:startPhoneQuestOffer(questId, skipHelpLine)
	local neighbour = self.neighbour or (self.situation ~= nil and self.situation.neighbour or nil)
	local runtime = IAConversation.findStartableQuestForNeighbour(neighbour, questId or self.phonePendingQuestId)
	if runtime == nil then
		-- Race between menu build and click (quest started elsewhere / conditions changed): no crash.
		_logPhoneCall("IAConversation:startPhoneQuestOffer",
			"no startable quest right now -> back to the main menu", "call_offer_none", {})
		self.phoneCallPhase = "menu"
		self:showMainMenu()
		return
	end
	local questId = runtime.definition.id
	local folder = string.format("%s/%s/quest/%s/offer", IAConversation.MOD_CONVERSATIONS_ROOT,
		tostring(neighbour.id), tostring(questId))
	local previousTree = self:captureTree()
	local loaded = self:loadFromDirectory(folder) == true
	if not loaded then
		local entries = runtime.definition.offerEntries
		if entries ~= nil and #entries > 0 then
			loaded = self:loadFromEntries(entries, self.npcName) == true
		end
	end
	if not loaded then
		_logPhoneCall("IAConversation:startPhoneQuestOffer",
			("no offer conversation for %s -> back to the main menu"):format(tostring(folder)),
			"call_offer_none", { questId = tostring(questId), dir = tostring(folder) })
		if previousTree ~= nil then
			self:restoreTree(previousTree)
		end
		self.phoneCallPhase = "menu"
		self:showMainMenu()
		return
	end
	-- R26 / A3: the tree is a quest tree, so it must not fall into the in-world smalltalk menu; its
	-- end returns to the in-call menu (R37 / A4, see _onPhoneCallTreeEnd). Embedded <offer> entries
	-- have no folder, so mark it explicitly when the path alone cannot prove it.
	if not self:isQuestConversation() then
		self:setQuestConversation(true)
	end
	self:injectPhoneOfferDecline()
	-- The offer tree (with the injected decline lines) is snapshotted before the player line replaces it.
	local offerTree = self:captureTree()
	local helpDir = skipHelpLine ~= true and IAConversation.pickPhoneHelpDirectory() or nil
	if helpDir ~= nil and offerTree ~= nil then
		if self:loadFromDirectory(helpDir) == true then
			-- Phase "greeting": _onPhoneCallTreeEnd() restores phonePendingTree and plays the offer.
			self.phonePendingTree = offerTree
			self.phoneCallPhase = "greeting"
			_logPhoneCall("IAConversation:startPhoneQuestOffer",
				("phone/help_line dir=%s quest=%s"):format(tostring(helpDir), tostring(questId)),
				"help_line", { dir = tostring(helpDir), questId = tostring(questId), source = "phone_help",
				offerTree = tostring(folder), skipped = "false" })
			-- The offer tree is loaded and queued behind the player line: same event/data as the
			-- immediate path so existing flow assertions keep working (`deferred` tells the two apart).
			_logPhoneCall("IAConversation:startPhoneQuestOffer",
				("quest_help -> offer tree %s (quest %s) queued behind %s")
					:format(tostring(folder), tostring(questId), tostring(helpDir)),
				"call_offer_open", { questId = tostring(questId), dir = tostring(folder), deferred = "true",
				helpLine = tostring(helpDir) })
			self:startFrom(0)
			if self._lastState ~= nil then
				self:_showDialog(self._lastState)
			end
			return
		end
		-- Fallback: the folder is there but unreadable -> the offer plays immediately (old behaviour).
		-- loadFromDirectory() cleared the tree, so restore the snapshot first.
		self:restoreTree(offerTree)
		_logPhoneCall("IAConversation:startPhoneQuestOffer",
			("phone/help_line fallback dir=%s unreadable -> offer immediately"):format(tostring(helpDir)),
			"help_line", { dir = tostring(helpDir), questId = tostring(questId), source = "fallback",
			skipped = "true" })
	elseif helpDir == nil then
		_logPhoneCall("IAConversation:startPhoneQuestOffer",
			("phone/help_line none (no content in %s) -> offer immediately"):format(IAConversation.PHONE_HELP_DIR),
			"help_line", { dir = "", questId = tostring(questId), source = "no_content", skipped = "true" })
	else
		_logPhoneCall("IAConversation:startPhoneQuestOffer",
			("phone/help_line skipped=%s -> offer immediately"):format(tostring(skipHelpLine == true)),
			"help_line", { dir = "", questId = tostring(questId),
			source = skipHelpLine == true and "missed_callback" or "no_offer_tree", skipped = "true" })
	end
	self.phoneCallPhase = "content"
	self.phonePendingTree = nil
	_logPhoneCall("IAConversation:startPhoneQuestOffer",
		("quest_help -> offer tree %s (quest %s)"):format(tostring(folder), tostring(questId)),
		"call_offer_open", { questId = tostring(questId), dir = tostring(folder) })
	self:startFrom(0)
	if self._lastState ~= nil then
		self:_showDialog(self._lastState)
	end
end

--- Process one voice line: set speaker name, subtitle, then play sound. Single path for all voice playback.
-- @param item table { path, effect, speaker, text, logicalEntryId?, isLastSegment? } from playback queue
function IAConversation:_playCurrentLine(item)
	if item == nil or item.path == nil then
		return
	end
	self._activePlaybackQueueItem = item
	self:setCurrentSpeakerAndSubtitle(item.speaker, item.text)
	if self.isStandalonePhoneCall == true then
		-- Ordered speaker evidence for the call-flow assertions ("who speaks first in this call").
		_logPhoneCall("IAConversation:_playCurrentLine",
			("line speaker=%s dir=%s"):format(tostring(item.speaker), tostring(self.conversationDir)), "call_line",
			{ speaker = tostring(item.speaker or ""), dir = tostring(self.conversationDir),
			text = tostring(item.text or ""), entryId = tostring(item.logicalEntryId or "") })
	end
	self:playVoice(item.path, item.effect, item.speaker, item.text)
end

--- Read time (ms) for a line without a playable voice clip: roughly a comfortable reading speed
--- (VOICE_MISSING_READ_MS_PER_CHAR per character), clamped to
--- [VOICE_MISSING_READ_MIN_MILLISECONDS, VOICE_MISSING_READ_MAX_MILLISECONDS] so neither a one-word
--- line flashes by nor a long paragraph stalls the tree.
-- @param string|nil text subtitle text of the line
-- @return number milliseconds
function IAConversation.getSubtitleReadTimeMilliseconds(text)
	local characters = 0
	if text ~= nil then
		-- string.len: UTF-8 bytes. German umlauts count twice, i.e. the estimate errs on the safe
		-- (longer) side - good enough for a reading pace and independent of the engine's utf8 helper.
		characters = string.len(tostring(text))
	end
	local milliseconds = characters * IAConversation.VOICE_MISSING_READ_MS_PER_CHAR
	if milliseconds < IAConversation.VOICE_MISSING_READ_MIN_MILLISECONDS then
		return IAConversation.VOICE_MISSING_READ_MIN_MILLISECONDS
	end
	if milliseconds > IAConversation.VOICE_MISSING_READ_MAX_MILLISECONDS then
		return IAConversation.VOICE_MISSING_READ_MAX_MILLISECONDS
	end
	return milliseconds
end

--- Play a voice sample from mod-relative path. 3D: from NPC node when speaker is NPC, from player position when speaker is player.
-- During phone calls the player line is forced to 2D (direct, non-positional): the third-person camera
-- sits behind/above the player so a 3D source at the player position would be attenuated by distance and
-- could even become inaudible. NPC phone lines stay 2D as well via the band-limited "phone" effect path
-- (no real-world emitter for the remote speaker).
-- A line without a playable clip (no voice pack, missing file, engine refused the sample) holds only for
-- its subtitle read time (IAConversation.getSubtitleReadTimeMilliseconds), not the former 15 s hold.
-- @param relativePath string Mod-relative path, e.g. "conversations/27/001_greeting.wav"
-- @param effectPreset string|nil Optional effect, e.g. "phone" for band-limited phone sound
-- @param speaker string|nil "player" or "npc" (or nil) to choose 3D source; nil treated as npc
-- @param lineText string|nil Subtitle text of the line (read time source when the clip cannot play)
function IAConversation:playVoice(relativePath, effectPreset, speaker, lineText)
	local function holdBeforeNextBecauseNoVoice()
		local readTime = IAConversation.getSubtitleReadTimeMilliseconds(lineText)
		self.advanceDelay = math.max(self.advanceDelay or 0, readTime)
	end
	if IANeighbours.dir == nil or relativePath == nil or relativePath == "" then
		holdBeforeNextBecauseNoVoice()
		return
	end
	if self.currentSample ~= nil then
		deleteVoiceSample(self.currentSample)
		self.currentSample = nil
	end
	-- No valid voice pack (version XML): do not touch the audio engine; hold for subtitle read time only.
	if IANeighbours.voicePackLoaded ~= true then
		holdBeforeNextBecauseNoVoice()
		return
	end
	local isPhoneCall = self.isStandalonePhoneCall == true or (effectPreset ~= nil and string.lower(tostring(effectPreset)) == "phone")
	if isPhoneCall then
		self.isPhoneCallConversation = true
	end
	local sourceNode = nil
	if speaker == "player" then
		-- Phone call: keep the player's own voice 2D so the third-person camera distance does not attenuate it.
		if not isPhoneCall then
			sourceNode = "player"
		end
	else
		local nb = self.situation ~= nil and self.situation.neighbour or nil
		local wnode = nb ~= nil and nb.getCharacterWorldNode ~= nil and nb:getCharacterWorldNode() or nil
		if wnode ~= nil then
			sourceNode = wnode
		end
	end
	-- Voice audio is expected under the mod's settings directory (persistent + writable):
	-- <modSettings>/FS25_FIELDS_OF_STORIES/conversations/x/y/z/file.ogg
	if IANeighbours.xmlHelper == nil or IANeighbours.xmlHelper.getModSettingsDirectory == nil then
		holdBeforeNextBecauseNoVoice()
		return
	end
	local baseDir = IANeighbours.xmlHelper:getModSettingsDirectory()
	if baseDir == nil or baseDir == "" then
		holdBeforeNextBecauseNoVoice()
		return
	end
	-- Character-independent content (missed-call greeting) is recorded once with the pack's reference
	-- NPC voice while the contact's own voice is tried first: retry with the reference recording so a
	-- callback is not answered in silence just because that contact has no version of the shared lines.
	-- The fallback path is resolved up front: a miss on the contact's own clip is expected there, so that
	-- first attempt stays quiet and only a final miss is reported as a missing voice pack file.
	local sharedPath = nil
	if self.isMissedCallGreeting == true and speaker ~= "player" then
		sharedPath = IAConversation.buildSharedVoicePath(relativePath)
	end
	local handle = createAndPlayVoiceSample(baseDir, relativePath, sourceNode, effectPreset, sharedPath ~= nil)
	if (handle == nil or (type(handle) == "number" and handle == 0)) and sharedPath ~= nil then
		handle = createAndPlayVoiceSample(baseDir, sharedPath, sourceNode, effectPreset)
		if handle ~= nil and (type(handle) ~= "number" or handle ~= 0) then
			IAprintDebug("IAConversation:playVoice",
				("shared reference voice for character-independent line: %s"):format(sharedPath))
		end
	end
	if handle ~= nil and (type(handle) ~= "number" or handle ~= 0) then
		self.currentSample = handle
		return
	end
	holdBeforeNextBecauseNoVoice()
end

--- Called when user clicks to continue (e.g. left click on dialog). Stops current voice playback and advances to next line only when not at option menu.
function IAConversation:requestAdvanceToNextLine()
	if self.isChoicePoint then
		return
	end
	if self.currentSample ~= nil then
		deleteVoiceSample(self.currentSample)
		self.currentSample = nil
	end
	local logicalId = self._activePlaybackQueueItem ~= nil and self._activePlaybackQueueItem.logicalEntryId or nil
	if logicalId ~= nil then
		self:_flushPlaybackQueueForLogicalEntryId(logicalId)
		self:_invokeEntryPlaybackEndCallback(tostring(logicalId))
	end
	self._activePlaybackQueueItem = nil
	self.advanceDelay = 0
	self.pendingAutoAdvance = true
end

--- Call once per frame: sample cleanup, short pause between voice lines, then advance / play next or show selection.
function IAConversation:update(dt)
	if self.uiSample ~= nil and not isSamplePlaying(self.uiSample) then
		if IAConversation.DEBUG_UI_SOUND then
			IAprintDebug("IAConversation:update", "uiSample finished, deleting: " .. tostring(self.uiSample))
		end
		delete(self.uiSample)
		self.uiSample = nil
	end
	if self.currentSample ~= nil and not isVoiceSamplePlaying(self.currentSample) then
		deleteVoiceSample(self.currentSample)
		self.currentSample = nil
		-- Pause before the next voice clip so lines do not run together.
		-- Skip the pause between segments of the same logical entry (multi-segment dynamic conversation lines)
		-- so the segments play back-to-back without an audible gap.
		local justFinished = self._activePlaybackQueueItem
		local wasIntermediateSegment = justFinished ~= nil and justFinished.isLastSegment == false
		if not wasIntermediateSegment then
			self.advanceDelay = math.max(IAConversation.VOICE_LINE_GAP_MILLISECONDS, self.advanceDelay)
		else
			self.advanceDelay = 150
			--Shorter gap between segments of the same line, if any (e.g. for dynamic conversations with multiple voice clips per subtitle). Adjust as needed or make it a constant.
		end
	end
	if self.advanceDelay > 0 then
		self.advanceDelay = self.advanceDelay - dt
		if self.advanceDelay <= 0 then
			self.advanceDelay = 0
			self.pendingAutoAdvance = true
		end
	end
	-- Drain multi-segment queue before advancing the conversation graph (pendingAutoAdvance + non-empty queue).
	if self.pendingAutoAdvance then
		IAprintDebug(
			"IAConversation:update",
			("pendingAutoAdvance: queueSize=%s currentSample=%s"):format(
				tostring(self.playbackQueue and #self.playbackQueue or 0),
				tostring(self.currentSample ~= nil)),
			nil, nil, nil)
		local q = self.playbackQueue
		if q ~= nil and #q > 0 and self.currentSample == nil then
			self.pendingAutoAdvance = false
		else
			local meta = self._activePlaybackQueueItem
			if meta ~= nil and meta.isLastSegment == true and meta.logicalEntryId ~= nil then
				self:_invokeEntryPlaybackEndCallback(tostring(meta.logicalEntryId))
			end
			self._activePlaybackQueueItem = nil
			self:advanceNext()
		end
	end
	if self.currentSample == nil and self.playbackQueue and #self.playbackQueue > 0 and self.advanceDelay <= 0 then
		self:_playNextInQueue()
	end
end

--- Called when the GUI was closed by the engine (e.g. ESC) so the dialog is already gone: stop audio, restore cursor, clear refs. Do not call closeDialog.
function IAConversation:onExternalDialogClose()
	if IAConversation.DEBUG_DIALOG_ON_CLOSE then
		local hasBinding = g_inputBinding ~= nil
		local canGet = hasBinding and g_inputBinding.getShowMouseCursor ~= nil
		local canSet = hasBinding and g_inputBinding.setShowMouseCursor ~= nil
		IAprintDebug("IAConversation:onExternalDialogClose", string.format(
			"cursorBefore=%s hasInputBinding=%s getCursor=%s setCursor=%s situation=%s",
			tostring(self._cursorVisibleBeforeDialog),
			tostring(hasBinding),
			tostring(canGet),
			tostring(canSet),
			tostring(self.situation ~= nil)
		))
	end
	if self.currentSample ~= nil then
		deleteVoiceSample(self.currentSample)
		self.currentSample = nil
	end
	self.playbackQueue = {}
	self._activePlaybackQueueItem = nil
	self.currentId = nil
	self.nextOptions = nil
	self.isChoicePoint = false
	self.pendingAutoAdvance = false
	self.advanceDelay = 0
	self.dialogController = nil
	self.npcName = "Neighbour"
	self.neighbour = nil
	self._lastState = nil
	self._mainMenuOptions = nil
	self.entryPlaybackEndCallbacks = nil
	self.entrySelectImmediateCallbacks = nil
	self.pendingGoodbyeClose = false
	self._goodbyePriorRelationship = nil
	self.phoneMenuEnabled = false
	self.phoneCallPhase = nil
	self.phonePendingTree = nil
	self.phonePendingQuestOffer = false
	self.phonePendingQuestId = nil
	self.phoneDeclineEntryId = nil
	self.questConversationFlag = nil
	--IAprintDebug("IAConversation:onExternalDialogClose", "_cursorVisibleBeforeDialog=" .. tostring(self._cursorVisibleBeforeDialog))
	IAConversation._hideMouseCursorAfterConversation()
	if IAConversation.DEBUG_DIALOG_ON_CLOSE then
		IAprintDebug("IAConversation:onExternalDialogClose", "setShowMouseCursor(false) (after conversation)")
	end
	self._cursorVisibleBeforeDialog = nil
	self.dialog = nil
	local wasStandalonePhone = self.isStandalonePhoneCall == true
	local wasPhoneCall = wasStandalonePhone or self.isPhoneCallConversation == true
	self.isStandalonePhoneCall = false
	self.isPhoneCallConversation = false
	if wasStandalonePhone then
		self:stopPhoneBackgroundSound()
	end
	-- Force-closing a phone call (e.g. ESC): the speaking voice was already stopped above; play the hang-up sound.
	if wasPhoneCall then
		self:playUiSound(IAConversationAssets.HANG_UP_SOUND)
	end
	if self.situation ~= nil then
		self.situation.activeDialog = nil
		self.situation.dialogController = nil
		self.situation.conversationCurrentId = 0
		self.situation.conversationNextOptions = nil
		self.situation = nil
	end
	if wasStandalonePhone and IANeighbours ~= nil and type(IANeighbours.onStandalonePhoneConversationClosed) == "function" then
		IANeighbours.onStandalonePhoneConversationClosed(self)
	end
end

--- Stop and release current voice sample; close dialog; clear playback queue, choice state, and references.
-- @param resumeFieldworkAfterGoodbye boolean|nil if true, fieldwork resumes (only for explicit Goodbye); ESC/menu close uses onExternalDialogClose and must not pass this.
function IAConversation:stop(resumeFieldworkAfterGoodbye)
	local wasStandalonePhone = self.isStandalonePhoneCall == true
	local wasPhoneCall = wasStandalonePhone or self.isPhoneCallConversation == true
	self.isStandalonePhoneCall = false
	self.isPhoneCallConversation = false
	if wasStandalonePhone then
		self:stopPhoneBackgroundSound()
	end
	-- Do NOT delete uiSample here: goodbye triggers stop() immediately after starting the sound.
	-- Let update() delete it once playback has finished.
	-- Stop the speaking character/player voice before playing the hang-up sound.
	if self.currentSample ~= nil then
		deleteVoiceSample(self.currentSample)
		self.currentSample = nil
	end
	if wasPhoneCall then
		self:playUiSound(IAConversationAssets.HANG_UP_SOUND)
	end
	self.playbackQueue = {}
	self._activePlaybackQueueItem = nil
	self.currentId = nil
	self.nextOptions = nil
	self.isChoicePoint = false
	self.pendingAutoAdvance = false
	self.advanceDelay = 0
	self.dialogController = nil
	self.npcName = "Neighbour"
	self.neighbour = nil
	self._lastState = nil
	self._mainMenuOptions = nil
	self.entryPlaybackEndCallbacks = nil
	self.entrySelectImmediateCallbacks = nil
	self.pendingGoodbyeClose = false
	self._goodbyePriorRelationship = nil
	self.phoneMenuEnabled = false
	self.phoneCallPhase = nil
	self.phonePendingTree = nil
	self.phonePendingQuestOffer = false
	self.phonePendingQuestId = nil
	self.phoneDeclineEntryId = nil
	self.phoneGoodbyePending = false
	self.questConversationFlag = nil
	if self.situation ~= nil then
		self.situation.activeDialog = nil
		self.situation.dialogController = nil
		local sit = self.situation
		self.situation = nil
		if resumeFieldworkAfterGoodbye == true and sit.resumeFieldworkAfterConversation ~= nil then
			sit:resumeFieldworkAfterConversation()
		end
	end
	self:_hideDialog()
	if wasStandalonePhone and IANeighbours ~= nil and type(IANeighbours.onStandalonePhoneConversationClosed) == "function" then
		IANeighbours.onStandalonePhoneConversationClosed(self)
	end
end
