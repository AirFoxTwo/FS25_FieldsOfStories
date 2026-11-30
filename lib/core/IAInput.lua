--
-- IAInput.lua — input/keybind wiring for Fields of Stories.
--
-- Extracted verbatim from IANeighbours.lua (entry-point split); every symbol stays an
-- IANeighbours member so all existing IANeighbours:foo(...) call sites keep working.
--
function IANeighbours.registerActionEventHooks()
	-- Remove and re-register the on-foot SHIFT+R action event so the FS HUD rebuilds the prompt with the new
	-- label ("Start Conversation" vs "Use Phone"); changing text on an existing visible event does not refresh it.
	local function registerConversationActionEvent(showConversation)
		if g_inputBinding == nil or InputAction == nil or InputAction.IAStartConversation == nil or IANeighbours.conversationActionEventTarget == nil then
			return false
		end
		local oldEventId = IANeighbours.conversationKeybind
		if oldEventId ~= nil and oldEventId ~= "" and g_inputBinding.removeActionEvent ~= nil then
			IAsafePcall("IANeighbours.registerConversationActionEvent removeActionEvent", function()
				g_inputBinding:removeActionEvent(oldEventId)
			end)
		end
		local textKey = showConversation == true and "gui_hud_start_conversation" or "input_IAUsePhone"
		local fallbackText = showConversation == true and "Start Conversation" or "Use Phone"
		local actionText = (g_i18n ~= nil and g_i18n.getText ~= nil) and g_i18n:getText(textKey) or fallbackText
		local convSuccess
		local eventId
		convSuccess, eventId = g_inputBinding:registerActionEvent(InputAction.IAStartConversation, IANeighbours.conversationActionEventTarget, function ()
			IANeighbours:onStartConversation()
		end, false, true, false, true)
		IANeighbours.conversationKeybind = eventId
		if IANeighbours.conversationKeybind ~= nil then
			g_inputBinding:setActionEventText(IANeighbours.conversationKeybind, actionText)
			g_inputBinding:setActionEventTextPriority(IANeighbours.conversationKeybind, GS_PRIO_MEDIUM)
			g_inputBinding:setActionEventTextVisibility(IANeighbours.conversationKeybind, true)
			g_inputBinding:setActionEventActive(IANeighbours.conversationKeybind, true)
		end
		return convSuccess == true and IANeighbours.conversationKeybind ~= nil
	end
	IANeighbours.registerConversationActionEvent = registerConversationActionEvent

	local function addPlayerActionEvents(selfx, parentFunc, ...)
		parentFunc(selfx, ...)
		-- One on-foot SHIFT+R action event. The Controls/keybind menu uses input_IAStartConversation
		-- ("Talk / Open Phone"), while the HUD prompt event is re-registered when its label changes.
		IANeighbours.conversationActionEventTarget = selfx
		IANeighbours.registerConversationActionEvent(false)
		IANeighbours.usePhoneKeybind = nil
		IANeighbours._conversationActionEventsState = "phone"

		-- Phone shell (Shift+F3): R19 / M6 opens the phone on its Home screen instead of the old Map Init
		-- dialog. The old dialog stays reachable through the phone's Settings app
		-- ("Advanced menu (SHIFT+F3)") and IANeighbours.openMapInitDialog().
		-- Always registered active; no conditional deactivation in update()
		_, IANeighbours.mapInitDialogKeybind = g_inputBinding:registerActionEvent(InputAction.IAMapInitDialog, selfx, function ()
			IANeighbours.openPhoneShellFromMapInitKeybind()
		end, false, true, false, true)
		g_inputBinding:setActionEventTextPriority(IANeighbours.mapInitDialogKeybind, GS_PRIO_MEDIUM)
		g_inputBinding:setActionEventTextVisibility(IANeighbours.mapInitDialogKeybind, false)
		g_inputBinding:setActionEventActive(IANeighbours.mapInitDialogKeybind, true)

		-- World-object transport (Shift+B): dismantle / install the static map object referenced by the
		-- current quest step. No-op unless a dismantle_world_object / install_world_object step is current.
		-- R21: deactivated by user request — see IANeighbours.ENABLE_WORLD_OBJECT_KEYBIND. With the flag
		-- false the event is never registered: no key fires it, no HUD prompt, no Controls entry.
		IANeighbours.worldObjectKeybind = nil
		if IANeighbours.ENABLE_WORLD_OBJECT_KEYBIND == true then
			_, IANeighbours.worldObjectKeybind = g_inputBinding:registerActionEvent(InputAction.IAWorldObjectAction, selfx, function ()
				local qm = IANeighbours.questManager
				if qm ~= nil and qm.worldObjectTransport ~= nil then
					local ok, reason = qm.worldObjectTransport:handleKeybind({})
					if ok ~= true then
						IAprintDebug("addPlayerActionEvents", "worldObjectTransport: " .. tostring(reason or "unknown reason"))
					end
				end
			end, false, true, false, true)
			g_inputBinding:setActionEventTextPriority(IANeighbours.worldObjectKeybind, GS_PRIO_MEDIUM)
			g_inputBinding:setActionEventText(IANeighbours.worldObjectKeybind, (g_i18n ~= nil and g_i18n.getText ~= nil) and g_i18n:getText("input_IAWorldObjectAction") or "Dismantle / Install")
			g_inputBinding:setActionEventTextVisibility(IANeighbours.worldObjectKeybind, true)
			g_inputBinding:setActionEventActive(IANeighbours.worldObjectKeybind, true)
		end

		if IANeighbours.debug then
			-- Relative targets debug (Shift+F6): request run in IAMapInitJob:update -> IAPlacesLoader:setDisplayedRelativeTargets (nodes + placeables)
			_, IANeighbours.mapNodesDebugKeybind = g_inputBinding:registerActionEvent(InputAction.IAMapNodesDebug, selfx, function ()
				if IANeighbours.mapInitJob == nil then
					IANeighbours.mapInitJob = IAMapInitJob.new(IANeighbours)
				end
				IANeighbours.mapInitJob.mapNodesDebugRequested = true
			end, false, true, false, true)
			g_inputBinding:setActionEventTextPriority(IANeighbours.mapNodesDebugKeybind, GS_PRIO_MEDIUM)
			g_inputBinding:setActionEventTextVisibility(IANeighbours.mapNodesDebugKeybind, false)
			g_inputBinding:setActionEventActive(IANeighbours.mapNodesDebugKeybind, true)

			-- Relative target focus (Ctrl+Y): cycle through displayed relative targets (nodes + placeables); focused one labeled "focused"
			_, IANeighbours.mapNodeFocusKeybind = g_inputBinding:registerActionEvent(InputAction.IAMapNodeFocus, selfx, function ()
				if IANeighbours.placesLoader then
					IANeighbours.placesLoader:cycleFocusedRelativeTargetAndRebuild()
				end
			end, false, true, false, true)
			g_inputBinding:setActionEventTextPriority(IANeighbours.mapNodeFocusKeybind, GS_PRIO_MEDIUM)
			g_inputBinding:setActionEventTextVisibility(IANeighbours.mapNodeFocusKeybind, false)
			g_inputBinding:setActionEventActive(IANeighbours.mapNodeFocusKeybind, true)

			-- Relative target focus back (Ctrl+Shift+Z): cycle backwards through displayed relative targets
			_, IANeighbours.mapNodeFocusBackKeybind = g_inputBinding:registerActionEvent(InputAction.IAMapNodeFocusBack, selfx, function ()
				if IANeighbours.placesLoader then
					IANeighbours.placesLoader:cycleFocusedRelativeTargetBackAndRebuild()
				end
			end, false, true, false, true)
			g_inputBinding:setActionEventTextPriority(IANeighbours.mapNodeFocusBackKeybind, GS_PRIO_MEDIUM)
			g_inputBinding:setActionEventTextVisibility(IANeighbours.mapNodeFocusBackKeybind, false)
			g_inputBinding:setActionEventActive(IANeighbours.mapNodeFocusBackKeybind, true)

			-- Jump to next i3d entry (Ctrl+I): cycles focus to next target whose name/reference contains ".i3d"
			_, IANeighbours.mapNodeFocusNextI3dKeybind = g_inputBinding:registerActionEvent(InputAction.IAMapNodeFocusNextI3D, selfx, function ()
				if IANeighbours.placesLoader then
					IANeighbours.placesLoader:cycleFocusedRelativeTargetToNextI3dAndRebuild()
				end
			end, false, true, false, true)
			g_inputBinding:setActionEventTextPriority(IANeighbours.mapNodeFocusNextI3dKeybind, GS_PRIO_MEDIUM)
			g_inputBinding:setActionEventTextVisibility(IANeighbours.mapNodeFocusNextI3dKeybind, false)
			g_inputBinding:setActionEventActive(IANeighbours.mapNodeFocusNextI3dKeybind, true)
		end

		-- Placeable tool size selection keybind: cycles IANeighbours.placeableToolSizeIndex (1-5).
		-- Visible only when the construction screen is open and a Fields of Stories tool placeable is selected.
		-- triggerAlways=true is required because the construction screen sets its own input context.
		if InputAction ~= nil and InputAction.IAPlaceSizeSelect ~= nil then
			_, IANeighbours.placeSizeKeybind = g_inputBinding:registerActionEvent(InputAction.IAPlaceSizeSelect, selfx, function ()
				
				IAprintDebug("placeSizeKeybind", "triggered", nil, nil, nil)
				IANeighbours:cyclePlaceableToolSize()
			end, false, true, true, true)
			g_inputBinding:setActionEventTextPriority(IANeighbours.placeSizeKeybind, GS_PRIO_VERY_HIGH)
			g_inputBinding:setActionEventTextVisibility(IANeighbours.placeSizeKeybind, true)
			g_inputBinding:setActionEventActive(IANeighbours.placeSizeKeybind, false)  -- only active when construction screen open
		else
			IAprintConsole("addPlayerActionEvents", "[IANeighbours] WARNING: InputAction.IAPlaceSizeSelect not found — place size keybind not registered")
		end
	end
	PlayerInputComponent.registerGlobalPlayerActionEvents = Utils.overwrittenFunction(
		PlayerInputComponent.registerGlobalPlayerActionEvents, addPlayerActionEvents)

	local function addVehicleActionEvents(selfx, parentFunc, ...)
		parentFunc(selfx, ...)
		if g_inputBinding == nil or InputAction == nil or InputAction.IAStartConversation == nil then
			return
		end
		local success, eventId = g_inputBinding:registerActionEvent(InputAction.IAStartConversation, selfx, function ()
			IANeighbours:onUsePhone()
		end, false, true, false, true)
		if success and eventId ~= nil then
			IANeighbours.vehiclePhoneKeybind = eventId
			g_inputBinding:setActionEventText(eventId, (g_i18n ~= nil and g_i18n.getText ~= nil) and g_i18n:getText("input_IAUsePhone") or "Use Phone")
			g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_MEDIUM)
			g_inputBinding:setActionEventTextVisibility(eventId, true)
			g_inputBinding:setActionEventActive(eventId, true)
		end
	end
	if Vehicle ~= nil and Vehicle.registerActionEvents ~= nil then
		Vehicle.registerActionEvents = Utils.overwrittenFunction(Vehicle.registerActionEvents, addVehicleActionEvents)
	elseif Enterable ~= nil and Enterable.registerActionEvents ~= nil then
		Enterable.registerActionEvents = Utils.overwrittenFunction(Enterable.registerActionEvents, addVehicleActionEvents)
	end
