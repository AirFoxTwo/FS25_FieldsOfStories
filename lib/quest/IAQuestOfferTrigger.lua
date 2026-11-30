--
-- FS25 - InteractiveNeighbours - Quest Offer Trigger
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 16.10.2026
-- @Version: 1.0.0.0
-- Quest-offer intent provider of the shared inbound call scheduler (R19 / M1). This module no
-- longer schedules anything itself: IAGameLoopHelper:evaluatePlayerCallTrigger owns the call
-- timing (ring window per character, hourly slots, retry gap, independent per-day category cap, global
-- inbound cooldown and the blocking gates) and asks here for an intent:
--   pickQuestOfferForNeighbour(neighbour) -> runtime|nil   (quest to offer in this slot)
--   showQuestOfferCall(neighbour, runtime) -> boolean      (ring it; true only when shown)
-- The scheduler serves a quest intent before a contract intent, so a startable quest becomes the
-- player's story entry and the neighbour's contract offer keeps the following slot.
--
-- The conversation is loaded from conversations/<characterId>/quest/<questId>/offer/conversation.xml
-- when present. Without a conversation file the quest is not an offer candidate (no silent phone
-- ring with no text), so content authors can ship the topic gradually.
--
-- Acceptance is declarative: the offer conversation's accept entry carries startQuest="<questId>"
-- (consumed by IAConversation); declining or missing the call simply does nothing.

IAQuestOfferTrigger = {}

IAQuestOfferTrigger.TOPIC_QUEST_OFFER = "quest_offer"

-- Deprecated shims without any effect. The quest-offer cadence is the contract call scheduler's
-- (IAGameLoopHelper:evaluatePlayerCallTrigger); the old real-time start delay, the wall-clock
-- spacing between offers and the per-character attempt day key are gone. Kept because older
-- debug notes and test helpers may still read the names.
IAQuestOfferTrigger.OFFER_DAY_INTERVAL = 1
IAQuestOfferTrigger.FIRST_OFFER_DELAY_SEC = 0
IAQuestOfferTrigger.OFFER_MIN_INTERVAL_SEC = 0

-- ============================================================================
-- Offer conversation helpers
-- ============================================================================

--- Load a quest-offer conversation. Primary source is the per-quest smalltalk-style folder
--- conversations/<charId>/quest/<questId>/offer/conversation.xml (NPC speaks first, the player
--- picks accept/decline; the accept entry carries startQuest="<questId>"). Falls back to the
--- quest's embedded <offer> entries for self-contained quests without a folder.
local function loadOfferConversation(characterId, runtime)
	if IAConversation == nil or type(IAConversation.new) ~= "function" then
		return nil
	end
	local questId = runtime ~= nil and runtime.definition ~= nil and runtime.definition.id or nil
	local conv = IAConversation.new()
	if characterId ~= nil and questId ~= nil and type(conv.loadFromDirectory) == "function" then
		local folder = string.format("conversations/%s/quest/%s/offer", tostring(characterId), tostring(questId))
		local xmlPath = (IANeighbours ~= nil and IANeighbours.dir or "") .. folder .. "/conversation.xml"
		if fileExists == nil or fileExists(xmlPath) then
			if conv:loadFromDirectory(folder, false, nil) then
				return conv
			end
		end
	end
	-- Embedded <offer> entries (fallback; same NPC-first authoring convention).
	if runtime ~= nil and runtime.definition ~= nil and runtime.definition.offerEntries ~= nil
		and #runtime.definition.offerEntries > 0 and type(conv.loadFromEntries) == "function" then
		if conv:loadFromEntries(runtime.definition.offerEntries) then
			return conv
		end
	end
	return nil
end

--- True when the quest ships an offer conversation (own folder or embedded <offer> entries).
local function hasOfferConversation(characterId, runtime)
	if runtime == nil or runtime.definition == nil or runtime.definition.id == nil then
		return false
	end
	if runtime.definition.offerEntries ~= nil and #runtime.definition.offerEntries > 0 then
		return true
	end
	if characterId == nil then
		return false
	end
	local folder = string.format("conversations/%s/quest/%s/offer", tostring(characterId), tostring(runtime.definition.id))
	local xmlPath = (IANeighbours ~= nil and IANeighbours.dir or "") .. folder .. "/conversation.xml"
	return fileExists == nil or fileExists(xmlPath)
