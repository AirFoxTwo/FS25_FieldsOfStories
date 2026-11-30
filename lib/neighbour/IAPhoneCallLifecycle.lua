--
-- IAPhoneCallLifecycle.lua — inbound/outbound phone call lifecycle and phone shell state.
--
-- Extracted verbatim from IANeighbours.lua (entry-point split); every symbol stays an
-- IANeighbours member so all existing IANeighbours:foo(...) call sites keep working.
--
function IANeighbours.stopIncomingCallRingSound()
	if IANeighbours._incomingCallRingSample ~= nil then
		delete(IANeighbours._incomingCallRingSample)
		IANeighbours._incomingCallRingSample = nil
	end
end

--- True when a ring ended WITHOUT the player answering it (timeout, ring clip finished, phone closed).
--- R19: these three reasons are what makes a call a "missed call" for the contact list.
--- @param string|nil reason `IncomingCallEndReason.*`
--- @return boolean
function IANeighbours.isMissedCallReason(reason)
	return reason == IANeighbours.IncomingCallEndReason.MISSED_RING_FINISHED
		or reason == IANeighbours.IncomingCallEndReason.MISSED_TIMEOUT
		or reason == IANeighbours.IncomingCallEndReason.PHONE_DIALOG_CLOSED
end

--- Neighbour behind an id (both `neighbours[id]` and a linear id scan, same as the phone GUI).
--- @param number|string|nil id
--- @return table|nil IANeighbour
function IANeighbours.getNeighbourById(id)
	if id == nil or type(IANeighbours.neighbours) ~= "table" then
		return nil
	end
	local direct = IANeighbours.neighbours[id]
	if direct ~= nil and tonumber(direct.id) == tonumber(id) then
		return direct
	end
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if type(neighbour) == "table" and tonumber(neighbour.id) == tonumber(id) then
			return neighbour
		end
	end
	return nil
end

--- Record an unanswered incoming ring on the neighbour (R19 missed calls).
--- Fields on the IANeighbour: `missedCallCount`, `missedCallAtWallClock` (real seconds since map
--- start, `_wallClockSec`), `missedCallAtGameTime` ("HH:MM", in-game clock at the time),
--- `missedCallAtGameHours` (same instant as in-game hours, e.g. 13.5 - persisted), `missedCallContext`
--- (quest/contract id when the ring carried one, else nil), `missedCallQuestId` (persisted call
--- context) and `missedCallWasContract` (persisted: the ring offered a contract instead of a quest).
--- Cleared by `IANeighbours.clearMissedCall` when the player calls the contact back, and by
--- `IANeighbours.pruneStaleMissedCalls` when the concern cannot be delivered any more (R38 / C1).
--- @param table|nil payload `_incomingPhonePayload`
--- @param string reason `IncomingCallEndReason.*`
--- @return table|nil neighbour marked
function IANeighbours.markMissedCall(payload, reason)
	if payload == nil then
		return nil
	end
	local neighbour = IANeighbours.getNeighbourById(payload.neighbourId)
	if neighbour == nil then
		return nil
	end
	neighbour.missedCallCount = (tonumber(neighbour.missedCallCount) or 0) + 1
	neighbour.missedCallAtWallClock = IANeighbours._wallClockSec or 0
	neighbour.missedCallAtGameTime = nil
	neighbour.missedCallAtGameHours = nil
	local environment = g_currentMission ~= nil and g_currentMission.environment or nil
	if environment ~= nil and environment.currentHour ~= nil and environment.currentMinute ~= nil then
		local hour = math.floor(tonumber(environment.currentHour) or 0)
		local minute = math.floor(tonumber(environment.currentMinute) or 0)
		neighbour.missedCallAtGameTime = string.format("%02d:%02d", hour, minute)
		neighbour.missedCallAtGameHours = hour + minute / 60
	end
	-- The call context decides what the callback replays: the offered quest, or the contract offer.
	local questId = payload.questOffer ~= nil and payload.questOffer.questId or payload.questId
	neighbour.missedCallQuestId = questId ~= nil and tostring(questId) or nil
	neighbour.missedCallWasContract = payload.isContractFieldMissionOffer == true
	neighbour.missedCallContext = neighbour.missedCallQuestId or payload.contractId or nil
	neighbour.missedCallReason = reason
	-- Same session: keep the already built contract tree so the callback can replay it immediately.
	neighbour._missedCallOfferConversation = neighbour.missedCallWasContract and payload.conversation or nil
	IANeighbours.logPhoneShell("IANeighbours.markMissedCall", string.format(
		"missed call recorded for %s (count=%d reason=%s context=%s contract=%s)",
		tostring(neighbour.name), neighbour.missedCallCount, tostring(reason),
		tostring(neighbour.missedCallContext), tostring(neighbour.missedCallWasContract)))
	return neighbour
end

--- True while the neighbour has a missed call that the player has not reacted to yet.
--- @param table|nil neighbour IANeighbour
--- @return boolean
function IANeighbours.hasMissedCall(neighbour)
	return neighbour ~= nil and (tonumber(neighbour.missedCallCount) or 0) > 0
end

--- Drop the missed-call marker of a neighbour (contact called back).
--- Clears the in-memory and the persisted fields (see IAXMLHelper save path), so the next savegame
--- no longer carries the marker or its call context.
--- @param table|nil neighbour IANeighbour
--- @param boolean|nil quiet true = no per-contact log line (the caller reports one aggregated line)
function IANeighbours.clearMissedCall(neighbour, quiet)
	if neighbour == nil or not IANeighbours.hasMissedCall(neighbour) then
		return
	end
	neighbour.missedCallCount = 0
	neighbour.missedCallAtWallClock = nil
	neighbour.missedCallAtGameTime = nil
	neighbour.missedCallAtGameHours = nil
	neighbour.missedCallContext = nil
	neighbour.missedCallQuestId = nil
	neighbour.missedCallWasContract = false
	neighbour.missedCallReason = nil
	neighbour._missedCallOfferConversation = nil
	if quiet ~= true then
		IANeighbours.logPhoneShell("IANeighbours.clearMissedCall",
			("missed call marker cleared for %s"):format(tostring(neighbour.name)))
	end
end

--- What a missed-call callback can still deliver for a contact (R38 / C1), resolved BEFORE the
--- greeting plays so the greeting tree can match the real content (promise vs. apology).
--- One source of truth: the greeting choice (`startMissedCallBack`), the concern playback
--- (`IAConversation:startMissedCallBackConcern`) and the stale-marker prune all use this.
--- @param table|nil neighbour IANeighbour
--- @return table|nil concern `{ kind = "quest", questId = ... }` or `{ kind = "contract", conversation = ..., source = ... }`
--- @return boolean resolved true when the decision could be made (false = error / API missing, so a
---         caller must not treat the marker as stale)
function IANeighbours.resolveMissedCallConcern(neighbour)
	if neighbour == nil or not IANeighbours.hasMissedCall(neighbour) then
		return nil, false
	end
	if IAConversation == nil or type(IAConversation.resolveMissedCallBackConcern) ~= "function" then
		return nil, false
	end
	local ok, concern = IAsafeCall("IANeighbours.resolveMissedCallConcern",
		IAConversation.resolveMissedCallBackConcern, neighbour, {
			questId = neighbour.missedCallQuestId,
			wasContract = neighbour.missedCallWasContract == true,
			offerConversation = neighbour._missedCallOfferConversation,
		})
	if not ok then
		return nil, false
	end
	return concern, true