end

--- R19 / M6: SHIFT+F3 (InputAction.IAMapInitDialog) opens the phone shell on its Home screen. The shell
--- carries the old Map Init dialog as a fallback entry in its Settings app, so the keybind stays a
--- single entry point. Blocked while the game menu is open or a phone call is running.
-- @return boolean true when the shell is on screen afterwards
function IANeighbours.openPhoneShellFromMapInitKeybind()
	if g_gui == nil then
		return false
	end
	if g_inGameMenu ~= nil and g_inGameMenu.isOpen == true then
		return false
	end
	if IANeighbours.activeStandalonePhoneConversation ~= nil
		or IANeighbours.incomingPhoneRingDialogOpen == true then
		return false
	end
	if IANeighbours.isPhoneShellOpen() then
		-- Already open: bring the shell back to its start screen instead of stacking a second one.
		if IAPhoneDialogGUI ~= nil and type(IAPhoneDialogGUI.showScreenFromShell) == "function" then
			IAPhoneDialogGUI.showScreenFromShell(IAPhoneDialogGUI.SCREEN_HOME)
		end
		IANeighbours.logPhoneShell("IANeighbours.openPhoneShellFromMapInitKeybind",
			"already open, showing home " .. IANeighbours.describePhoneShellState())
		return true
	end
	local opened = IANeighbours.tryOpenPhoneDialogFromPlayerKeybind()
	if opened and IAPhoneDialogGUI ~= nil and type(IAPhoneDialogGUI.showScreenFromShell) == "function" then
		IAPhoneDialogGUI.showScreenFromShell(IAPhoneDialogGUI.SCREEN_HOME)
	end
	IANeighbours.logPhoneShell("IANeighbours.openPhoneShellFromMapInitKeybind",
		("map-init keybind -> phone home: %s %s"):format(tostring(opened),
			IANeighbours.describePhoneShellState()))
	return opened