end

--- Deterministic string hash (djb2, 31-bit) used to rotate quest offers per character + day.
local function rotationHash(value)
	if value == nil then
		return 0
	end
	local h = 5381
	for i = 1, #value do
		h = (h * 33 + string.byte(value, i)) % 2147483647
	end
	return h
end

--- Intent provider for the shared call scheduler: one of this character's quests that is
--- offerable (relationship gate), startable right now and ringable over the phone.
--- R23 M6: instead of always returning the lowest minRelationshipLevel candidate (which let
--- level-1 quests starve higher-level ones forever), all valid candidates are collected and one
--- is chosen by a deterministic day rotation. When no in-game day key is available (headless/test)
--- the historical first-candidate behaviour is kept.
--- Pure lookup - no timing, no state change, no ring.
--- @param table neighbour IANeighbour instance
--- @return table|nil IAQuestRuntime
function IAQuestOfferTrigger.pickQuestOfferForNeighbour(neighbour)
	if neighbour == nil or not neighbour.initialized or neighbour.id == nil then
		return nil
	end
	local manager = IANeighbours ~= nil and IANeighbours.questManager or nil
	if manager == nil or type(manager.getOfferableQuestsForNeighbour) ~= "function" then
		return nil
	end
	local valid = {}
	for _, runtime in ipairs(manager:getOfferableQuestsForNeighbour(neighbour) or {}) do
		if runtime ~= nil and runtime.definition ~= nil and runtime.definition.id ~= nil
			and manager:isQuestStartable(runtime.definition.id, neighbour.id)
			and hasOfferConversation(neighbour.id, runtime) then
			table.insert(valid, runtime)
		end
	end
	if #valid == 0 then
		return nil
	end
	local dayKey = nil
	if manager ~= nil and type(manager.getQuestDayKey) == "function" then
		local ok, key = IAsafeCall("IAQuestOfferTrigger.getQuestDayKey",
			manager.getQuestDayKey, manager)
		if ok then
			dayKey = key
		end
	end
	if dayKey == nil then
		-- Headless/test path without an in-game calendar: keep the historical deterministic pick.
		return valid[1]
	end
	local rotationKey = tostring(neighbour.id) .. ":" .. tostring(dayKey)
	local index = (rotationHash(rotationKey) % #valid) + 1
	return valid[index]
end

--- Ring a picked quest offer. Called by the shared call scheduler inside a call slot; returns
--- true only when the ring was really shown, so a blocked attempt consumes no slot, no day and
--- no budget. The scheduler owns the 180 s inbound cooldown, so this ring does not bypass it.
--- @param table neighbour IANeighbour instance
--- @param table runtime IAQuestRuntime
--- @return boolean
function IAQuestOfferTrigger.showQuestOfferCall(neighbour, runtime)
	if neighbour == nil or runtime == nil or runtime.definition == nil or runtime.definition.id == nil then
		return false
	end
	local conv = loadOfferConversation(neighbour.id, runtime)
	if conv == nil then
		return false
	end
	local payload = {
		neighbourId = neighbour.id,
		neighbourName = neighbour.name,
		conversation = conv,
		questOffer = {
			questId = runtime.definition.id,
			neighbourId = neighbour.id,
			conversation = conv,
			observedConversationStarted = false,
		},
	}
	local ok = IANeighbours ~= nil and type(IANeighbours.tryShowIncomingPhoneRing) == "function"
		and IANeighbours.tryShowIncomingPhoneRing(neighbour, payload)
	if not ok then
		IAprintDebug("IAQuestOfferTrigger", string.format("quest offer ring blocked: %s -> %s", tostring(neighbour.name), tostring(runtime.definition.id)), neighbour, nil, nil)
		return false
	end
	neighbour.questOfferPending = payload.questOffer
	IAprintDebug("IAQuestOfferTrigger", string.format("quest offer ringing: %s -> %s", tostring(neighbour.name), tostring(runtime.definition.id)), neighbour, nil, nil)
	return true
end

--- Monitor a pending offer: just release the pending flag once the call has finished (answered or
--- missed). Quest start/decline is declarative: the offer conversation's accept entry carries
--- startQuest="<questId>" (consumed by IAConversation), a decline/missed call simply does nothing.
function IAQuestOfferTrigger.tickPendingOffer(neighbour)
	if neighbour == nil or neighbour.questOfferPending == nil then
		return
	end
	local offer = neighbour.questOfferPending
	local payload = IANeighbours ~= nil and IANeighbours._incomingPhonePayload or nil
	if payload ~= nil and payload.questOffer == offer then
		-- Still ringing / unanswered.
		return
	end
	local conv = offer.conversation
	if conv ~= nil and IANeighbours ~= nil and IANeighbours.activeStandalonePhoneConversation == conv then
		-- Call still open.
		return
	end
	IAprintDebug("IAQuestOfferTrigger", string.format("quest offer call finished: %s -> %s", tostring(neighbour.name), tostring(offer.questId)), neighbour, nil, nil)
	neighbour.questOfferPending = nil
end

--- Force-offer a specific quest through the phone pipeline (console/tests). Rings the quest-offer
--- conversation for the giver immediately and marks a pending offer so the accept/decline flow in
--- tickPendingOffer resolves it: answering and finishing the call starts the quest, declining or
--- missing the call leaves it unstarted.
function IAQuestOfferTrigger.offerQuestById(owner, questId)
	if owner == nil or questId == nil or questId == "" then
		return false, "missing owner/questId"
	end
	local manager = (IANeighbours ~= nil and IANeighbours.questManager) or (owner.questManager)
	if manager == nil or type(manager.getRuntimeById) ~= "function" then
		return false, "quest manager not available"
	end
	local runtime = manager:getRuntimeById(questId)
	if runtime == nil or runtime.definition == nil then
		return false, "quest not found: " .. tostring(questId)
	end
	if runtime.definition.disabled == true then
		local reason = runtime.definition.disabledReason or "no reason documented"
		IAprintDebug("IAQuestOfferTrigger.offerQuestById",
			"refused offer of disabled quest " .. tostring(questId) .. ": " .. tostring(reason))
		return false, "quest is disabled: " .. tostring(reason)
	end
	local characterId = runtime.definition.character
	local giver = nil
	if owner.neighbours ~= nil then
		for _, neighbour in pairs(owner.neighbours) do
			if neighbour ~= nil and not neighbour.isDeleted and neighbour.id ~= nil
				and tostring(neighbour.id) == tostring(characterId) then
				giver = neighbour
				break
			end
		end
	end
	if giver == nil then
		return false, "quest giver not found (character " .. tostring(characterId) .. ")"
	end
	local conv = loadOfferConversation(giver.id, runtime)
	if conv == nil then
		return false, "no quest-offer conversation authored"
	end
	local payload = {
		neighbourId = giver.id,
		neighbourName = giver.name,
		conversation = conv,
		questOffer = {
			questId = questId,
			neighbourId = giver.id,
			conversation = conv,
			observedConversationStarted = false,
		},
		skipGlobalInboundWallClock = true,
	}
	local ok = IANeighbours ~= nil and type(IANeighbours.tryShowIncomingPhoneRing) == "function"
		and IANeighbours.tryShowIncomingPhoneRing(giver, payload)
	if ok then
		giver.questOfferPending = payload.questOffer
		IAprintDebug("IAQuestOfferTrigger", string.format("forced quest offer ringing: %s -> %s", tostring(giver.name), tostring(questId)), giver, nil, nil)
		return true, nil
	end
	return false, "phone ring blocked (menu open, another call pending or player in conversation)"
end

--- Resolve pending quest offers (answered or missed calls). Scheduling of new offers lives in the
--- shared call scheduler (IAGameLoopHelper:evaluatePlayerCallTrigger); this pass only releases the
--- pending marker once the call is over, so it is safe to call every frame.
function IAQuestOfferTrigger.tick(owner)
	if owner == nil or owner.BlockMod == true or owner.removeModRequested == true then
		return
	end
	if owner.neighbours == nil then
		return
	end
	for _, neighbour in pairs(owner.neighbours) do
		if neighbour ~= nil and neighbour.questOfferPending ~= nil then
			IAQuestOfferTrigger.tickPendingOffer(neighbour)
		end
	end
end

return IAQuestOfferTrigger