end

--- Drop every missed-call marker whose concern cannot be delivered any more (R38 / C1): a quest that
--- is no longer startable (taken/consumed, relationship gate, daily budget, offer window/time of day)
--- or a contract whose pending rows were resolved (15:00 fallback, accepted, expired). Without this
--- the contact keeps a red "missed call" row that leads to a callback with nothing to say.
--- Runs once per savegame load (see IAXMLHelper:loadData); a callback only clears its own contact
--- (see `startMissedCallBack`). One aggregated debug line for the whole pass (never a console line),
--- so a load does not spam.
--- @param string|nil reason "load"
--- @return number cleared markers dropped
function IANeighbours.pruneStaleMissedCalls(reason)
	local cleared = 0
	local names = {}
	if type(IANeighbours.neighbours) == "table" then
		for _, neighbour in pairs(IANeighbours.neighbours) do
			if IANeighbours.hasMissedCall(neighbour) then
				local concern, resolved = IANeighbours.resolveMissedCallConcern(neighbour)
				-- Only a *decided* "nothing deliverable" prunes; a failed resolution keeps the marker.
				if resolved == true and concern == nil then
					table.insert(names, tostring(neighbour.name or neighbour.id or "?"))
					IANeighbours.clearMissedCall(neighbour, true)
					cleared = cleared + 1
				end
			end
		end
	end
	if cleared > 0 then
		IAprintDebug("IANeighbours.pruneStaleMissedCalls",
			("reason=%s cleared %d stale missed-call marker(s): %s"):format(
				tostring(reason or "?"), cleared, table.concat(names, ", ")))
	end
	return cleared
end

--- Single exit path for pending contract/phone offer (payload + ring). See `IncomingCallEndReason` for why it ended.
--- Does not close IAPhoneDialogGUI; refreshes its widgets if it is the current dialog (idle layout when missed).
--- @param reason string `IncomingCallEndReason.*`
function IANeighbours.clearPendingIncomingPhoneOffer(reason)
	if IATestRunner ~= nil and IATestRunner.onPhoneRingEnd ~= nil then
		IATestRunner.onPhoneRingEnd(reason)
	end
	if IANeighbours._incomingPhonePayload == nil then
		return
	end
	local shouldStopNotAnsweredConversation = reason == IANeighbours.IncomingCallEndReason.DECLINED
		or reason == IANeighbours.IncomingCallEndReason.PHONE_DIALOG_CLOSED
	local p = IANeighbours._incomingPhonePayload
	if shouldStopNotAnsweredConversation and p ~= nil and p.conversation ~= nil and type(p.conversation.stop) == "function" then
		p.conversation:stop()
	end
	-- R19 missed calls: an unanswered ring (timeout, ring clip finished, or the player closed the
	-- shell without answering) leaves a marker on the neighbour; the contact list sorts those first.
	if IANeighbours.isMissedCallReason(reason) then
		IANeighbours.markMissedCall(p, reason)
	end
	IANeighbours._incomingPhonePayload = nil
	IANeighbours.pendingIncomingPhoneNeighbourId = nil
	IANeighbours._pendingIncomingPhoneStartedWallClockSec = nil
	IANeighbours.stopIncomingCallRingSound()
	if IANeighbours.debug and reason ~= nil then
		local missed = reason == IANeighbours.IncomingCallEndReason.MISSED_RING_FINISHED or reason == IANeighbours.IncomingCallEndReason.MISSED_TIMEOUT
		if missed then
			IAprintDebug("IANeighbours.clearPendingIncomingPhoneOffer", "MISSED / not answered — reason=" .. tostring(reason))
		end
	end
	if IAPhoneDialogGUI ~= nil and type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
		IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
	end
end

--- While `_incomingPhonePayload` is set: enforce `PENDING_INCOMING_PHONE_MAX_SEC`. `MISSED_RING_FINISHED` only if the sample stops without us deleting it (non-loop / engine
--- edge case); looping ring normally ends via timeout or `clearPendingIncomingPhoneOffer`.
function IANeighbours.updatePendingIncomingPhoneLifecycle()
	if IANeighbours._incomingPhonePayload == nil then
		return
	end
	local now = IANeighbours._wallClockSec or 0
	local started = IANeighbours._pendingIncomingPhoneStartedWallClockSec
	if started ~= nil and IANeighbours.PENDING_INCOMING_PHONE_MAX_SEC ~= nil and IANeighbours.PENDING_INCOMING_PHONE_MAX_SEC > 0 then
		if now - started >= IANeighbours.PENDING_INCOMING_PHONE_MAX_SEC then
			IANeighbours.clearPendingIncomingPhoneOffer(IANeighbours.IncomingCallEndReason.MISSED_TIMEOUT)
			return
		end
	end
	local sample = IANeighbours._incomingCallRingSample
	if sample ~= nil and isSamplePlaying ~= nil and not isSamplePlaying(sample) then
		IANeighbours.clearPendingIncomingPhoneOffer(IANeighbours.IncomingCallEndReason.MISSED_RING_FINISHED)
	end
end

function IANeighbours.playIncomingCallRingSound()
	IANeighbours.stopIncomingCallRingSound()
	if IANeighbours.dir == nil then
		return
	end
	local fileName = Utils.getFilename("sound/incoming_call.ogg", IANeighbours.dir)
	if fileName == nil or fileName == "" or not fileExists(fileName) then
		return
	end
	local sample = createSample("IANeighbours_incoming_call")
	if sample == nil or sample == 0 then
		return
	end
	if not loadSample(sample, fileName, false) then
		delete(sample)
		return
	end
	local loops = IANeighbours.INCOMING_CALL_RING_SAMPLE_LOOPS
	if loops == nil then
		loops = 0
	end
	playSample(sample, loops, 0.6, 0, 0, 0)
	IANeighbours._incomingCallRingSample = sample
end

-- ============================================================================
-- Outgoing (player-initiated) call: post-quest completion conversation.
-- The player calls the character; a phone WAITING tone plays while dialling and the
-- conversation starts after OUTGOING_CALL_CONNECT_DELAY_SEC. The incoming ring pipeline
-- (_incomingPhonePayload / pendingIncomingPhoneNeighbourId / PENDING_INCOMING_PHONE_MAX_SEC)
-- is never touched by this flow.
-- ============================================================================