end

--- Open phone shell from IAStartConversation when no NPC conversation is active.
--- @return boolean true if dialog was shown
function IANeighbours.tryOpenPhoneDialogFromPlayerKeybind()
	if g_gui == nil then
		return false
	end
	if not IANeighbours.ensurePhoneDialogLoaded() then
		IANeighbours.logPhoneShell("IANeighbours.tryOpenPhoneDialogFromPlayerKeybind",
			"aborted: phone dialog xml not loaded " .. IANeighbours.describePhoneShellState())
		return false
	end
	local dialog = g_gui:showDialog("IAPhoneDialogGUI")
	if dialog == nil or dialog.target == nil then
		IANeighbours.logPhoneShell("IANeighbours.tryOpenPhoneDialogFromPlayerKeybind",
			"showDialog returned " .. tostring(dialog) .. " " .. IANeighbours.describePhoneShellState())
		return false
	end
	if dialog.target.setDialog then
		dialog.target:setDialog(dialog)
	end
	IANeighbours.logPhoneShell("IANeighbours.tryOpenPhoneDialogFromPlayerKeybind",
		"showDialog ok " .. IANeighbours.describePhoneShellState())
	return true
end

--- Keep the single on-foot SHIFT+R action event active and update its HUD label. The Controls/keybind menu
--- still uses input_IAStartConversation ("Talk / Open Phone"); this event text is only the in-game prompt.
--- When the prompt mode changes, the action event is removed and re-registered so the FS HUD rebuilds text.
--- @param useConversationHint boolean true when a conversation can currently be started
function IANeighbours.refreshConversationActionEvents(useConversationHint)
	if g_inputBinding == nil or g_inputBinding.setActionEventActive == nil then
		return
	end
	local showConversation = useConversationHint == true
	local newState = showConversation and "conv" or "phone"
	local prevState = IANeighbours._conversationActionEventsState

	-- Falling edge of a phone session (standalone call or incoming ring just closed): the player input context
	-- can be rebuilt while the dialog is up, which may leave the SHIFT+R prompt showing a stale label that the
	-- change-only path below would never correct. Force a clean re-register from the current in-range truth so
	-- the prompt can never get stuck on "Start Conversation" (or "Use Phone") after a call. Also self-heal if the
	-- event id was lost (e.g. an engine rebuild dropped it).
	local phoneSessionActive = IANeighbours.isIncomingPhoneSessionActive()
	local phoneSessionJustEnded = IANeighbours._prevPhoneSessionActiveForPrompt == true and not phoneSessionActive
	IANeighbours._prevPhoneSessionActiveForPrompt = phoneSessionActive

	IANeighbours._conversationActionEventsState = newState
	local mustReregister = (prevState ~= newState) or phoneSessionJustEnded or IANeighbours.conversationKeybind == nil
	if mustReregister and IANeighbours.registerConversationActionEvent ~= nil then
		IANeighbours.registerConversationActionEvent(showConversation)
	elseif IANeighbours.conversationKeybind ~= nil then
		g_inputBinding:setActionEventActive(IANeighbours.conversationKeybind, true)
		g_inputBinding:setActionEventTextVisibility(IANeighbours.conversationKeybind, true)
	end
end

--- After the in-game menu closes: end (do NOT recover) any conversation whose subtitle dialog was open when the menu opened.
--- Opening the in-game menu dismisses the dialog without firing IAConversationDialog:onClose, so we tear the call down here:
--- close the dialog if the engine left/restored it, then run external-close cleanup (stops audio, plays the hang-up sound,
--- and clears the standalone-phone reference) so the player can immediately start a new conversation.
function IANeighbours.onInGameMenuJustClosed()
	if g_gui == nil then
		return
	end
	local function endConversation(conv)
		if conv == nil or conv.dialog == nil then
			return
		end
		if g_gui.currentDialog == conv.dialog or g_gui.currentDialog == "IAConversationDialog" then
			g_gui:closeDialog(conv.dialog)
		end
		if type(conv.onExternalDialogClose) == "function" then
			conv:onExternalDialogClose()
		end
	end
	IAsafePcall("IANeighbours.onInGameMenuJustClosed:cancelOutgoingCall", function()
		-- A dialling outgoing call has no conversation dialog yet: cancel the waiting tone/UI.
		IANeighbours.cancelOutgoingQuestCompletionCall(IANeighbours.OutgoingCallEndReason.IN_GAME_MENU)
	end)
	IAsafePcall("IANeighbours.onInGameMenuJustClosed:endPhoneCall", function()
		endConversation(IANeighbours.activeStandalonePhoneConversation)
	end)
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and neighbour.initialized and neighbour.activeSituation ~= nil then
			endConversation(neighbour.activeSituation.conversation)
		end
	end