--- Resolve the waiting-tone candidates that exist on disk, in priority order:
---   1. sound/outgoing_call.ogg        (waiting tone)
---   2. sound/phone_background_1.ogg   (shipped last resort)
--- Missing files are skipped silently (no error) so the feature works before a tone is supplied.
--- @return table list of absolute filenames from Utils.getFilename, in priority order (may be empty)
function IANeighbours.getOutgoingCallWaitingSoundCandidates()
	local resolved = {}
	if IANeighbours.dir == nil then
		return resolved
	end
	local relativeCandidates = {
		IANeighbours.OUTGOING_CALL_WAITING_SOUND,
		IANeighbours.OUTGOING_CALL_WAITING_FALLBACK_SOUND,
	}
	for _, relativePath in ipairs(relativeCandidates) do
		if relativePath ~= nil and relativePath ~= "" then
			local fileName = Utils.getFilename(relativePath, IANeighbours.dir)
			if fileName ~= nil and fileName ~= "" and (fileExists == nil or fileExists(fileName)) then
				resolved[#resolved + 1] = fileName
			end
		end
	end
	return resolved
end

--- Resolve the waiting-tone audio file: the waiting tone ogg, else the shipped fallback.
--- Missing files are skipped silently (no error) so the feature works before a tone is supplied.
--- @return string|nil absolute filename from Utils.getFilename, or nil when no candidate exists
function IANeighbours.getOutgoingCallWaitingSoundPath()
	local candidates = IANeighbours.getOutgoingCallWaitingSoundCandidates()
	return candidates[1]
end

--- Stop and release the outgoing waiting tone sample (best-effort, safe to call when not playing).
--- @param string|nil reason forwarded to IATestRunner.onOutgoingCallWaitingToneStop
function IANeighbours.stopOutgoingCallWaitingSound(reason)
	if IANeighbours._outgoingCallWaitingSample == nil then
		return
	end
	delete(IANeighbours._outgoingCallWaitingSample)
	IANeighbours._outgoingCallWaitingSample = nil
	if IATestRunner ~= nil and IATestRunner.onOutgoingCallWaitingToneStop ~= nil then
		IATestRunner.onOutgoingCallWaitingToneStop(reason)
	end
end

--- Start the looping waiting tone for the outgoing call (loops = 0 -> repeat until stopped).
--- Walks the existing candidates in priority order and moves on when createSample/loadSample fails,
--- so an unreadable waiting tone cannot prevent the shipped ogg fallback from playing.
--- @return boolean true only when a sample is now playing
function IANeighbours.playOutgoingCallWaitingSound()
	IANeighbours.stopOutgoingCallWaitingSound()
	local candidates = IANeighbours.getOutgoingCallWaitingSoundCandidates()
	if #candidates == 0 then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours.playOutgoingCallWaitingSound", "no waiting tone file (sound/outgoing_call.ogg and sound/phone_background_1.ogg both missing)")
		end
		return false
	end
	for _, fileName in ipairs(candidates) do
		local sample = nil
		-- An unsupported codec may raise instead of returning false; never abort the call flow.
		local created = IAsafeCall("IAPhoneCallLifecycle.createWaitingSample", function()
			sample = createSample("IANeighbours_outgoing_call_waiting")
		end)
		if created and sample ~= nil and sample ~= 0 then
			local playing = false
			IAsafeCall("IAPhoneCallLifecycle.loadWaitingSample", function()
				if loadSample(sample, fileName, false) then
					playSample(sample, 0, IANeighbours.OUTGOING_CALL_WAITING_VOLUME, 0, 0, 0)
					playing = true
				end
			end)
			if playing then
				IANeighbours._outgoingCallWaitingSample = sample
				if IATestRunner ~= nil and IATestRunner.onOutgoingCallWaitingToneStart ~= nil then
					IATestRunner.onOutgoingCallWaitingToneStart(fileName)
				end
				return true
			end
			IAsafeCall("IAPhoneCallLifecycle.deleteWaitingSample", function() delete(sample) end)
		end
	end
	-- Every existing candidate was rejected by the engine (e.g. unsupported codec): one debug line only.
	if IANeighbours.debug then
		IAprintDebug("IANeighbours.playOutgoingCallWaitingSound", "no playable waiting tone (tried " .. tostring(#candidates) .. " existing file(s))")
	end
	return false
end

--- @return boolean true while an outgoing call is dialling (waiting tone phase)
function IANeighbours.isOutgoingCallPending()
	return IANeighbours._outgoingCallPayload ~= nil
end

--- @param IAConversation conv conversation to test against
--- @return boolean true when the dialling outgoing call belongs to this conversation
function IANeighbours.isOutgoingCallPendingForConversation(conv)
	local p = IANeighbours._outgoingCallPayload
	return p ~= nil and conv ~= nil and p.conversation == conv
end

--- @return table|nil outgoing payload { neighbourId, neighbourName, conversation, startedWallClockSec }
function IANeighbours.getOutgoingCallPayload()
	return IANeighbours._outgoingCallPayload
end

--- Player-initiated OUTGOING call (generic quest entry point).
--- Used by quest `phone_call` steps with <outgoing>true</outgoing> (e.g. martin_survey: call Emma
--- and ask where she is) and by the post-quest completion conversation. Semantics are identical:
--- the PLAYER calls the character. See startOutgoingQuestCompletionCall for the details.
--- @param IANeighbour giver character being called
--- @param IAConversation conv prepared, not yet started conversation
--- @return boolean true when the call started dialling
function IANeighbours.startOutgoingQuestCall(giver, conv)
	return IANeighbours.startOutgoingQuestCompletionCall(giver, conv)
end

--- Player dialled a character who is asleep (`IANeighbour:isAsleep`): the phone shows the outgoing
--- layout with "No answer" for OUTGOING_CALL_NO_ANSWER_SEC and then returns to the contact list.
--- Nothing else happens - no waiting tone, no conversation, no relationship score, no missed-call
--- marker (the player called, the character simply did not pick up) and no call slot/budget is
--- consumed. The shell is opened/repainted through the normal outgoing payload, so the idle branch of
--- IAPhoneDialogGUI:refreshPhoneScreenFromNeighboursState restores the contact list when the timer
--- expires (updateOutgoingCallLifecycle -> cancelOutgoingQuestCompletionCall).
--- @param table|nil contact IANeighbour
--- @param string|nil reason IANeighbours.OUTGOING_CALL_NO_ANSWER_SLEEP
--- @return boolean true when the "No answer" state is on screen
function IANeighbours.startNoAnswerOutgoingCall(contact, reason)
	if contact == nil or contact.id == nil then
		return false
	end
	if IANeighbours._outgoingCallPayload ~= nil or IANeighbours._incomingPhonePayload ~= nil then
		return false
	end
	if IANeighbours.activeStandalonePhoneConversation ~= nil then
		return false
	end
	local noAnswerReason = reason or IANeighbours.OUTGOING_CALL_NO_ANSWER_SLEEP
	IANeighbours._outgoingCallPayload = {
		neighbourId = contact.id,
		neighbourName = contact.name,
		conversation = nil,
		startedWallClockSec = IANeighbours._wallClockSec or 0,
		waitingSoundAttempts = 0,
		-- Read by IAPhoneDialogGUI (message line) and updateOutgoingCallLifecycle (end after the timer).
		noAnswer = true,
		noAnswerReason = noAnswerReason,
		noAnswerUntilWallClockSec = (IANeighbours._wallClockSec or 0) + IANeighbours.OUTGOING_CALL_NO_ANSWER_SEC,
	}
	-- No waiting tone: the line never rings, so there is nothing to play.
	if not IANeighbours.isPhoneDialogInGuiStack() then
		if g_gui ~= nil then
			local dialog = g_gui:showDialog("IAPhoneDialogGUI")
			if dialog ~= nil and dialog.target ~= nil then
				if dialog.target.setDialog ~= nil then
					dialog.target:setDialog(dialog)
				end
				if dialog.target.refreshPhoneScreenFromNeighboursState ~= nil then
					dialog.target:refreshPhoneScreenFromNeighboursState()
				end
			end
		end
	elseif IAPhoneDialogGUI ~= nil and type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
		IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
	end
	IANeighbours.refreshActiveConversationState()
	IANeighbours.logPhoneShell("IANeighbours.startNoAnswerOutgoingCall",
		("no answer for %s (reason=%s) %s"):format(tostring(contact.name), tostring(noAnswerReason),
			IANeighbours.describePhoneShellState()))
	if IATestRunner ~= nil and type(IATestRunner.emit) == "function" then
		IATestRunner.emit("phone", "no_answer", {
			msg = string.format("no_answer reason=%s charId=%s name=%s",
				tostring(noAnswerReason), tostring(contact.id), tostring(contact.name)),
			reason = tostring(noAnswerReason),
			charId = tostring(contact.id),
			name = tostring(contact.name),
			source = "outgoing_dial",
			seconds = tostring(IANeighbours.OUTGOING_CALL_NO_ANSWER_SEC),
		})
	end
	return true
end

--- Player calls back a contact with a missed call (R19). Instead of the normal greeting + menu the
--- call opens with the missed-call greeting ("Hi, you tried to call me?") and continues directly
--- with the original concern: the offered quest (`IAConversation:startPhoneQuestOffer(questId)`),
--- the contract offer of the missed ring when it is still at hand, or the normal call menu.
--- R38 / C1: the concern is resolved BEFORE the greeting loads, so a call whose quest/contract is
--- gone no longer promises "Here's what I wanted:" and then falls silent - it plays the apology
--- variant of the greeting (`conversations/hello_missed/2`) and opens the menu. A marker whose
--- concern is gone is cleared here instead of surviving as a permanent red "missed call" row.
--- Runs through the ordinary outgoing-call flow (dialling layout, waiting tone, auto-connect).
--- @param table|nil contact IANeighbour
--- @return boolean true when the callback started dialling
function IANeighbours.startMissedCallBack(contact)
	if contact == nil or contact.id == nil then
		return false
	end
	if not IANeighbours.hasMissedCall(contact) then
		return false
	end
	if IAConversation == nil or type(IAConversation.buildMissedCallGreetingConversation) ~= "function" then
		return false
	end
	local concern, resolved = IANeighbours.resolveMissedCallConcern(contact)
	-- Read the call context before any prune below: the stale marker is dropped, but the callback
	-- still has to log why it has nothing to deliver (kind=quest|contract source=empty).
	local questId, wasContract = contact.missedCallQuestId, contact.missedCallWasContract == true
	local offerConversation = contact._missedCallOfferConversation
	if resolved == true and concern == nil then
		-- Nothing left to deliver: the marker must not outlive its concern (R38 / C1).
		IANeighbours.clearMissedCall(contact)
	end
	local conv = IAConversation.buildMissedCallGreetingConversation(contact, concern ~= nil)
	if conv == nil then
		return false
	end
	conv.phoneMissedCallback = {
		questId = questId,
		wasContract = wasContract,
		offerConversation = offerConversation,
		resolved = concern,
	}
	local started = IANeighbours.startOutgoingQuestCall(contact, conv) == true
	if started then
		-- Successful callback: the marker and its context are gone on the next savegame too.
		IANeighbours.clearMissedCall(contact)
	end
	if IATestRunner ~= nil and type(IATestRunner.emit) == "function" then
		IATestRunner.emit("phone", "missed_callback_start", {
			msg = string.format("missed callback %s -> %s", tostring(contact.name), tostring(started)),
			charId = tostring(contact.id),
			questId = tostring(conv.phoneMissedCallback.questId or ""),
			wasContract = tostring(conv.phoneMissedCallback.wasContract),
			concern = concern ~= nil and tostring(concern.kind) or "none",
			greeting = tostring(conv.missedGreetingVariant or ""),
			started = tostring(started),
		})
	end
	return started
end

--- Player-initiated OUTGOING call for the post-quest completion conversation.
--- Opens the phone shell in the "calling / waiting" layout (IAPhoneDialogGUI reads the outgoing
--- payload), loops the waiting tone and answers automatically after OUTGOING_CALL_CONNECT_DELAY_SEC
--- (see updateOutgoingCallLifecycle). The caller passes a fully prepared, not yet started
--- IAConversation; it is played through the normal answered phone path, so the player may speak first.
--- @param IANeighbour giver character being called
--- @param IAConversation conv completion conversation
--- @return boolean true when the call started dialling
function IANeighbours.startOutgoingQuestCompletionCall(giver, conv)
	if giver == nil or giver.id == nil or conv == nil then
		return false
	end
	-- Anti-overlap: never stack on another call, offer ring or open dialog.
	if IANeighbours._outgoingCallPayload ~= nil or IANeighbours._incomingPhonePayload ~= nil then
		return false
	end
	if IANeighbours.activeStandalonePhoneConversation ~= nil then
		return false
	end
	-- Only an actually running conversation may block the dial. R17 follow-up: the phone shell being
	-- open for a pending <playerDial> quest call is not a conversation (see
	-- IANeighbours.refreshActiveConversationState), so the player can open the phone and press the
	-- contact button — previously this guard made that button dead
	-- (test_logs/quest_martin_survey_phone_open_defect.log).
	if IANeighbours.isPlayerInAnyConversation() then
		return false
	end
	if g_gui == nil then
		return false
	end
	if g_inGameMenu ~= nil and g_inGameMenu.isOpen == true then
		return false
	end
	if not IANeighbours.ensurePhoneDialogLoaded() then
		return false
	end

	IANeighbours._outgoingCallPayload = {
		neighbourId = giver.id,
		neighbourName = giver.name,
		conversation = conv,
		startedWallClockSec = IANeighbours._wallClockSec or 0,
		waitingSoundAttempts = 0,
	}
	IANeighbours.playOutgoingCallWaitingSound()

	-- Phone shell in the calling layout: set the payload first, then show the dialog so onOpen
	-- repaints it from the outgoing state (no incoming ring sample is involved).
	-- R17: when the player already has the phone open (pressed the survey contact button), keep that
	-- dialog and only repaint it instead of showing a second phone shell.
	-- R19: "already open" is the engine dialog list, not the stale `g_gui.currentDialog` name.
	if not IANeighbours.isPhoneDialogInGuiStack() then
		local dialog = g_gui:showDialog("IAPhoneDialogGUI")
		if dialog ~= nil then
			if dialog.target ~= nil and dialog.target.setDialog ~= nil then
				dialog.target:setDialog(dialog)
			end
			if dialog.target ~= nil and dialog.target.refreshPhoneScreenFromNeighboursState ~= nil then
				dialog.target:refreshPhoneScreenFromNeighboursState()
			end
		end
	elseif IAPhoneDialogGUI ~= nil and type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
		IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
	end
	IANeighbours.refreshActiveConversationState()
	IAprintDebug("IANeighbours.startOutgoingQuestCompletionCall",
		("dialling %s (quest completion call)"):format(tostring(giver.name)), giver, nil, nil)
	if IATestRunner ~= nil and IATestRunner.onOutgoingCallStart ~= nil then
		IATestRunner.onOutgoingCallStart(giver, conv)
	end
	return true
end

--- Connect the dialling outgoing call: stop the waiting tone, close the phone shell and start the
--- conversation through the normal answered-phone path (answerIncomingPhoneFromPayload), so
--- IAConversation playback and option handling behave exactly like an answered incoming call.
--- @return boolean true when the call was answered
function IANeighbours.answerOutgoingCallFromPayload()
	local p = IANeighbours._outgoingCallPayload
	if p == nil then
		return false
	end
	if p.noAnswer == true then
		-- Nobody picked up (asleep): "answering" the placeholder only ends it, it must never start a call.
		IANeighbours.cancelOutgoingQuestCompletionCall(IANeighbours.OutgoingCallEndReason.NO_ANSWER)
		return false
	end
	IANeighbours._outgoingCallPayload = nil
	IANeighbours.stopOutgoingCallWaitingSound(IANeighbours.OutgoingCallEndReason.ANSWERED)
	-- Close the phone shell before the conversation dialog opens.
	IANeighbours.closePhoneShellIfOpen("outgoing call answered")
	IAprintDebug("IANeighbours.answerOutgoingCallFromPayload",
		("answered by %s (quest completion call)"):format(tostring(p.neighbourName)), nil, nil, nil)
	IANeighbours.answerIncomingPhoneFromPayload({
		neighbourId = p.neighbourId,
		neighbourName = p.neighbourName,
		conversation = p.conversation,
		-- R19: the player dialled this call, so the greeting comes from `hello/` (NPC picks up,
		-- player apologises for disturbing) - never from `hello_in/` (NPC is the caller).
		callDirection = IANeighbours.CALL_DIRECTION_OUT,
	})
	local started = IANeighbours.activeStandalonePhoneConversation == p.conversation
	IANeighbours._outgoingCallAnsweredConversation = started and p.conversation or nil
	IANeighbours.refreshActiveConversationState()
	if IATestRunner ~= nil and IATestRunner.onOutgoingCallAnswered ~= nil then
		IATestRunner.onOutgoingCallAnswered(p.neighbourId, p.conversation)
	end
	if not started and IATestRunner ~= nil and IATestRunner.onOutgoingCallEnd ~= nil then
		-- Neighbour gone / conversation could not start: the call ends right here.
		IATestRunner.onOutgoingCallEnd(IANeighbours.OutgoingCallEndReason.CONVERSATION_ENDED)
	end
	return true
end

--- Single exit path for a dialling outgoing call (payload + waiting tone + phone shell layout).
--- Safe to call when no outgoing call exists.
--- @param string|nil reason IANeighbours.OutgoingCallEndReason.*
function IANeighbours.cancelOutgoingQuestCompletionCall(reason)
	local p = IANeighbours._outgoingCallPayload
	IANeighbours._outgoingCallPayload = nil
	IANeighbours.stopOutgoingCallWaitingSound(reason)
	if p == nil then
		return
	end
	if IAPhoneDialogGUI ~= nil and type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
		IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
	end
	IANeighbours.refreshActiveConversationState()
	if IANeighbours.debug and reason ~= nil then
		IAprintDebug("IANeighbours.cancelOutgoingQuestCompletionCall", "reason=" .. tostring(reason))
	end
	if IATestRunner ~= nil and IATestRunner.onOutgoingCallEnd ~= nil then
		IATestRunner.onOutgoingCallEnd(reason or "cancelled")
	end
end

--- Per-frame lifecycle of the dialling outgoing call: retry a missing waiting tone a few times,
--- cancel when another phone flow or the in-game menu takes over, answer after the connect delay.
function IANeighbours.updateOutgoingCallLifecycle()
	local p = IANeighbours._outgoingCallPayload
	if p == nil then
		return
	end
	-- "No answer" (the called character is asleep): no waiting tone, no connect - the state ends
	-- after OUTGOING_CALL_NO_ANSWER_SEC and the shell falls back to the contact list.
	if p.noAnswer == true then
		if (IANeighbours._wallClockSec or 0) >= (p.noAnswerUntilWallClockSec or 0) then
			IANeighbours.cancelOutgoingQuestCompletionCall(IANeighbours.OutgoingCallEndReason.NO_ANSWER)
		end
		return
	end
	if IANeighbours._incomingPhonePayload ~= nil then
		IANeighbours.cancelOutgoingQuestCompletionCall(IANeighbours.OutgoingCallEndReason.INCOMING_CALL)
		return
	end
	if g_inGameMenu ~= nil and g_inGameMenu.isOpen == true then
		IANeighbours.cancelOutgoingQuestCompletionCall(IANeighbours.OutgoingCallEndReason.IN_GAME_MENU)
		return
	end
	-- Waiting tone could not be created (missing file / engine): retry at most once per second, max 5 tries.
	if IANeighbours._outgoingCallWaitingSample == nil and (p.waitingSoundAttempts or 0) < 5 then
		local now = IANeighbours._wallClockSec or 0
		if now >= (p.waitingSoundRetryWallClockSec or 0) then
			p.waitingSoundAttempts = (p.waitingSoundAttempts or 0) + 1
			p.waitingSoundRetryWallClockSec = now + 1
			IANeighbours.playOutgoingCallWaitingSound()
		end
	end
	local delay = IANeighbours.OUTGOING_CALL_CONNECT_DELAY_SEC or 2
	local now = IANeighbours._wallClockSec or 0
	if now - (p.startedWallClockSec or now) >= delay then
		IANeighbours.answerOutgoingCallFromPayload()
	end
end

--- True while an incoming phone ring is actually pending (payload and/or neighbour id set).
--- R17: this is what `incomingPhoneRingDialogOpen` may claim — an idle phone the player opened for a
--- pending <playerDial> quest call is NOT a ring.
--- @return boolean
function IANeighbours.hasPendingIncomingPhoneRing()
	return IANeighbours._incomingPhonePayload ~= nil
		or IANeighbours.pendingIncomingPhoneNeighbourId ~= nil
end

--- True while IAPhoneDialogGUI is an entry of the engine's open-dialog list (`g_gui.dialogs`).
--- This — not `g_gui.currentDialog` — is the "is the shell on screen" truth:
--- `Gui:showDialog()` stores the dialog name in `g_gui.currentDialog` and nothing in the base game
--- ever clears it again (external_docs/baseGameScripts/gui/base/Gui.lua: the only write is line 527,
--- `Gui:closeDialog()` removes the element from `g_gui.dialogs` and leaves the name in place).
--- Using the name as the predicate made the phone un-openable after Close: the stale name reported
--- "already open", so `onUsePhone` bailed out (R19 defect, evidence in
--- test_logs/phone_close_reopen.log).
--- @return boolean
function IANeighbours.isPhoneDialogInGuiStack()
	if g_gui == nil or type(g_gui.dialogs) ~= "table" then
		return false
	end
	local phoneGui = g_gui.guis ~= nil and g_gui.guis["IAPhoneDialogGUI"] or nil
	if phoneGui == nil then
		return false
	end
	for _, openDialog in ipairs(g_gui.dialogs) do
		if openDialog == phoneGui then
			return true
		end
	end
	return false
end

--- True while the phone shell (IAPhoneDialogGUI) is on screen — any reason: incoming ring UI,
--- dialling outgoing call or the idle phone opened by the player (R17).
--- HUD state only: it does NOT mean the player is in a conversation.
--- @return boolean
function IANeighbours.isPhoneShellOpen()
	if IANeighbours.isPhoneDialogInGuiStack() then
		return true
	end
	if IANeighbours.phoneShellOpen == true then
		-- Self-heal the cached flag: the shell is not in the engine dialog list (closed by a savegame
		-- load, another UI or a failed showDialog), so it cannot be on screen any more.
		IANeighbours.phoneShellOpen = false
	end
	return false
end

--- Compact one-line snapshot of the phone UI state for debug / test logs.
--- Keys: dialog state (last shown name + open dialog count + stack membership), the HUD flags and
--- both call payloads.
--- @return string
function IANeighbours.describePhoneShellState()
	local dialogCount = -1
	if g_gui ~= nil and type(g_gui.dialogs) == "table" then
		dialogCount = #g_gui.dialogs
	end
	return string.format(
		"currentDialog=%s dialogs=%d phoneInStack=%s phoneShellOpen=%s ringDialogOpen=%s incoming=%s outgoing=%s activeCall=%s",
		tostring(g_gui ~= nil and g_gui.currentDialog or "nil"),
		dialogCount,
		tostring(IANeighbours.isPhoneDialogInGuiStack()),
		tostring(IANeighbours.phoneShellOpen == true),
		tostring(IANeighbours.incomingPhoneRingDialogOpen == true),
		tostring(IANeighbours._incomingPhonePayload ~= nil),
		tostring(IANeighbours._outgoingCallPayload ~= nil),
		tostring(type(IANeighbours.activeStandalonePhoneConversation) == "table"))
end

--- Phone-open/close diagnostics: printed with `IANeighbours.debug`, and always forwarded to the
--- structured test log while a harness scenario runs (so the defect evidence survives with debug off).
--- @param string methodName
--- @param string message
function IANeighbours.logPhoneShell(methodName, message)
	if IANeighbours.debug == true then
		IAprintDebug(methodName, message, nil, nil, nil)
		return
	end
	if IATestRunner ~= nil and type(IATestRunner.emitDebug) == "function" then
		IATestRunner.emitDebug(methodName, message, nil, nil, nil)
	end
end

--- Active standalone phone conversation, dialling outgoing call or phone GUI open
--- (blocks stacking rings / duplicate opens). Pending audio-only incoming does not set this.
function IANeighbours.isIncomingPhoneSessionActive()
	if IANeighbours.activeStandalonePhoneConversation ~= nil then
		return true
	end
	if IANeighbours._outgoingCallPayload ~= nil then
		return true
	end
	if IANeighbours.incomingPhoneRingDialogOpen == true then
		return true
	end
	-- R17: an opened phone shell keeps the previous "phone is on screen" behaviour (no stacked
	-- rings / no second open), even though it is no longer reported as a conversation.
	if IANeighbours.isPhoneShellOpen() then
		return true
	end
	return false
end

--- Recomputes _activeConversationKind / _activeConversationNeighbourId (phone ring, phone talk, or in-world IAConversationDialog).
function IANeighbours.refreshActiveConversationState()
	IANeighbours._activeConversationKind = nil
	IANeighbours._activeConversationNeighbourId = nil
	-- Outgoing (player-initiated) call is dialling: treat it as a phone engagement with that
	-- neighbour so fieldwork generation, offer rings and conversation starts stay blocked.
	if IANeighbours._outgoingCallPayload ~= nil then
		IANeighbours._activeConversationKind = "phone_ring"
		IANeighbours._activeConversationNeighbourId = IANeighbours._outgoingCallPayload.neighbourId
		return
	end
	-- Only a real incoming ring is a conversation. R17 follow-up: the phone shell merely being OPEN
	-- (idle phone, pending <playerDial> contact button) must not report "phone_ring" — that made
	-- IANeighbours.startOutgoingQuestCompletionCall() bail on isPlayerInAnyConversation() and the
	-- contact button was dead while the phone was open
	-- (test_logs/quest_martin_survey_phone_open_defect.log).
	if IANeighbours.incomingPhoneRingDialogOpen == true and IANeighbours.hasPendingIncomingPhoneRing() then
		IANeighbours._activeConversationKind = "phone_ring"
		IANeighbours._activeConversationNeighbourId = IANeighbours.pendingIncomingPhoneNeighbourId
			or (IANeighbours._incomingPhonePayload ~= nil and IANeighbours._incomingPhonePayload.neighbourId or nil)
		return
	end
	if IANeighbours.activeStandalonePhoneConversation ~= nil then
		IANeighbours._activeConversationKind = "phone"
		IANeighbours._activeConversationNeighbourId = IANeighbours.activeStandalonePhoneNeighbourId
		return
	end
	-- A pending ring (audio + payload) without the dialog yet open still counts as "engaged"
	-- with that neighbour, so fieldwork won't start mid-ring.
	if IANeighbours._incomingPhonePayload ~= nil then
		IANeighbours._activeConversationKind = "phone_ring"
		IANeighbours._activeConversationNeighbourId = IANeighbours._incomingPhonePayload.neighbourId
			or IANeighbours.pendingIncomingPhoneNeighbourId
		return
	end
	for _, n in pairs(IANeighbours.neighbours or {}) do
		if n ~= nil and n.initialized and n.activeSituation ~= nil then
			local conv = n.activeSituation.conversation
			if conv ~= nil and type(conv.hasSubtitleDialogOpen) == "function" and conv:hasSubtitleDialogOpen() then
				IANeighbours._activeConversationKind = "personal"
				IANeighbours._activeConversationNeighbourId = n.id
				return
			end
		end
	end
end

--- True while phone ring/phone call or any neighbour's situation conversation subtitle dialog is open.
function IANeighbours.isPlayerInAnyConversation()
	IANeighbours.refreshActiveConversationState()
	return IANeighbours._activeConversationKind ~= nil
end

--- @return string|nil kind "phone_ring"|"phone"|"personal"|nil ; number|nil neighbourId for personal
function IANeighbours.getActiveConversationState()
	IANeighbours.refreshActiveConversationState()
	return IANeighbours._activeConversationKind, IANeighbours._activeConversationNeighbourId
end

--- True until `_wallClockSec` reaches the deadline set when any inbound phone ring was presented (audio notification).
function IANeighbours.isGlobalInboundPhoneCooldownActive()
	local untilSec = IANeighbours._globalInboundPhoneCooldownUntilWallClockSec
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours.isGlobalInboundPhoneCooldownActive", "untilSec=" .. tostring(untilSec))
		--IAprintDebug("IANeighbours.isGlobalInboundPhoneCooldownActive", "wallClockSec=" .. tostring(IANeighbours._wallClockSec))
	end
	if untilSec == nil then
		return false
	end
	return (IANeighbours._wallClockSec or 0) < untilSec
end

--- Call when an inbound phone ring is presented to the player (audio notification and/or phone UI).
function IANeighbours.noteGlobalInboundPhoneCallOpened()
	local w = IANeighbours._wallClockSec or 0
	if IANeighbours.debug then
		IAprintDebug("IANeighbours.noteGlobalInboundPhoneCallOpened", "Set Cooldown to inbound call w=" .. tostring(w))
	end
	IANeighbours._globalInboundPhoneCooldownUntilWallClockSec = w + IANeighbours.GLOBAL_INBOUND_PHONE_COOLDOWN_SEC
end

function IANeighbours.onStandalonePhoneConversationClosed(conv)
	if IANeighbours._outgoingCallAnsweredConversation ~= nil and IANeighbours._outgoingCallAnsweredConversation == conv then
		IANeighbours._outgoingCallAnsweredConversation = nil
		if IATestRunner ~= nil and IATestRunner.onOutgoingCallEnd ~= nil then
			IATestRunner.onOutgoingCallEnd(IANeighbours.OutgoingCallEndReason.CONVERSATION_ENDED)
		end
	end
	-- A dialling outgoing call must not survive the closing of its own conversation.
	if IANeighbours._outgoingCallPayload ~= nil and IANeighbours._outgoingCallPayload.conversation == conv then
		IANeighbours.cancelOutgoingQuestCompletionCall(IANeighbours.OutgoingCallEndReason.CONVERSATION_ENDED)
	end
	if IANeighbours.activeStandalonePhoneConversation == conv then
		IANeighbours.activeStandalonePhoneConversation = nil
		IANeighbours.activeStandalonePhoneNeighbourId = nil
	end
end

--- True when this neighbour is currently engaged with the player via phone ring, phone call, or in-world subtitle dialog.
--- Used to pause new fieldwork situation generation while the character is still talking to the player.
function IANeighbours.isNeighbourEngagedWithPlayer(neighbour)
	if neighbour == nil or neighbour.id == nil then
		return false
	end
	IANeighbours.refreshActiveConversationState()
	if IANeighbours._activeConversationNeighbourId == neighbour.id then
		return true
	end
	return false
end

--- Close the phone shell if it is open (engine dialog list + HUD flags). While a call runs only the
--- subtitle dialog may be on screen; the accept button and the outgoing connect both go through here,
--- so no entry point can leave the shell behind the conversation.
-- @param string reason debug tag
function IANeighbours.closePhoneShellIfOpen(reason)
	local wasOpen = g_gui ~= nil and IANeighbours.isPhoneDialogInGuiStack()
	if wasOpen then
		local gui = g_gui.guis ~= nil and g_gui.guis["IAPhoneDialogGUI"] or nil
		local phoneDialog = gui ~= nil and gui.target ~= nil and gui.target.dialog or nil
		if phoneDialog ~= nil then
			IAsafePcall("IANeighbours.closePhoneShellIfOpen:closePhoneDialog", function()
				g_gui:closeDialog(phoneDialog)
			end)
		end
		IAprintDebug("IANeighbours.closePhoneShellIfOpen",
			("phone shell closed (%s)"):format(tostring(reason)), nil, nil, nil)
	end
	-- Reset the HUD flags defensively (also when no dialog was open): a started call must never leave
	-- the open-phone / ring-dialog state stuck on.
	IANeighbours.incomingPhoneRingDialogOpen = false
	IANeighbours.phoneShellOpen = false
	return wasOpen
end

--- @param table p { neighbourId, neighbourName?, conversation, isContractFieldMissionOffer? } — `conversation` must be a ready IAConversation (caller-built, e.g. via dynamicConversationData).
function IANeighbours.answerIncomingPhoneFromPayload(p)
	if p == nil or p.conversation == nil then
		if IANeighbours.debug then
			IAprintConsole("IANeighbours.answerIncomingPhoneFromPayload", "missing payload or conversation")
		end
		return
	end
	local neighbour = nil
	for _, n in pairs(IANeighbours.neighbours or {}) do
		if n ~= nil and n.id == p.neighbourId then
			neighbour = n
			break
		end
	end
	if neighbour == nil then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours.answerIncomingPhoneFromPayload", "neighbour not found id=" .. tostring(p.neighbourId))
		end
		return
	end
	-- A sleeping character cannot answer (situations XML `<intent>sleep</intent>`): the ring is
	-- dropped here - the single answer guard, also covering the test/auto-answer paths that call this
	-- function directly - and nothing is left behind (payload cleared, ring stopped, shell idle).
	-- No conversation, no relationship change, no missed-call marker.
	if type(neighbour.isAsleep) == "function" and neighbour:isAsleep() then
		if IATestRunner ~= nil and type(IATestRunner.emit) == "function" then
			IATestRunner.emit("phone", "no_answer", {
				msg = string.format("no_answer reason=sleep charId=%s name=%s source=incoming_answer",
					tostring(neighbour.id), tostring(neighbour.name)),
				reason = IANeighbours.OUTGOING_CALL_NO_ANSWER_SLEEP,
				charId = tostring(neighbour.id),
				name = tostring(neighbour.name),
				source = "incoming_answer",
			})
		end
		IANeighbours.clearPendingIncomingPhoneOffer(IANeighbours.IncomingCallEndReason.DECLINED)
		IANeighbours.incomingPhoneRingDialogOpen = false
		IANeighbours.logPhoneShell("IANeighbours.answerIncomingPhoneFromPayload",
			("refused: %s is asleep (sleep intent) %s"):format(tostring(neighbour.name),
				IANeighbours.describePhoneShellState()))
		return
	end
	if p.isContractFieldMissionOffer == true then
		neighbour.contractCallRingAnsweredToday = true
	end
	local conv = p.conversation
	conv.isStandalonePhoneCall = true
	-- Remember the caller so NPC voice lines resolve with the character's voice (no situation here).
	conv.neighbour = neighbour
	-- While the call runs only the subtitle dialog may be on screen. The accept button closes the
	-- shell first (IAPhoneDialogGUI:onClickAnswer); this covers every other entry point as well.
	IANeighbours.closePhoneShellIfOpen("incoming call answered")
	-- R19 / M2: every call starts with the character greeting and continues in the phone main menu
	-- (smalltalks + "How can I help you?" + "Hang up"). Contract field-mission offers keep their
	-- previous flow - no greeting, and their tree still hangs up at its end.
	if p.isContractFieldMissionOffer ~= true and type(IAConversation.beginPhoneCallMenuFlow) == "function" then
		IAConversation.beginPhoneCallMenuFlow(conv, neighbour, p)
	else
		conv.phoneMenuEnabled = false
		if conv.mainMenuOptions == nil then
			conv.mainMenuOptions = IAConversation.buildSmalltalkOptionsForCharacter(tostring(neighbour.id))
		end
	end
	IANeighbours.activeStandalonePhoneConversation = conv
	IANeighbours.activeStandalonePhoneNeighbourId = neighbour.id
	local npcName = p.neighbourName or neighbour.name or "Neighbour"
	conv:start(0, npcName, nil)
	if g_inputBinding ~= nil and g_inputBinding.setShowMouseCursor then
		g_inputBinding:setShowMouseCursor(true)
	end
end

--- Ingame notification (same style as mission-complete OK) telling the player to open the phone for an incoming call.
--- @param string|nil callerName display name of the caller (falls back to l10n gui_phone_caller_unknown)
function IANeighbours.addIncomingPhoneIngameNotification(callerName)
	if g_currentMission == nil or g_currentMission.addIngameNotification == nil then
		return
	end
	if FSBaseMission == nil or FSBaseMission.INGAME_NOTIFICATION_OK == nil then
		return
	end
	if g_i18n == nil or g_i18n.getText == nil then
		return
	end
	local name = callerName
	if name == nil or tostring(name) == "" then
		name = g_i18n:getText("gui_phone_caller_unknown")
	end
	local msg = string.format(g_i18n:getText("gui_phone_incoming_notification"), tostring(name))
	g_currentMission:addIngameNotification(FSBaseMission.INGAME_NOTIFICATION_OK, msg)
end

--- Count initialized, non-deleted neighbours whose homebase setup is incomplete.
--- A neighbour is complete when every per-size required count is met (actual >= required).
--- @return number count of neighbours with incomplete homebase setup
function IANeighbours:getIncompleteHomebaseNeighbourCount()
	local count = 0
	if self.neighbours == nil then
		return 0
	end
	for _, n in pairs(self.neighbours) do
		if n ~= nil and n.initialized and not n.isDeleted
			and type(n.getActualHomebasePlaces) == "function"
			and type(n.getRequiredHomebasePlaces) == "function" then
			local act = n:getActualHomebasePlaces()
			local req = n:getRequiredHomebasePlaces()
			if act ~= nil and req ~= nil then
				local complete = true
				for k, rv in pairs(req) do
					if k ~= "total" and (rv or 0) > 0 and ((act[k] or 0) < rv) then
						complete = false
						break
					end
				end
				if not complete then
					count = count + 1
				end
			end
		end
	end
	return count
end

--- Real-time recurring warning while any character's homebase still requires setup.
--- Cooldown starts at 60 s (first warning) and is raised to 600 s after it fires. dt is ms per frame.
function IANeighbours:updateHomebaseSetupWarning(dt)
	if not self.outboundXMLLoaded then
		return
	end

	IANeighbours._homebaseSetupWarningAccumSec = (IANeighbours._homebaseSetupWarningAccumSec or 0) + ((dt or 0) / 1000)

	local cooldown = IANeighbours._homebaseSetupWarningCooldownSec or 60
	if IANeighbours._homebaseSetupWarningAccumSec < cooldown then
		return
	end
	IANeighbours._homebaseSetupWarningAccumSec = 0

	if self:getIncompleteHomebaseNeighbourCount() <= 0 then
		return
	end

	if g_currentMission == nil or g_currentMission.addIngameNotification == nil then
		return
	end
	if FSBaseMission == nil then
		return
	end

	local msg = nil
	if g_i18n ~= nil and g_i18n.getText ~= nil then
		msg = g_i18n:getText("ia_homebase_setup_warning")
	end
	if msg == nil or tostring(msg) == "" then
		msg = "Fields of Stories: Homebases are not complete. Place the required homebase areas to finish setup."
	end

	local notifType = FSBaseMission.INGAME_NOTIFICATION_WARNING
		or FSBaseMission.INGAME_NOTIFICATION_INFO
		or FSBaseMission.INGAME_NOTIFICATION_OK
	if notifType ~= nil then
		g_currentMission:addIngameNotification(notifType, msg)
		IANeighbours._homebaseSetupWarningCooldownSec = 600
	end
end

--- Schedule incoming ring for any topic: ring sound + payload only (no GUI). Player opens IAPhoneDialogGUI with IAStartConversation when ready.
--- Caller supplies a fully prepared IAConversation (not started yet).
--- @param IANeighbour neighbour caller (must match ringPayload.neighbourId when set)
--- @param table ringPayload { neighbourId, neighbourName?, conversation, isContractFieldMissionOffer?, questOffer?, skipGlobalInboundWallClock? }
--- @return boolean true if ring sound + payload were applied
function IANeighbours.tryShowIncomingPhoneRing(neighbour, ringPayload)
	if neighbour == nil or ringPayload == nil or ringPayload.conversation == nil then
		return false
	end
	local nid = ringPayload.neighbourId or neighbour.id
	if neighbour.id ~= nid then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours.tryShowIncomingPhoneRing", "neighbourId mismatch")
		end
		return false
	end
	if IANeighbours._incomingPhonePayload ~= nil then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours.tryShowIncomingPhoneRing", "blocked (incoming already pending or UI holds payload)")
		end
		return false
	end
	if IANeighbours._outgoingCallPayload ~= nil then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours.tryShowIncomingPhoneRing", "blocked (outgoing call in progress)")
		end
		return false
	end
	if not ringPayload.skipGlobalInboundWallClock and IANeighbours.isGlobalInboundPhoneCooldownActive() then
		return false
	end
	if IANeighbours.isPlayerInAnyConversation() then
		return false
	end
	if g_gui == nil then
		return false
	end
	if g_inGameMenu ~= nil and g_inGameMenu.isOpen == true then
		return false
	end
	IANeighbours._incomingPhonePayload = {
		neighbourId = nid,
		neighbourName = ringPayload.neighbourName or neighbour.name,
		conversation = ringPayload.conversation,
		isContractFieldMissionOffer = ringPayload.isContractFieldMissionOffer == true,
		-- R19: a quest offer carries its marker into the answered payload, so the in-call menu
		-- ("How can I help you?") prefers the offered quest (`conv.phonePendingQuestId`) and
		-- IAQuestOfferTrigger.tickPendingOffer can recognise its own ring.
		questOffer = ringPayload.questOffer,
	}
	IANeighbours._pendingIncomingPhoneStartedWallClockSec = IANeighbours._wallClockSec or 0
	IANeighbours.playIncomingCallRingSound()
	if not ringPayload.skipGlobalInboundWallClock then
		IANeighbours.noteGlobalInboundPhoneCallOpened()
	end
	IANeighbours.addIncomingPhoneIngameNotification(ringPayload.neighbourName or neighbour.name)
	-- R17 follow-up: the phone shell may already be open (idle phone / pending <playerDial> contact
	-- button) — an open shell no longer blocks a ring, so repaint it in the incoming-call layout.
	if IAPhoneDialogGUI ~= nil and type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
		IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
	end
	if IATestRunner ~= nil and IATestRunner.onPhoneRingStart ~= nil then
		IATestRunner.onPhoneRingStart(neighbour)
	end
	return true
end