end

function IANeighbours:sendDialogAnswer(text)
	IANeighbours.activeDialogText = text
end

function IANeighbours:enableConversationKeybind(nearbySituation)
	if nearbySituation == nil then
		return
	end
	if not IANeighbours.canStartConversation then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours:enableConversationKeybind", "")
		end
		IANeighbours.canStartConversation = true
		IANeighbours.nearbySituation = nearbySituation
		--g_inputBinding:setActionEventTextVisibility(self.conversationKeybind, true)
		--g_inputBinding:setActionEventActive(self.conversationKeybind, true)
		return
	end
	-- Already in range: closest neighbour can change while keybind stays on — keep pointer fresh and drop stale dialog.
	if IANeighbours.nearbySituation ~= nearbySituation then
		if IANeighbours.nearbySituation ~= nil and IANeighbours.nearbySituation.hideConversation ~= nil then
			IANeighbours.nearbySituation:hideConversation()
		end
		IANeighbours.nearbySituation = nearbySituation
	end
end

function IANeighbours:disableConversationKeybind()
	if not IANeighbours.canStartConversation then
		return
	end
	IANeighbours:hideDialog()
	IANeighbours.nearbySituation = nil
	IANeighbours.canStartConversation = false
	if IANeighbours.debug then
		IAprintDebug("IANeighbours:disableConversationKeybind", "")
	end
	--g_inputBinding:setActionEventTextVisibility(self.conversationKeybind, false)
	--g_inputBinding:setActionEventActive(self.conversationKeybind, false)
end

function IANeighbours:onStartConversation(actionName, inputValue, callbackState, isAnalog, isMouse, deviceCategory, binding)
	if g_localPlayer == nil then
		return
	end
	if IANeighbours.activeStandalonePhoneConversation ~= nil then
		IAprintDebug("IANeighbours:onStartConversation","blocked (active phone call)", nil, nil, nil)
		return
	end
	if IANeighbours.incomingPhoneRingDialogOpen == true or IANeighbours.isPhoneShellOpen() then
		IAprintDebug("IANeighbours:onStartConversation","blocked (phone dialog open)", nil, nil, nil)
		return
	end
	if IANeighbours.canStartConversation and IANeighbours.nearbySituation ~= nil then
		IANeighbours.nearbySituation:startConversation()
		IAprintDebug("IANeighbours:onStartConversation","starting conversation", nil, nil, IANeighbours.nearbySituation)
		return
	end
	-- No character in range: fall back to the phone.
	IANeighbours:onUsePhone()
end

--- Handler for InputAction.IAUsePhone: opens the standalone phone dialog. Active whenever no character is
--- in conversation range (see refreshConversationActionEvents).
function IANeighbours:onUsePhone(actionName, inputValue, callbackState, isAnalog, isMouse, deviceCategory, binding)
	if g_localPlayer == nil then
		return
	end
	if IANeighbours.activeStandalonePhoneConversation ~= nil then
		IAprintDebug("IANeighbours:onUsePhone","blocked (active phone call)", nil, nil, nil)
		return
	end
	if IANeighbours.incomingPhoneRingDialogOpen == true or IANeighbours.isPhoneShellOpen() then
		IANeighbours.logPhoneShell("IANeighbours:onUsePhone",
			"blocked (phone dialog already open) " .. IANeighbours.describePhoneShellState())
		return
	end
	if g_inGameMenu ~= nil and g_inGameMenu.isOpen == true then
		IAprintDebug("IANeighbours:onUsePhone","blocked (in game menu open)", nil, nil, nil)
		return
	end
	local opened = IANeighbours.tryOpenPhoneDialogFromPlayerKeybind()
	IANeighbours.logPhoneShell("IANeighbours:onUsePhone",
		("open requested -> %s %s"):format(tostring(opened), IANeighbours.describePhoneShellState()))
end

function IANeighbours:makeIANeighboursEnabledPredicate()
	return function () return true end
end
