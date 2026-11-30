--
-- FS25 - InteractiveNeighbours
--
-- @Interface: 1.0.0.5
-- @Author: AirFoxTwo
-- @Date: 19.07.2026
-- @Version: 1.0.0.5

IANeighbours = {}
IANeighbours.dir = g_currentModDirectory
IANeighbours.modName = g_currentModName
--- Master debug switch. R17: defaults to false — the per-frame debug logging (and the structured
--- test-log bridge inside IAprintDebug) was flooding the log and triggering emergency GCs during
--- normal play. Flip it at runtime with the `iaToggleDebug` console command.
IANeighbours.debug = false
--- Enables equipment-presence and reconcile diagnostics independently of the master debug switch.
IANeighbours.debugPresence = false
--- Debug toggle, off by default: when true, AI workers (vehicles/attachments) are forced onto the
--- farm ID in IANeighbours.DebugAiFarmId. When false, each vehicle keeps its own farmId.
IANeighbours.debugAIWorkers = false
--- When true, the frame/function profiling (inline IANeighbours:update timer + wrapped "main" functions)
--- is active. When false, none of it is installed: no getTimeSec calls, no function wrapping, no logging.
IANeighbours.debugPerformance = false
IANeighbours._missionFramePerformanceHook = nil
IANeighbours._missionFramePerformanceCapture = nil
IANeighbours.inboundXML = nil
IANeighbours.neighbours = {}
IANeighbours.places = {}
IANeighbours.situationConfigs = {}
IANeighbours.autoDrive = nil
IANeighbours.activeDialog = nil
IANeighbours.activeDialogText = ""
--- R21 (user request 2026-10-27): the world-object keybind — InputAction.IAWorldObjectAction on
--- Shift+B, which dismantles/installs the static map object referenced by a dismantle_world_object /
--- install_world_object quest step — is deactivated. While this is false the action event is never
--- registered, so no key fires it (also not a binding the player saved earlier), no HUD prompt is
--- shown and the Controls menu lists no binding (modDesc.xml carries no <actionBinding> either).
--- The handler below and IAWorldObjectTransport stay in place: flipping this to true (and restoring
--- the modDesc <actionBinding>) re-enables the feature without further changes.
IANeighbours.ENABLE_WORLD_OBJECT_KEYBIND = false
--- Action-event id of the world-object keybind; nil while the keybind is deactivated (or before the
--- player action events are set up). See IANeighbours.ENABLE_WORLD_OBJECT_KEYBIND.
IANeighbours.worldObjectKeybind = nil
--- Combined on-foot SHIFT+R action event (InputAction.IAStartConversation). The displayed HUD label is
--- refreshed between "Start Conversation" and "Use Phone"; the Controls/keybind menu label stays combined.
IANeighbours.conversationKeybind = nil
IANeighbours.conversationActionEventTarget = nil
--- Optional in-vehicle SHIFT+R action event registered from the vehicle action-event context, for opening the phone while seated.
IANeighbours.vehiclePhoneKeybind = nil
--- Deprecated: the phone no longer has its own separate InputAction binding.
IANeighbours.usePhoneKeybind = nil
--- "conv"|"phone" — last computed availability hint. See refreshConversationActionEvents.
IANeighbours._conversationActionEventsState = nil
--- Previous frame isIncomingPhoneSessionActive(); used to force a SHIFT+R prompt re-register when a call ends.
IANeighbours._prevPhoneSessionActiveForPrompt = false
IANeighbours.canStartConversation = false
--- Previous frame g_inGameMenu.isOpen; used to run conversation GUI cleanup when the menu closes.
IANeighbours._prevInGameMenuOpen = false
IANeighbours.vehicleIdMapping = {} -- Maps externalId -> uniqueId
IANeighbours.placeableIdMapping = {} -- Maps externalId -> uniqueId for placeables
IANeighbours.debugPoints = {}
IANeighbours.savegameEventsBound = false
IANeighbours.outboundXMLLoaded = false  -- Flag to track if outbound XML has been loaded once
IANeighbours.BlockMod = false
--- Reset in loadMap(SP). First updateFarmlands with a resolvable field list strips vanilla NPC field missions (ownerFarmId 0); FoS missions kept.
IANeighbours.didStripVanillaFieldMissionsOnLoad = false
--- First-time-only: after farmlands are assigned to Farmer neighbours on a brand-new save, foreign crops
--- (not in IAFieldwork.CHARACTER_HARVEST_FRUIT_NAMES) on those fields are normalized to wheat (harvest-ready).
--- DISABLED: set to true to leave field state unchanged on initial farmland assignment.
IANeighbours.didNormalizeAssignedFieldCropsOnFirstLoad = true
IANeighbours.mapInitJobRun = false  -- When true, map-init mode is active for missing map config (no vehicle spawn)
IANeighbours.pendingMapPlacesBootstrap = false  -- No map config: wait for user OK in IAMapPlacesGenDialogGUI before heavy place generation
IANeighbours.mapPlacesBootstrapDialogShown = false  -- true after showDialog queued successfully (retry if show failed)
IANeighbours.firstLoadTutorialDialogShown = false -- true after showDialog queued successfully
-- Voice pack: expected version in modSettings/.../conversations/voice_pack_version.xml (see loadData check in IAXMLHelper)
IANeighbours.requiredVoicePackVersion = "1.3.0"
IANeighbours.pendingVoicePackWarning = false
IANeighbours.voicePackWarningNotificationShown = false
--- True after voice_pack_version.xml matches requiredVoicePackVersion; false until check runs or on mismatch/missing. IAConversation skips audio when false.
IANeighbours.voicePackLoaded = false
--- "de" or "en" from voice_pack_version.xml#language when voicePackLoaded; nil = use game language for mod text/voice file prefix.
IANeighbours.voicePackLanguage = nil
--- True while map-init place markers (all places) are shown on the world; toggled from the Map Init dialog.
IANeighbours.mapInitPlaceMarkersVisible = false
--- When true, draw debug markers every frame at each mod neighbour vehicle/attachment world position (any visibility/state). Toggle: `iaToggleVehiclePresenceDebug`.
IANeighbours.debugVehiclePresencePositions = false
--- When true, draw field-border / spawn-alignment debug points for every active fieldwork situation (map-wide, no range limit). Toggle: `iaToggleFieldworkBorderDebug`.
IANeighbours.debugFieldworkBorderGeometry = false
--- When true, draw FoS phone field-outcome mission probe markers (V/I samples). Toggle: `iaToggleFieldMissionProbeDebug`.
IANeighbours.debugFieldMissionProbes = false
--- When true, draw 0.5m-grid grass foliage fill level debug points for active GRASS_MOWING missions. Toggle: `iaToggleGrassFoliageDebug`.
IANeighbours.debugGrassFoliageFill = false
--- Per-frame profiling: when IANeighbours:update wall-clock time exceeds this many ms, the elapsed time is printed.
--- Set to nil to always print, or to a large value to effectively disable.
IANeighbours.frameTimeLogThresholdMs = 2
-- Map-init debug: wireframe sphere radius (visual only; overlapSphere for blocking still uses PLACE_COLLISION_CHECK_RADIUS).
IANeighbours.collisionProbeSpheres = {}
IANeighbours.DebugAiFarmId = 1
-- On-foot situation: public_place parking slots reserved this frame (see isPlaceBlocked forPublicPlaceParkingSelection + reserveRoadsideParkingSliot) to avoid multiple NPCs at same map place
IANeighbours.roadsideParkingReservedKeys = {}

-- Cached PlayerStyle configs for HumanModel neighbours (copyConfigurationFrom per spawn; cleared on remove-mod).
IANeighbours.maleStyleTemplate = nil
IANeighbours.femaleStyleTemplate = nil

-- Overlay atlases for neighbour PlaceableHotspot icons (registered once in loadMap).
IANeighbours._iaNpcMapHotspotMainRegistered = false
IANeighbours._iaNpcMapHotspotSmallRegistered = false

-- When true, user requested "Remove Mod" from the UI. We disable the mod loop and remove runtime objects.
IANeighbours.removeModRequested = false

-- Subsystems and input: set in loadMap / registerActionEvent (nil until then).
IANeighbours.xmlHelper = nil
IANeighbours.placesLoader = nil
IANeighbours.gameLoopHelper = nil
IANeighbours.questRuntimes = IANeighbours.questRuntimes or {}
IANeighbours.questSavegame = nil
--- Set when an incoming phone ring is scheduled (cleared on Answer/Decline or dialog close).
IANeighbours.pendingIncomingPhoneNeighbourId = nil
--- While IAPhoneDialogGUI is open (incoming UI or idle phone opened by keybind).
IANeighbours.incomingPhoneRingDialogOpen = false
--- While the phone shell (IAPhoneDialogGUI) is on screen, whatever the reason: incoming ring UI,
--- dialling outgoing call or the idle phone the player opened with the phone keybind (R17).
--- This is a HUD state and must NOT be treated as "player is in a conversation" — see
--- refreshActiveConversationState() / isPhoneShellOpen().
--- R19: the flag is only a cache. The authoritative predicate is `isPhoneDialogInGuiStack()`
--- (engine dialog list); `isPhoneShellOpen()` self-heals this flag from it.
IANeighbours.phoneShellOpen = false
--- True after gui/IAPhoneTexture.xml was registered with g_overlayManager (imageSliceId iaPhone.*).
IANeighbours._phoneGuiTextureRegistered = false
--- True after the R19 phone art (gui/IAPhoneTextureV2.xml as "iaPhoneV2" + gui/IAPhoneIcons.xml as
--- "iaPhoneIcons") was registered. False keeps the phone shell on the legacy iphone.dds look
--- (IAPhoneDialogGUI.USE_V2_ART is then ignored).
IANeighbours._phoneGuiArtV2Registered = false
--- { neighbourId, neighbourName?, conversation } while an incoming call is pending or the phone UI is open; built before the ring sound / Answer flow.
IANeighbours._incomingPhonePayload = nil
--- Standalone phone IAConversation (no IASituation); updated in IANeighbours:update after Answer.
IANeighbours.activeStandalonePhoneConversation = nil
IANeighbours._incomingCallRingSample = nil
--- Wall-clock (`IANeighbours._wallClockSec`) when unanswered `_incomingPhonePayload` was set in `tryShowIncomingPhoneRing`.
IANeighbours._pendingIncomingPhoneStartedWallClockSec = nil
--- Real-time cap for an unanswered pending offer; after this, payload clears (ring stopped by `clearPendingIncomingPhoneOffer`).
IANeighbours.PENDING_INCOMING_PHONE_MAX_SEC = 20
--- `playSample` loop count for `sound/incoming_call.ogg`.
--- **0** repeats until `stopIncomingCallRingSound()`; **1** plays once.
--- Per-loop duration is the `.ogg` length in your DAW.
IANeighbours.INCOMING_CALL_RING_SAMPLE_LOOPS = 2
--- OUTGOING (player-initiated) call used for the post-quest completion conversation.
--- This is the phone WAITING tone (dialling / line is ringing), NOT the incoming ring.
--- WAITING tone: sound/outgoing_call.ogg (Ogg Vorbis). It is looped (playSample loops = 0) until the
--- character answers or the call is cancelled. The engine only decodes Ogg Vorbis samples, so the tone
--- must ship as .ogg - an .mp3 keeps the line silent. OUTGOING_CALL_WAITING_FALLBACK_SOUND (an already
--- shipped loopable phone ambience) is used when the file is missing, so nothing errors and the call
--- still connects even before a tone is supplied.
IANeighbours.OUTGOING_CALL_WAITING_SOUND = "sound/outgoing_call.ogg"
--- Last-resort waiting tone used when the waiting tone file is missing (shipped with the mod).
IANeighbours.OUTGOING_CALL_WAITING_FALLBACK_SOUND = "sound/phone_background_1.ogg"
--- playSample volume (0..1) for the outgoing waiting tone.
IANeighbours.OUTGOING_CALL_WAITING_VOLUME = 0.6
--- Real seconds (_wallClockSec, independent of game time) the waiting tone plays before the
--- character answers the outgoing call (same 2 s feeling as the old completion ring delay).
IANeighbours.OUTGOING_CALL_CONNECT_DELAY_SEC = 2
--- Real seconds the "No answer" state stays on screen when the called character is asleep
--- (`IANeighbour:isAsleep`). During this time the outgoing layout runs, then the shell returns to
--- the contact list: no call, no conversation, no missed-call marker (the player dialled).
IANeighbours.OUTGOING_CALL_NO_ANSWER_SEC = 2.5
--- Why a player-initiated dial ended without a conversation. Only "sleep" today; kept as a field so
--- the log line (`phone/no_answer reason=...`) stays meaningful if another reason is added.
IANeighbours.OUTGOING_CALL_NO_ANSWER_SLEEP = "sleep"
--- Passed to cancelOutgoingQuestCompletionCall and IATestRunner.onOutgoingCallEnd.
IANeighbours.OutgoingCallEndReason = {
	ANSWERED = "answered",
	CONVERSATION_ENDED = "conversation_ended",
	PHONE_DIALOG_CLOSED = "phone_dialog_closed",
	CANCELLED_BY_PLAYER = "cancelled_by_player",
	IN_GAME_MENU = "in_game_menu",
	INCOMING_CALL = "incoming_call",
	MOD_REMOVED = "mod_removed",
	STATE_RESET = "state_reset",
	NO_ANSWER = "no_answer",
}
--- Passed to `clearPendingIncomingPhoneOffer` (missed = not answered; others = explicit player / UI actions).
IANeighbours.IncomingCallEndReason = {
	MISSED_RING_FINISHED = "missed_ring_finished",
	MISSED_TIMEOUT = "missed_timeout",
	ANSWERED = "answered",
	DECLINED = "declined",
	PHONE_DIALOG_CLOSED = "phone_dialog_closed",
}
--- R19: who started the call. `in` = the character rang (NPC is the caller -> `hello_in/` greeting),
--- `out` = the player dialled from the contact list (-> `hello/` greeting). Defaults to `in`.
IANeighbours.CALL_DIRECTION_IN = "in"
IANeighbours.CALL_DIRECTION_OUT = "out"
--- Refreshed by refreshActiveConversationState(): nil | "phone_ring" | "phone" | "personal"
IANeighbours._activeConversationKind = nil
--- When _activeConversationKind is "personal", "phone" or "phone_ring", which neighbour the player is engaged with.
IANeighbours._activeConversationNeighbourId = nil
--- Set in answerIncomingPhoneFromPayload, cleared in onStandalonePhoneConversationClosed.
IANeighbours.activeStandalonePhoneNeighbourId = nil
--- { neighbourId, neighbourName, conversation, startedWallClockSec, waitingSoundAttempts } while an
--- OUTGOING (player-initiated) call is dialling; nil otherwise. Never overlaps `_incomingPhonePayload`.
IANeighbours._outgoingCallPayload = nil
--- Waiting-tone sample handle for the outgoing call (deleted on answer / cancel / reset).
IANeighbours._outgoingCallWaitingSample = nil
--- Conversation started by the outgoing call once answered; cleared when that call ends so
--- `onOutgoingCallEnd` fires exactly once for the answered conversation.
IANeighbours._outgoingCallAnsweredConversation = nil
--- Monotonic seconds from `dt` in update() (`dt` is milliseconds per frame here, same as gameMs / IAConversation; not game time).
IANeighbours._wallClockSec = 0
--- Minimum real seconds between inbound phone rings (any character).
IANeighbours.GLOBAL_INBOUND_PHONE_COOLDOWN_SEC = 180
--- Inbound phone may open again once `_wallClockSec` reaches this value (any character).
IANeighbours._globalInboundPhoneCooldownUntilWallClockSec = IANeighbours.GLOBAL_INBOUND_PHONE_COOLDOWN_SEC
--- Recurring real-time warning cooldown (seconds) while any homebase setup is incomplete.
--- Starts at 60 s for the first warning, then raised to 600 s after the first warning is shown.
IANeighbours._homebaseSetupWarningCooldownSec = 60
--- Real-time accumulator (seconds) driving the homebase setup warning (reset on each fire).
IANeighbours._homebaseSetupWarningAccumSec = 0
--- AutoDrive startup status is announced once per loaded mission; empty graphs get time to initialize.
IANeighbours._autoDriveStartupNotificationShown = false
IANeighbours._autoDriveStartupGraphWaitSec = 0

IANeighbours.mapInitJob = nil
IANeighbours.mapInitDialogKeybind = nil
IANeighbours.mapNodesDebugKeybind = nil
IANeighbours.mapNodeFocusKeybind = nil
IANeighbours.mapNodeFocusBackKeybind = nil
IANeighbours.mapNodeFocusNextI3dKeybind = nil
IANeighbours.nearbySituation = nil

-- Per-frame counters and XML sync timers (incremented in update).
IANeighbours.gameMs = 0
IANeighbours.gameSeconds = 0
IANeighbours.inboundLoadTimer = 30000  -- Timer for inbound XML loading
IANeighbours.inboundLoadInterval = 30000  -- Load inbound XML every 30 seconds (or when trigger file found)
IANeighbours.outboundSaveTimer = 0  -- Timer for outbound XML saving
IANeighbours.outboundSaveInterval = 30000  -- Save outbound XML every 30 seconds
IANeighbours.inboundCheckTimer = 0
IANeighbours.inboundCheckInterval = 1000  -- Check outbound XML trigger file every 1 second
IANeighbours.lastInboundFileTime = nil  -- Track last known file modification time
IANeighbours.lastInboundFileHash = nil  -- Track last known file content hash (fallback)
IANeighbours.lastOutboundFileTime = nil  -- Track last known outbound file modification time

-- Place corner rectangle: 2m front, variable back (box length = front + back). FS convention: rotation 0 = forward is -Z.
IANeighbours.PLACE_DEBUG_FRONT_M = 3
IANeighbours.PLACE_DEBUG_SIDE_M = 1.5
IANeighbours.PLACE_DEBUG_BOX_LENGTH_VEHICLE = 6   -- box length when withVehicle true, withAttachment false
IANeighbours.PLACE_DEBUG_BOX_LENGTH_ATTACH = 15  -- box length when withAttachment true
IANeighbours.PLACE_DEBUG_BOX_LENGTH_OVERSIZE = 10  -- box length when sizeType == "oversize_vehicle" (bigger than vehicle+attachment)
IANeighbours.PLACE_DEBUG_BOX_LENGTH_LARGE_AREA = 22.5  -- box length when sizeType == "large_area" (vehicle+attachment length + 50%)
IANeighbours.PLACE_DEBUG_SIDE_LARGE_AREA = 4.5    -- box half-width when sizeType == "large_area" (3x PLACE_DEBUG_SIDE_M)
IANeighbours.PLACE_DEBUG_BOX_LENGTH_SILO = 4     -- box length when sizeType == "silo" (farmer silo building)
IANeighbours.PLACE_DEBUG_SIDE_SILO = 2.0          -- box half-width when sizeType == "silo"
--- For vehicle+attachment places, add two collision probes along local −Z
--- (rear of debug box) at this fraction of the back segment (center→rear edge).
--- Matches IAHelper_computePlaceDebugBoxCorners: back = boxLength − PLACE_DEBUG_FRONT_M.
IANeighbours.PLACE_ATTACH_BACK_PROBE_FRACTIONS = { 1 / 4, 2 / 4, 3 / 4 }
IANeighbours.mapInitPlaceDebugParents = {}  -- legacy: { parentNode } per place (corner boxes now drawn as lines, not scene nodes)
IANeighbours.mapInitPlaceDebugBoxes = {}    -- { corners = {{x,y,z} x4}, centerX, centerY, centerZ } drawn per-frame as connected lines (borrow-return box style)

--- Placeable tool size index: cycled via the "Fields of Stories: Place Size Selection" keybind.
-- 1=character, 2=vehicle, 3=vehicle_attachment, 4=oversize_vehicle, 5=large_area, 6=silo
IANeighbours.placeableToolSizeIndex = 1
IANeighbours.PLACEABLE_TOOL_MAX_SIZE = 6

--- Default radius (m) for place collision check - small sphere at place position.
IANeighbours.PLACE_COLLISION_CHECK_RADIUS = 0.5

--- Radius (m) for character-only places (withVehicle==false and withAttachment==false): smaller probe + smaller displayed sphere.
IANeighbours.PLACE_COLLISION_CHECK_RADIUS_CHARACTER_ONLY = 0.4

--- Wireframe debug sphere radius (m) at map-init place centers when IANeighbours.debug; visual only, not used for overlapSphere blocking.
IANeighbours.PLACE_COLLISION_DEBUG_SPHERE_RADIUS_M = 2.5

--- Wireframe debug sphere radius (m) for character-only places (withVehicle==false and withAttachment==false).
IANeighbours.PLACE_COLLISION_DEBUG_SPHERE_RADIUS_CHARACTER_ONLY_M = 0.4

--- Wider sphere (m) for on-foot public_place parking selection only (isPlaceBlocked with forPublicPlaceParkingSelection); detects parked vehicles better than PLACE_COLLISION_CHECK_RADIUS.
IANeighbours.ROADSIDE_PARKING_OCCUPANCY_RADIUS_M = 3.5

--- Collision filter groups (from i3d collisionFilterGroup via
--- getCollisionFilterGroup) to exclude after overlap, e.g. sidewalks (0x601c).
--- Add a water plane's group after logging it on a hit node; do not use names.
IANeighbours.PLACE_BLOCKING_EXCLUDE_COLLISION_FILTER_GROUPS = { 0x601c, 0x80000000 }

--- Optional overlapSphere collisionMask (FS25 GDN: integer, defaults to all bits).
--- Set only when a bitmask is known to omit water/static decorative layers;
--- otherwise leave nil for the full query and post-filters above.
IANeighbours.PLACE_OVERLAP_SPHERE_COLLISION_MASK = nil

--- Case-insensitive node names excluded from place blocking: exact
--- "collision"/"tipCollision", or names containing "trigger", "boundary",
--- "mapboundaries", or "waterplane". IAHelper also checks full names/parents.
IANeighbours.PLACE_BLOCKING_EXCLUDE_NODE_NAMES = { "collision", "tipcollision", "trigger", "boundary", "mapboundaries", "waterplane" }

source(IANeighbours.dir .. "lib/core/IAHelper.lua")
source(IANeighbours.dir .. "lib/core/IAHumanCharacter.lua")
source(IANeighbours.dir .. "lib/gui/IAConversationDialog.lua")
source(IANeighbours.dir .. "lib/gui/IAMapInitDialogGUI.lua")
source(IANeighbours.dir .. "lib/gui/IAMapPlacesGenDialogGUI.lua")
source(IANeighbours.dir .. "lib/gui/IAMapFirstLoadTutorialDialogGUI.lua")
source(IANeighbours.dir .. "lib/gui/IAPhoneDialogGUI.lua")
source(IANeighbours.dir .. "lib/gui/ConstructionFoSGUI.lua")
source(IANeighbours.dir .. "lib/gui/IABulkRemoveConfirmGUI.lua")
source(IANeighbours.dir .. "lib/world/IAFarmlandTrade.lua")
source(IANeighbours.dir .. "lib/conversation/IAConversationAssets.lua")
source(IANeighbours.dir .. "lib/conversation/IAConversation.lua")
source(IANeighbours.dir .. "lib/neighbour/IANeighbourDynamicConversationData.lua")
source(IANeighbours.dir .. "lib/core/XMLHelper.lua")
source(IANeighbours.dir .. "lib/neighbour/IANeighbour.lua")
source(IANeighbours.dir .. "lib/neighbour/IANeighbourVehicle.lua")
source(IANeighbours.dir .. "lib/neighbour/IANeighbourPlaceable.lua")
source(IANeighbours.dir .. "lib/neighbour/IAEquipmentPresence.lua")
source(IANeighbours.dir .. "lib/neighbour/IAAIJob.lua")
source(IANeighbours.dir .. "lib/world/IAFieldwork.lua")
source(IANeighbours.dir .. "lib/mission/IAFieldOutcomeMissionProbeEvaluator.lua")
source(IANeighbours.dir .. "lib/situation/IASituation.lua")
source(IANeighbours.dir .. "lib/situation/IASituationConfig.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestDefinition.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestRuntime.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestStateMachine.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestConditionEvaluator.lua")
-- World/places forest scan (50 m cell grid, tree density, border + slope filters, spot search).
-- Sourced BEFORE the quest position resolver, whose `forest` selector delegates to it.
source(IANeighbours.dir .. "lib/world/IAForestPlaces.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestPositionResolver.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestFieldSurvey.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestVehicleProvisioning.lua")
-- R18: unified borrow return (collect pose = real unit pose, original-slot parking, trailer
-- emptying). Sourced before the step handlers/manager that call it.
source(IANeighbours.dir .. "lib/quest/IAQuestBorrowReturn.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestItemProvisioning.lua")
source(IANeighbours.dir .. "lib/quest/IAWorldObjectTransport.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestFieldwork.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestMeeting.lua")
-- R24 (Kyle workout): follow path + facing next waypoint, no animation. Sourced before the step
-- handlers that tick it. Merge with feature/charakter_animation later.
source(IANeighbours.dir .. "lib/quest/IAQuestFollow.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestStepHandlers.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestStepExecution.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestSavegame.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestMission.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestManager.lua")
source(IANeighbours.dir .. "lib/ui/IAQuestUI.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestRewards.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestLint.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestVehicleCondition.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestSnowHelper.lua")
source(IANeighbours.dir .. "lib/quest/IAQuestOfferTrigger.lua")
source(IANeighbours.dir .. "lib/world/IAMapPlace.lua")
source(IANeighbours.dir .. "lib/world/IAPlacesLoader.lua")
source(IANeighbours.dir .. "lib/world/IAMapInitJob.lua")
source(IANeighbours.dir .. "lib/neighbour/IAHomebaseParking.lua")
source(IANeighbours.dir .. "lib/situation/IAGameLoopHelper.lua")
source(IANeighbours.dir .. "lib/mission/IAFieldOutcomeMission.lua")
source(IANeighbours.dir .. "lib/world/IATargetMapHotspot.lua")
source(IANeighbours.dir .. "lib/ui/IAQuestItemIcon.lua")
source(IANeighbours.dir .. "lib/ui/IAQuestWorldMarker.lua")
-- R17: reusable time-skip cinematic (camera above the player + ~360x time + rotating overlay).
-- Sourced before IAHud because IAHud:draw renders its overlay.
source(IANeighbours.dir .. "lib/situation/IATimeSkipCinematic.lua")
source(IANeighbours.dir .. "lib/ui/IAHud.lua")
IAsafeCall("IANeighbours.sourcePlaceableHelper", function()
source(IANeighbours.dir .. "lib/world/IAPlaceableHelper.lua")
end)

IAsafeCall("IANeighbours.sourcePlaceablePlacementDetector", function()
source(IANeighbours.dir .. "lib/world/IAPlaceablePlacementDetector.lua")
end)

IAsafeCall("IANeighbours.sourceFieldOutcomeDeliveryHelper", function()
source(IANeighbours.dir .. "lib/mission/IAFieldOutcomeDeliveryHelper.lua")
end)
source(IANeighbours.dir .. "lib/mission/IAMissionBorrow.lua")
source(IANeighbours.dir .. "lib/mission/IAForceCompleteContract.lua")
source(IANeighbours.dir .. "lib/core/IASettings.lua")
source(IANeighbours.dir .. "lib/debug/IADebugDraw.lua")
source(IANeighbours.dir .. "lib/debug/IAConsoleCommands.lua")
source(IANeighbours.dir .. "lib/core/IAInput.lua")
source(IANeighbours.dir .. "lib/ui/IADialogLoader.lua")
source(IANeighbours.dir .. "lib/world/IAFarmlandTools.lua")
source(IANeighbours.dir .. "lib/neighbour/IANeighbourRoster.lua")
source(IANeighbours.dir .. "lib/neighbour/IAPhoneCallLifecycle.lua")
source(IANeighbours.dir .. "lib/world/IAPlaceBlocking.lua")
source(IANeighbours.dir .. "lib/world/IAPlaceTools.lua")
source(IANeighbours.dir .. "IAAutoDriveHelper.lua")
source(IANeighbours.dir .. "IADriveSituation.lua")
-- R17: the AI test harness must load independently of the debug log flag, which now defaults to
-- false in production. The harness arms itself by writing lib/testFramework/iaTestActive.xml into
-- the mod folder (excluded from release builds), so that file is the real switch:
-- load the framework when the debug log is on (dev) OR when an active-test file is present.
local iaTestActivePath = IANeighbours.dir .. "lib/testFramework/iaTestActive.xml"
local iaHasActiveTestFile = fileExists ~= nil and fileExists(iaTestActivePath) == true
-- Release zips do not ship lib/testFramework (helper/Build-ModZip.ps1), so only source it when present.
local iaHasTestFramework = fileExists ~= nil and fileExists(IANeighbours.dir .. "lib/testFramework/IATestRunner.lua") == true
if iaHasTestFramework and (IANeighbours.debug or iaHasActiveTestFile) then
	local okTestRunner = IAsafeCall("IANeighbours.sourceTestFramework", function()
source(IANeighbours.dir .. "lib/testFramework/IATestRunner.lua")
source(IANeighbours.dir .. "lib/testFramework/IATestScenarios.lua")
source(IANeighbours.dir .. "lib/testFramework/IATestRegistry.lua")
	end)
	if not okTestRunner then
		IAprintConsole("IANeighbours:load", "Test framework failed to load; see IA-Log for details")
	end
end

-- Vehicle borrow-access spec: register at mod load (before loadMap / validateTypes), not via source().
if g_specializationManager ~= nil then
	local borrowSpecName = string.format("%s.borrowAccess", g_currentModName)
	if g_specializationManager:getSpecializationObjectByName(borrowSpecName) == nil then
		g_specializationManager:addSpecialization(
			"borrowAccess",
			"IABorrowAccess",
			IANeighbours.dir .. "lib/quest/IABorrowAccess.lua",
			nil
		)
	end
end

function IANeighbours:loadMap()
	-- Multiplayer: do not register GUI, hooks, or helpers. On host/dedicated this matches
	-- g_server ~= nil and g_currentMission.missionDynamicInfo.isMultiplayer; MP clients skip the same way via isMultiplayer.
	if g_currentMission ~= nil and g_currentMission.missionDynamicInfo ~= nil and g_currentMission.missionDynamicInfo.isMultiplayer then
		IANeighbours.BlockMod = true
		return
	end

	-- Reset outgoing-call runtime state on (re)load so a stale dialling call never survives a savegame load.
	IANeighbours._outgoingCallPayload = nil
	IANeighbours._outgoingCallAnsweredConversation = nil
	IANeighbours.stopOutgoingCallWaitingSound(IANeighbours.OutgoingCallEndReason.STATE_RESET)
	IANeighbours._autoDriveStartupNotificationShown = false
	IANeighbours._autoDriveStartupGraphWaitSec = 0
	-- R17: the phone shell is transient UI — never let an open-phone flag survive a (re)load.
	IANeighbours.incomingPhoneRingDialogOpen = false
	IANeighbours.phoneShellOpen = false

	-- Reset the R17 time-skip cinematic on (re)load: drop a stale camera and restore the time scale
	-- the player had selected before the skip (a reload must never leave 360x active).
	if IATimeSkipCinematic ~= nil and type(IATimeSkipCinematic.stop) == "function" then
		IAsafeCall("IANeighbours.loadMap.stopTimeSkip", IATimeSkipCinematic.stop, "load_map")
	end

	IANeighbours.didStripVanillaFieldMissionsOnLoad = false
	IANeighbours.didNormalizeAssignedFieldCropsOnFirstLoad = true -- DISABLED: leave field state unchanged on initial farmland assignment

	local ui = g_currentMission.inGameMenu

	if FSCareerMissionInfo ~= nil and type(FSCareerMissionInfo.saveToXMLFile) == "function" then
		FSCareerMissionInfo.saveToXMLFile = Utils.appendedFunction(FSCareerMissionInfo.saveToXMLFile, function()
			if IAQuestSavegame ~= nil and IANeighbours.questSavegame ~= nil then
				IAsafeCall("IANeighbours.saveQuestState",
					function() IANeighbours.questSavegame:save(IANeighbours.questRuntimes) end)
			end
			if IAQuestManager ~= nil and IANeighbours.questManager ~= nil and type(IANeighbours.questManager.onSave) == "function" then
				IAsafeCall("IANeighbours.saveQuestManager",
					function() IANeighbours.questManager:onSave() end)
			end
		end)
	end

	-- if IANeighbours.debug then
	-- 	IAprintDebug("IANeighbours:loadMap", "IANeighbours "..g_currentMission.missionInfo.savegameDirectory.."/guiProfiles.xml")
	-- 	local xmlFile = loadXMLFile("Temp", "dataS/guiProfiles.xml")
	-- 	saveXMLFileTo(xmlFile, g_currentMission.missionInfo.savegameDirectory.."/guiProfiles.xml")
	-- 	delete(xmlFile);
	-- end
	--IANeighbours:loadInboundXML()

	-- Initialize IAXMLHelper
	IANeighbours.xmlHelper = IAXMLHelper.new(IANeighbours)
	IANeighbours.questSavegame = IAQuestSavegame.new(IANeighbours)
	IANeighbours.questRuntimes = IANeighbours.questRuntimes or {}
	IANeighbours.questUI = IAQuestUI.new(IANeighbours)
	IANeighbours.questRewards = IAQuestRewards.new(IANeighbours)
	IANeighbours.questManager = IAQuestManager.new(IANeighbours)
	IANeighbours.questManager.ui = IANeighbours.questUI
	IANeighbours.questManager.rewards = IANeighbours.questRewards
	IANeighbours.questManager:loadDefinitions()
	IANeighbours.questSavegame:load(IANeighbours.questRuntimes)
	IANeighbours.questManager:syncFromSavegame()
	
	if IANeighbours.update ~= nil then
		local _previousUpdate = IANeighbours.update
		function IANeighbours:update(dt)
			if _previousUpdate ~= nil then
				_previousUpdate(self, dt)
			end
			if self.questManager ~= nil and type(self.questManager.update) == "function" then
				local timer = self.debugPerformance and IAHelper_frameTimerStart() or nil
				self.questManager:update(dt, { dt = dt, time = self.gameSeconds or g_currentMission and g_currentMission.time or nil })
				if timer ~= nil then
					IAHelper_frameTimerEnd(timer, self.frameTimeLogThresholdMs, "IAQuestManager:update")
				end
			end
		end
	end
	
	-- Initialize IAPlacesLoader (loads all places into IANeighbours.places from XML + init + placeables)
	IANeighbours.placesLoader = IAPlacesLoader.new(IANeighbours)
	
	-- Seed the placeable placement detector with existing placeables (so savegame reloads don't re-process)
	if IAPlaceablePlacementDetector ~= nil then
		IAPlaceablePlacementDetector:seedFromExistingPlaceables()
	end

	-- Initialize IAGameLoopHelper
	IANeighbours.gameLoopHelper = IAGameLoopHelper.new(IANeighbours)

	-- Pre-register farmer NPC keys in g_npcManager.nameToNPC before the engine loads
	-- savegame npc.xml, which happens after loadMap() returns and before update().
	IANeighbours:preRegisterFarmerNpcNames()

	if IAFieldOutcomeMission ~= nil and type(IAFieldOutcomeMission.registerWithMissionManager) == "function" then
		IAFieldOutcomeMission.registerWithMissionManager()
	end

	-- Quest contracts: register the field-independent mission type and block accepting them
	-- from the standard contracts overview (they are accepted via smalltalk / iaStartQuest).
	if IAQuestMission ~= nil then
		if type(IAQuestMission.registerWithMissionManager) == "function" then
			IAQuestMission.registerWithMissionManager()
		end
		if type(IAQuestMission.installContractsAcceptGuard) == "function" then
			IAQuestMission.installContractsAcceptGuard()
		end
	end

	if IAForceCompleteContract ~= nil and type(IAForceCompleteContract.install) == "function" then
		IAForceCompleteContract.install()
	end

	-- Lift active mission cap (vanilla uses hasFarmReachedMissionLimit and MAX_MISSIONS for generation/UI).
	-- Set MAX_MISSIONS on the CLASS table (not g_missionManager instance) so getFreeActiveMissionId
	-- and getCanStartNewMissionGeneration both see the raised limit (1000).
	if MissionManager ~= nil and MissionManager.hasFarmReachedMissionLimit ~= nil then
		MissionManager.MAX_MISSIONS = 1000

		-- Per-farm limit: always return false (unlimited).
		MissionManager.hasFarmReachedMissionLimit = Utils.overwrittenFunction(
			MissionManager.hasFarmReachedMissionLimit,
			IANeighbours.hasFarmReachedMissionLimit)
	end

	-- Map init job (used for map init spawn and for update-driven debug, e.g. map nodes debug)
	IANeighbours.mapInitJob = IAMapInitJob.new(self)

	-- Map init job (used for map init spawn and for update-driven debug, e.g. map nodes debug)
	IANeighbours.mapInitJob = IAMapInitJob.new(self)
	IAMapInitJob.getMapReferenceData() --initialize the map reference data by triggering the map async data loading
	
	--g_currentMission.aiSystem:consoleCommandAIEnableDebug()

	IANeighbours.registerConsoleCommands()
	--[=====[
	if addConsoleCommand ~= nil then
		addConsoleCommand("iaForceFieldwork", "Fields of Stories: force a neighbour into a fieldwork situation", "consoleCommandIaForceFieldwork", IANeighbours, "[index|id|name]")
		addConsoleCommand(
			"iaRebuildSchedule",
			"Fields of Stories: rebuild a neighbour's daily fieldwork schedule (regenerates contract offers)",
			"consoleCommandIaRebuildSchedule", IANeighbours, "[index|id|name]")
		addConsoleCommand(
			"iaForceSituation",
			"Fields of Stories: force a neighbour into a specific situation (if eligible)",
			"consoleCommandIaForceSituation", IANeighbours, "[index|id|name]; [situationId]")
		addConsoleCommand(
			"iaTriggerNextCall",
			"Fields of Stories: trigger the next incoming phone call now (bypasses cooldowns)",
			"consoleCommandIaTriggerNextCall", IANeighbours, "[neighbour index|id|name]")
		addConsoleCommand("iaToggleVehiclePresenceDebug", "Fields of Stories: toggle map-wide vehicle/attachment presence debug markers", "consoleCommandIaToggleVehiclePresenceDebug", IANeighbours)
		addConsoleCommand(
			"iaToggleFieldworkBorderDebug",
			"Fields of Stories: toggle fieldwork border/alignment debug markers (all active fieldworks)",
			"consoleCommandIaToggleFieldworkBorderDebug", IANeighbours)
		addConsoleCommand(
			"iaToggleFieldMissionProbeDebug",
			"Fields of Stories: toggle field-outcome mission probe debug markers (active phone contracts)",
			"consoleCommandIaToggleFieldMissionProbeDebug", IANeighbours)
		addConsoleCommand(
			"iaToggleGrassFoliageDebug",
			"Fields of Stories: toggle 0.5m-grid grass foliage fill level debug markers (GRASS_MOWING missions)",
			"consoleCommandIaToggleGrassFoliageDebug", IANeighbours)
		addConsoleCommand("iaShowFieldProbes", "Fields of Stories: show ring+grid probe debug markers for a field by farmland ID", "consoleCommandIaShowFieldProbes", IANeighbours, "[farmlandId]")
		addConsoleCommand(
			"iaDumpGrowthStates",
			"Fields of Stories: dump all growth state names via getFruitTypeGrowthStateName (optional fruit name filter)",
			"consoleCommandIaDumpGrowthStates", IANeighbours, "[fruitName]")
		-- TEMP: combine auger pipe fold verification (remove once spawn/parking wiring is confirmed)
		addConsoleCommand("iaCombinePipeInfo", "Fields of Stories (TEMP): print nearest combine pipe (auger) state fields", "consoleCommandIaCombinePipeInfo", IANeighbours)
		addConsoleCommand("iaFoldCombinePipe", "Fields of Stories (TEMP): fold the nearest combine's auger pipe in", "consoleCommandIaFoldCombinePipe", IANeighbours)
		addConsoleCommand("iaUnfoldCombinePipe", "Fields of Stories (TEMP): unfold the nearest combine's auger pipe out", "consoleCommandIaUnfoldCombinePipe", IANeighbours)
		addConsoleCommand("iaLiftState", "Fields of Stories: print lowered/fold state of nearest implements", "consoleCommandIaLiftState", IANeighbours, "[neighbourIndex]")
		addConsoleCommand("iaLift", "Fields of Stories: force-lift the nearest implement", "consoleCommandIaLift", IANeighbours, "[neighbourIndex]")
		addConsoleCommand("iaDumpJoints", "Fields of Stories: dump all fields of attacher joints on neighbour 1's tractor", "consoleCommandIaDumpJoints", IANeighbours)
		addConsoleCommand(
			"iaDumpSeedCalendar",
			"Fields of Stories: dump current month/period + planting calendar for all fruit types",
			"consoleCommandIaDumpSeedCalendar", IANeighbours, "[fruitNameFilter]")
		addConsoleCommand("iaSpawnPlaceable", "Fields of Stories: spawn a placeable at the player position (optional: xmlFilename)", "consoleCommandIaSpawnPlaceable", IANeighbours, "[xmlFilename]")
		addConsoleCommand("iaSiloAccessTest", "Fields of Stories (TEMP): test silo access — dump silo data for current mission's farmer", "consoleCommandIaSiloAccessTest", IANeighbours)
		addConsoleCommand("iaSiloSetForeign", "Fields of Stories (TEMP): set foreignSilo=true on all farmer silos", "consoleCommandIaSiloSetForeign", IANeighbours)
		addConsoleCommand("iaSiloSetFarm1", "Fields of Stories (TEMP): set ownerFarmId=1 on all farmer silos (revert with iaSiloSetFarm99)", "consoleCommandIaSiloSetFarm1", IANeighbours)
		addConsoleCommand("iaSiloSetFarm99", "Fields of Stories (TEMP): restore ownerFarmId=99 on all farmer silos", "consoleCommandIaSiloSetFarm99", IANeighbours)
		addConsoleCommand("iaSiloStationFarm1", "Fields of Stories (TEMP): set unloadingStation+loadingStation.ownerFarmId=1 on all silos", "consoleCommandIaSiloStationFarm1", IANeighbours)
		addConsoleCommand("iaSiloStationRestore", "Fields of Stories (TEMP): restore unloadingStation+loadingStation.ownerFarmId on all silos", "consoleCommandIaSiloStationRestore", IANeighbours)
		addConsoleCommand(
			"iaSiloDumpFuncs",
			"Fields of Stories (TEMP): dump all functions on unloadingStation, loadingStation, storageSystem to find access gate",
			"consoleCommandIaSiloDumpFuncs", IANeighbours)
		addConsoleCommand(
			"iaSiloHookTest",
			"Fields of Stories (TEMP): test silo access hooks — show status, mark/unmark a silo, verify getIsFillAllowedFromFarm",
			"consoleCommandIaSiloHookTest", IANeighbours)
		addConsoleCommand("iaCyclePlaceSize", "Fields of Stories: cycle placeable tool size (1-5) for construction preview", "consoleCommandIaCyclePlaceSize", IANeighbours)
		addConsoleCommand("iaHarvestTrack", "Fields of Stories (TEMP): show harvest tracking state for all active FoS missions", "consoleCommandIaHarvestTrack", IANeighbours)
		-- Performance debugging console commands
		addConsoleCommand("iaPerfToggleNeighbours", "Fields of Stories: toggle skipNeighbourUpdate (disable all neighbour per-frame updates)", "consoleCommandIaPerfToggleNeighbours", IANeighbours)
		addConsoleCommand("iaPerfToggleDebugDrawing", "Fields of Stories: toggle skipDebugDrawing (disable all per-frame debug visual overlays)",
			"consoleCommandIaPerfToggleDebugDrawing", IANeighbours)
		addConsoleCommand("iaPerfToggleBorrowUpdate", "Fields of Stories: toggle skipBorrowUpdate (disable per-frame IAMissionBorrow.update)", "consoleCommandIaPerfToggleBorrowUpdate", IANeighbours)
		addConsoleCommand("iaPerfStatus", "Fields of Stories: print current performance debugging toggle states", "consoleCommandIaPerfStatus", IANeighbours)
		addConsoleCommand("iaPerfEnableAll", "Fields of Stories: enable labeled profiling [thresholdMs, default 2]", "consoleCommandIaPerfEnableAll", IANeighbours)
		addConsoleCommand("iaPerfDisableAll", "Fields of Stories: disable all performance debugging toggles and guards", "consoleCommandIaPerfDisableAll", IANeighbours)
		-- TEMP: combine auger pipe fold verification (remove once spawn/parking wiring is confirmed)
		addConsoleCommand("iaCombinePipeInfo", "Fields of Stories (TEMP): print nearest combine pipe (auger) state fields", "consoleCommandIaCombinePipeInfo", IANeighbours)
		addConsoleCommand("iaFoldCombinePipe", "Fields of Stories (TEMP): fold the nearest combine's auger pipe in", "consoleCommandIaFoldCombinePipe", IANeighbours)
		addConsoleCommand("iaUnfoldCombinePipe", "Fields of Stories (TEMP): unfold the nearest combine's auger pipe out", "consoleCommandIaUnfoldCombinePipe", IANeighbours)

		addConsoleCommand("iaOpenConstruction", "Open the construction menu", "consoleCommandIaOpenConstruction", IANeighbours)

		addConsoleCommand("iaHudForceShow", "Fields of Stories: force the construction-place HUD overlay to stay visible (toggle)", "consoleCommandIaHudForceShow", IANeighbours)
		addConsoleCommand("iaHudDebugDraw", "Fields of Stories: toggle per-frame debug logging from the HUD draw hook", "consoleCommandIaHudDebugDraw", IANeighbours)

	end
]=====]

	-- Mod settings: load persisted values and register the in-game settings page UI
	-- (Pause menu -> General settings). UI registration is deferred to the first
	-- InGameMenu open so the settings page is fully built.
	if IASettings ~= nil then
		IASettings.initialize()
		InGameMenu.onMenuOpened = Utils.appendedFunction(InGameMenu.onMenuOpened, IASettings.registerInGameMenuSettings)
	end

	if IABorrowAccess ~= nil then
		IABorrowAccess.registerConsoleCommands()
	end

	if IANeighbours.debug and IATestRunner ~= nil then
		IATestRunner.registerConsoleCommands()
	end

	IANeighbours.registerNpcMapHotspotTexture()
	IANeighbours.registerCharacterPortraitTextures()
	g_gui:loadProfiles(Utils.getFilename("lib/gui/guiProfiles.xml", IANeighbours.dir))
	-- Bitmap GUI elements do not get modEnvironment; register phone atlas
	if not IANeighbours._phoneGuiTextureRegistered and g_overlayManager ~= nil and g_overlayManager.addTextureConfigFile ~= nil then
		local texPath = Utils.getFilename("lib/gui/IAPhoneTexture.xml", IANeighbours.dir)
		if texPath ~= nil and texPath ~= "" and fileExists(texPath) then
			g_overlayManager:addTextureConfigFile(texPath, "iaPhone")
			IANeighbours._phoneGuiTextureRegistered = true
		end
	end

	-- Register construction-menu category icon atlas (textures/iaConstructionFoS.xml)
	if g_overlayManager ~= nil and g_overlayManager.addTextureConfigFile ~= nil then
		local conFoSAtlas = Utils.getFilename("textures/iaConstructionFoS.xml", IANeighbours.dir)
		if conFoSAtlas ~= nil and conFoSAtlas ~= "" and fileExists(conFoSAtlas) then
			g_overlayManager:addTextureConfigFile(conFoSAtlas, "iaConstructionFoS")
		end
	end

	-- Preload mod conversation dialog so it is registered before first use (avoids path/timing issues)
	IAConversation.ensureConversationDialogLoaded()
	-- Preload Map Init dialog (opened with Shift+F3 when no map config)
	IANeighbours.ensureMapInitDialogLoaded()
	IANeighbours.ensureMapPlacesGenDialogLoaded()
	IANeighbours.ensureFirstLoadTutorialDialogLoaded()
	IANeighbours.ensurePhoneDialogLoaded()

	-- Dump ConversationDialog.xml to log (for debugging layout / element names)
	--IANeighbours.xmlHelper:dumpXML("dataS/gui/dialogs/ConversationDialog.xml", "ConversationDialog.xml")

	
	IANeighbours.registerActionEventHooks()


	if g_currentMission.maxNumHirables == 10 then
		g_currentMission.maxNumHirables = g_currentMission.maxNumHirables + 20
	end

	IANeighbours.initPlayerStyleTemplates()

	-- Install construction-menu hooks for Fields of Stories category (placeables)
	if ConstructionFoSGUI ~= nil and ConstructionFoSGUI.installHooks ~= nil then
		ConstructionFoSGUI.installHooks()
	end

	-- Install in-game HUD overlay (shown when FoS tool placeable selected in construction menu)
	if IAHud ~= nil and IAHud.installHooks ~= nil then
		IAHud.installHooks()
	end

	--IANeighbours:loadInitialNpcs()


--	IANeighbours.fixInGameMenu(guiIANeighbours,"ingameMenuFieldsOfStories", {0,0,1024,1024}, 2, IANeighbours:makeIANeighboursEnabledPredicate())

--	guiIANeighbours:initialize()	
end

--- Remove mod runtime objects (situations, vehicles, neighbours, NPCs) and block further updates.
-- Intended for the Map Init dialog "Remove Mod" button.
function IANeighbours:requestRemoveMod()
	if self.removeModRequested == true then
		return
	end
	self.removeModRequested = true
	-- Immediately stop running logic after cleanup
	self:performRemoveModCleanup()
	self.BlockMod = true
	-- Outbound minimal XML is written on the next career save (savegame folder is not writable outside saveToXMLFile on FS25/UWP).
end

--- Always allow more missions for this farm (disables per-farm limit).
function IANeighbours:hasFarmReachedMissionLimit(superFunc, farmId)
	return false
end

--- Resolve neighbour from developer-console token: 1-based list index, character id, or case-insensitive name.
function IANeighbours:resolveNeighbourForConsoleToken(token)
	if token == nil then
		return nil
	end
	token = tostring(token):match("^%s*(.-)%s*$") or ""
	if token == "" then
		return nil
	end
	local list = self.neighbours or {}
	local num = tonumber(token)
	if num ~= nil then
		local i = math.floor(num + 1e-9)
		if i >= 1 and i <= #list then
			return list[i]
		end
	end
	local tokenLower = string.lower(token)
	for _, n in ipairs(list) do
		if n ~= nil then
			if tostring(n.id) == token then
				return n
			end
			if n.name ~= nil and string.lower(tostring(n.name)) == tokenLower then
				return n
			end
		end
	end
	return nil
end

--- True when the AI test harness should run (a test is armed or a run-all sequence is active).
--- R17: this must NOT depend on IANeighbours.debug — that switch defaults to false now, and the
--- harness is the only thing that drives the scenario action queue.
--- @return boolean
function IANeighbours.isTestHarnessActive()
	if IATestRunner == nil then
		return false
	end
	if IATestRegistry ~= nil then
		if IATestRegistry.enabled == false then
			return false
		end
		if type(IATestRegistry.hasActiveTests) == "function" and IATestRegistry.hasActiveTests() then
			return true
		end
	end
	if IATestRunner._testActive == true or IATestRunner._autoRunStarted == true then
		return true
	end
	if type(IATestRunner._autoRunQueue) == "table" and #IATestRunner._autoRunQueue > 0 then
		return true
	end
		return false
end
	--[=====[
	print(string.format("[iaSiloSetForeign] Done. %d silo(s) updated. Try unloading now.", #silos))
end

--- TEMP: iaSiloSetFarm1 — set ownerFarmId=1 on all farmer silos
function IANeighbours:consoleCommandIaSiloSetFarm1()
	local silos = self:iaFindAllFarmerSilos()
	for _, s in ipairs(silos) do
		s:setOwnerFarmId(1, true)
		print(string.format("[iaSiloSetFarm1] %s ownerFarmId=1", tostring(s.uniqueId)))
	end
	print(string.format("[iaSiloSetFarm1] Done. %d silo(s) updated. Try unloading now.", #silos))
end

--- TEMP: iaSiloSetFarm99 — restore ownerFarmId=99
function IANeighbours:consoleCommandIaSiloSetFarm99()
	local silos = self:iaFindAllFarmerSilos()
	for _, s in ipairs(silos) do
		s:setOwnerFarmId(99, true)
		print(string.format("[iaSiloSetFarm99] %s ownerFarmId=99", tostring(s.uniqueId)))
	end
	print(string.format("[iaSiloSetFarm99] Done. %d silo(s) restored.", #silos))
end

--- TEMP: iaSiloStationFarm1 — set unloadingStation+loadingStation.ownerFarmId=1 (NOT placeable ownerFarmId)
function IANeighbours:consoleCommandIaSiloStationFarm1()
	local silos = self:iaFindAllFarmerSilos()
	for _, s in ipairs(silos) do
		local ss = s.spec_silo
		if ss ~= nil then
			if ss.unloadingStation ~= nil then
				self._iaSiloOriginalUnloadFarmId = ss.unloadingStation.ownerFarmId
				ss.unloadingStation.ownerFarmId = 1
			end
			if ss.loadingStation ~= nil then
				self._iaSiloOriginalLoadFarmId = ss.loadingStation.ownerFarmId
				ss.loadingStation.ownerFarmId = 1
			end
			print(string.format("[iaSiloStationFarm1] %s unloadingStation.ownerFarmId=%s loadingStation.ownerFarmId=%s",
				tostring(s.uniqueId),
				tostring(ss.unloadingStation and ss.unloadingStation.ownerFarmId),
				tostring(ss.loadingStation and ss.loadingStation.ownerFarmId)))
		end
	end
	print(string.format("[iaSiloStationFarm1] Done. %d silo(s) — placeable ownerFarmId unchanged. Try unloading now.", #silos))
end

--- TEMP: iaSiloStationRestore — restore station ownerFarmIds
function IANeighbours:consoleCommandIaSiloStationRestore()
	local silos = self:iaFindAllFarmerSilos()
	for _, s in ipairs(silos) do
		local ss = s.spec_silo
		if ss ~= nil then
			if ss.unloadingStation ~= nil and self._iaSiloOriginalUnloadFarmId ~= nil then
				ss.unloadingStation.ownerFarmId = self._iaSiloOriginalUnloadFarmId
			end
			if ss.loadingStation ~= nil and self._iaSiloOriginalLoadFarmId ~= nil then
				ss.loadingStation.ownerFarmId = self._iaSiloOriginalLoadFarmId
			end
		end
	end
	self._iaSiloOriginalUnloadFarmId = nil
	self._iaSiloOriginalLoadFarmId = nil
	print(string.format("[iaSiloStationRestore] Done. Stations restored to original farm IDs."))
end

--- TEMP: iaSiloDumpFuncs — dump all callable functions on silo stations & storageSystem
function IANeighbours:consoleCommandIaSiloDumpFuncs()
	local silos = self:iaFindAllFarmerSilos()
	if #silos == 0 then print("[iaSiloDumpFuncs] No silos found") return end

	local s = silos[1]
	local ss = s.spec_silo
	if ss == nil then print("[iaSiloDumpFuncs] No spec_silo") return end

	print("=== unloadingStation functions ===")
	if ss.unloadingStation ~= nil then
		for k, v in pairs(ss.unloadingStation) do
			if type(v) == "function" then print("  " .. k) end
		end
	else
		print("  nil")
	end

	print("=== loadingStation functions ===")
	if ss.loadingStation ~= nil then
		for k, v in pairs(ss.loadingStation) do
			if type(v) == "function" then print("  " .. k) end
		end
	else
		print("  nil")
	end

	print("=== silo storages[1] functions ===")
	if ss.storages ~= nil and ss.storages[1] ~= nil then
		for k, v in pairs(ss.storages[1]) do
			if type(v) == "function" then print("  " .. k) end
		end
	else
		print("  nil")
	end

	print("=== storageSystem functions ===")
	if g_currentMission ~= nil and g_currentMission.storageSystem ~= nil then
		for k, v in pairs(g_currentMission.storageSystem) do
			if type(v) == "function" then print("  " .. k) end
		end
	else
		print("  nil")
	end

	print("[iaSiloDumpFuncs] Done. Look for getIsFillType*, canUnload*, isAllowed* functions.")
end

--- TEMP: iaSiloHookTest — test the silo station access hooks
-- Usage: iaSiloHookTest           -> show status of all farmer silos + hook state
--        iaSiloHookTest mark <id>  -> mark silo by uniqueId substring as mission-accessible
--        iaSiloHookTest unmark <id> -> remove mission access mark
--        iaSiloHookTest call <id>  -> call getIsFillAllowedFromFarm(1) on silo's unloadingStation
function IANeighbours:consoleCommandIaSiloHookTest(markOrUnmark, idToken)
	local silos = self:iaFindAllFarmerSilos()
	print(string.format("[iaSiloHookTest] Found %d farmer silo(s)", #silos))

	-- Show hook installation status
	if IABorrowAccess ~= nil then
		print(string.format("  Hooks installed: accessHandler=%s siloStation=%s",
			tostring(IABorrowAccess._accessHandlerHookInstalled),
			tostring(IABorrowAccess._siloStationAccessHookInstalled)))
		-- Show marked silos
		local marked = IABorrowAccess._missionAccessiblePlaceableIds or {}
		local count = 0
		for _ in pairs(marked) do count = count + 1 end
		print(string.format("  Mission-accessible silos: %d", count))
		for uid, _ in pairs(marked) do
			print(string.format("    %s", uid))
		end
	else
		print("  IABorrowAccess not available")
	end

	-- Handle mark/unmark/call subcommands
	if markOrUnmark ~= nil and idToken ~= nil then
		local cmd = string.lower(tostring(markOrUnmark))
		if cmd == "mark" or cmd == "unmark" or cmd == "call" then
			-- Find silo by uniqueId substring
			local target = nil
			for _, s in ipairs(silos) do
				local uid = tostring(s.uniqueId or "")
				if uid ~= "" and string.find(uid, tostring(idToken), 1, true) ~= nil then
					target = s
					break
				end
			end
			if target == nil then
				print(string.format("[iaSiloHookTest] No silo matching '%s' found. Available:", tostring(idToken)))
				for _, s in ipairs(silos) do
					print(string.format("  id=%s ownerFarm=%d foreign=%s",
						tostring(s.uniqueId or "?"), s.ownerFarmId or -1,
						tostring(s.spec_silo and s.spec_silo.foreignSilo)))
				end
				return
			end

			if cmd == "mark" then
				IABorrowAccess.markMissionSilo(target.uniqueId)
				print(string.format("[iaSiloHookTest] MARKED silo %s as mission-accessible", tostring(target.uniqueId)))
			elseif cmd == "unmark" then
				IABorrowAccess.unmarkMissionSilo(target.uniqueId)
				print(string.format("[iaSiloHookTest] UNMARKED silo %s", tostring(target.uniqueId)))
			elseif cmd == "call" then
				-- Directly call getIsFillAllowedFromFarm to verify hook works
				local ss = target.spec_silo
				if ss ~= nil and ss.unloadingStation ~= nil then
					local us = ss.unloadingStation
					local ok, result = IAsafeCall("IANeighbours.testSiloHooks.getIsFillAllowedFromFarm",
						us.getIsFillAllowedFromFarm, us, 1)
					print(string.format("[iaSiloHookTest] getIsFillAllowedFromFarm(farmId=1) -> ok=%s result=%s",
						tostring(ok), tostring(result)))
					-- Also test the loading station side
					if ss.loadingStation ~= nil then
						local ls = ss.loadingStation
						local ok2, result2 = IAsafeCall("IANeighbours.testSiloHooks.getIsFillAllowedToFarm",
							ls.getIsFillAllowedToFarm, ls, 1)
						print(string.format("[iaSiloHookTest] getIsFillAllowedToFarm(farmId=1) -> ok=%s result=%s",
							tostring(ok2), tostring(result2)))
					end
				else
					print("[iaSiloHookTest] Silo has no unloadingStation")
				end
			end
			return
		end
	end

	-- Default: list all farmer silos with their access state
	for i, s in ipairs(silos) do
		local ss = s.spec_silo
		local uid = tostring(s.uniqueId or "?")
		local marked = IABorrowAccess ~= nil and IABorrowAccess._missionAccessiblePlaceableIds[uid] == true

		-- Dump raw storage structure for debugging
		local fillSum = 0
		local storageDetails = ""
		if ss ~= nil and ss.storages ~= nil then
			for si, storage in ipairs(ss.storages) do
				if storage ~= nil then
					-- Try getFillLevel with no args, with fillTypeIndex=0, and check for getFillLevels (plural)
					local fl0 = nil
					local flFunc = nil
					local flv = nil
					if type(storage.getFillLevel) == "function" then
						local ok1, r1 = IAsafeCall("IANeighbours.testSiloHooks.getFillLevel",
							storage.getFillLevel, storage)
						if ok1 then fl0 = r1 end
						local ok2, r2 = IAsafeCall("IANeighbours.testSiloHooks.getFillLevel",
							storage.getFillLevel, storage, 0)
						if ok2 then flv = r2 end
					end
					if storage.fillLevel ~= nil then
						flFunc = storage.fillLevel
					end
					-- Also try getFillLevels (plural) which returns a table
					local flsTable = {}
					if type(storage.getFillLevels) == "function" then
						local ok3, r3 = IAsafeCall("IANeighbours.testSiloHooks.getFillLevels",
							storage.getFillLevels, storage)
						if ok3 and type(r3) == "table" then
							for ftIdx, amt in pairs(r3) do
								flsTable[#flsTable+1] = string.format("%d=%dL", ftIdx, amt)
							end
						end
					end
					local flAny = fl0 or flv or flFunc or 0
					fillSum = fillSum + (flAny or 0)
					storageDetails = storageDetails .. string.format(" s[%d]=getFillLevel()=%s getFillLevel(0)=%s fillLevel=%s getFillLevels={%s}",
						si, tostring(fl0), tostring(flv), tostring(flFunc), table.concat(flsTable, ","))
				end
			end
		elseif ss == nil then
			storageDetails = " spec_silo=nil"
		else
			storageDetails = " storages=nil"
		end

		-- Test the actual hook inline
		local unloadResult = "n/a"
		if ss ~= nil and ss.unloadingStation ~= nil then
			local ok, r = IAsafeCall("IANeighbours.testSiloHooks.getIsFillAllowedFromFarm",
				ss.unloadingStation.getIsFillAllowedFromFarm, ss.unloadingStation, 1)
			unloadResult = ok and tostring(r) or ("err:" .. tostring(r))
		end
		local loadResult = "n/a"
		if ss ~= nil and ss.loadingStation ~= nil then
			local ok, r = IAsafeCall("IANeighbours.testSiloHooks.getIsFillAllowedToFarm",
				ss.loadingStation.getIsFillAllowedToFarm, ss.loadingStation, 1)
			loadResult = ok and tostring(r) or ("err:" .. tostring(r))
		end

		print(string.format("  [%d] uid=%s ownerFarm=%d foreign=%s missionMarked=%s unloadAllow=%s loadAllow=%s fill=%dL",
			i, uid, s.ownerFarmId or -1,
			tostring(ss ~= nil and ss.foreignSilo),
			tostring(marked), unloadResult, loadResult,
			fillSum))
	end

	print("Usage: iaSiloHookTest [mark|unmark|call] <uniqueId_substring>")
end

--- TEMP: iaHarvestTrack — show harvest tracking state for all active FoS delivery missions
function IANeighbours:consoleCommandIaHarvestTrack()
	if g_missionManager == nil or g_missionManager.missions == nil then
		print("[iaHarvestTrack] No mission manager")
		return
	end
	local found = 0
	for _, m in ipairs(g_missionManager.missions) do
		if m ~= nil and m.iaFieldsOfStoriesMission == true and m.getMissionTypeName ~= nil then
			local okName, typeName = IAsafeCall("IANeighbours.isFieldOutcomeMission", m.getMissionTypeName, m)
			if okName and typeName == "iaFieldOutcomeMission" and m.status ~= MissionStatus.FINISHED then
				local jt = IAFieldwork.normalizeFieldworkJobType(tostring(m.iaFoSFieldworkJob or ""))
				if IAFieldwork.isDeliveryRequiredJobType(jt) then
					found = found + 1
					local harvested = m.iaFoSFieldHarvestedLiters or 0
					local received = m.iaFoSReceivedLiters or 0
					local target = harvested * 0.99
					local deliveryPct = target > 0 and math.min(1, received / target) * 100 or 0
					local probesDone = m.iaProbeEvalAllFinished == true
					print(string.format("[iaHarvestTrack] Mission farmlandId=%s job=%s probesDone=%s harvested=%.0fL received=%.0fL target=%.0fL (%.0f%%) deliveryComplete=%s nid=%s ftIdx=%s poolTotal=%s",
						tostring(m.iaFieldFarmlandId),
						tostring(m.iaFoSFieldworkJob),
						tostring(probesDone),
						harvested, received, target, deliveryPct,
						tostring(m:iaIsDeliveryComplete()),
						tostring(m.iaFoSNeighbourId),
						tostring(m.iaFoSFieldHarvestFillTypeIndex or m:iaGetMissionFillTypeIndex()),
						tostring(IAFieldOutcomeMission._getPoolTotal(m.iaFoSNeighbourId, m.iaFoSFieldHarvestFillTypeIndex or m:iaGetMissionFillTypeIndex()))))
				end
			end
		end
	end
	if found == 0 then
		print("[iaHarvestTrack] No active FoS delivery missions found")
		return
	end
	-- Dump silo storage for each unique neighbour among the found missions
	local dumpedNeighbourIds = {}
	for _, m in ipairs(g_missionManager.missions) do
		if m ~= nil and m.iaFieldsOfStoriesMission == true and m.getMissionTypeName ~= nil then
			local okName, typeName = IAsafeCall("IANeighbours.isFieldOutcomeMission", m.getMissionTypeName, m)
			if okName and typeName == "iaFieldOutcomeMission" and m.status ~= MissionStatus.FINISHED then
				local jt = IAFieldwork.normalizeFieldworkJobType(tostring(m.iaFoSFieldworkJob or ""))
				if IAFieldwork.isDeliveryRequiredJobType(jt) then
					local nid = tonumber(m.iaFoSNeighbourId)
					if nid ~= nil and not dumpedNeighbourIds[nid] then
						dumpedNeighbourIds[nid] = true
						local neighbour = IANeighbours.neighbours[nid]
						if neighbour == nil or tonumber(neighbour.id) ~= nid then
							for _, n in pairs(IANeighbours.neighbours) do
								if n ~= nil and tonumber(n.id) == nid then
									neighbour = n
									break
								end
							end
						end
						local silo = neighbour ~= nil and neighbour:getFirstPlaceable() or nil
						if silo ~= nil and silo.spec_silo ~= nil and silo.spec_silo.storages ~= nil then
							local missionFtIdx = m.iaFoSFieldHarvestFillTypeIndex or m:iaGetMissionFillTypeIndex()
							local windrowFtIdx = m.iaFoSGrassWindrowFillType
							print(string.format("[iaHarvestTrack] Silo nid=%s uid=%s missionFtIdx=%s windrowFtIdx=%s",
								tostring(nid), tostring(silo.uniqueId),
								tostring(missionFtIdx), tostring(windrowFtIdx)))
							for si, storage in ipairs(silo.spec_silo.storages) do
								if storage ~= nil then
									local fls = {}
									if storage.fillLevels ~= nil then
										for ft, lvl in pairs(storage.fillLevels) do
											if lvl > 0 then
												fls[#fls+1] = string.format("%d=%dL", ft, lvl)
											end
										end
									end
									print(string.format("[iaHarvestTrack]   storage[%d] fillLevels: {%s}", si, table.concat(fls, ", ")))
								end
							end
							-- unloadingStation getFillLevel for both ftIdx values
							if silo.spec_silo.unloadingStation ~= nil and type(silo.spec_silo.unloadingStation.getFillLevel) == "function" then
								local us = silo.spec_silo.unloadingStation
								local flMission = select(2, IAsafeCall("IANeighbours.testHarvestTrack.getFillLevel",
									us.getFillLevel, us, missionFtIdx, 1))
								local flWindrow = windrowFtIdx ~= nil and select(2,
									IAsafeCall("IANeighbours.testHarvestTrack.getFillLevel",
										us.getFillLevel, us, windrowFtIdx, 1)) or nil
								print(string.format("[iaHarvestTrack]   unloadSt.getFillLevel(ftIdx=%s)=%s  getFillLevel(ftIdx=%s)=%s",
									tostring(missionFtIdx), tostring(flMission),
									tostring(windrowFtIdx), tostring(flWindrow)))
							end
						else
							print(string.format("[iaHarvestTrack] Silo nid=%s: nil or no storages (silo=%s)",
								tostring(nid), tostring(silo ~= nil and "found" or "not found")))
						end
					end
				end
			end
		end
	end
end

--- TEMP helper for the pipe console commands: resolve a world reference position
-- (current vehicle root if seated, otherwise the player position).
-- @return number|nil x, number|nil y, number|nil z
function IANeighbours:resolvePlayerRefPosition()
	if g_localPlayer == nil then
		return nil, nil, nil
	end
	local v = g_localPlayer.getCurrentVehicle and g_localPlayer:getCurrentVehicle()
	if v ~= nil and v.rootNode ~= nil then
		return getWorldTranslation(v.rootNode)
	end
	if g_localPlayer.getPosition ~= nil then
		return g_localPlayer:getPosition()
	end
	return nil, nil, nil
end

--- Helper: print lowered/fold/attacher-joint state for one IANeighbourVehicle.
function IANeighbours:_iaPrintVehicleLiftState(iaVeh)
	local gv = iaVeh.vehicle
	local name = (iaVeh.vehicleName or iaVeh.xmlFilename or iaVeh.name or "?")
	local lowered = "N/A"
	if gv ~= nil and type(gv.getIsLowered) == "function" then
		lowered = tostring(gv:getIsLowered())
	end
	local foldStr = "N/A"
	if gv ~= nil and type(gv.getFoldAnimTime) == "function" then
		foldStr = string.format("%.3f", gv:getFoldAnimTime())
	elseif gv ~= nil and gv.spec_foldable ~= nil and gv.spec_foldable.foldDirection ~= nil then
		foldStr = "dir=" .. tostring(gv.spec_foldable.foldDirection)
	end
	local attachedTo = "none"
	if gv ~= nil and type(gv.getAttacherVehicle) == "function" then
		local att = gv:getAttacherVehicle()
		if type(att) == "table" then
			attachedTo = (att.getName and att:getName()) or tostring(att)
		end
	end
	local jointState = "N/A"
	if gv ~= nil and type(gv.getAttacherVehicle) == "function" then
		local att = gv:getAttacherVehicle()
		if type(att) == "table" and att.spec_attacherJoints ~= nil and att.spec_attacherJoints.attacherJoints ~= nil then
			local parts = {}
			for _, joint in pairs(att.spec_attacherJoints.attacherJoints) do
				if joint ~= nil and joint.allowsLowering == true then
					table.insert(parts, string.format("j%d:ma=%.2f,ua=%.2f,la=%.2f,mv=%s,im=%s",
						joint.attacherJointIndex or joint.index or "?",
						joint.moveAlpha or -1,
						joint.upperAlpha or -1,
						joint.lowerAlpha or -1,
						tostring(joint.moveDown),
						tostring(joint.isMoving)))
				end
			end
			jointState = #parts > 0 and table.concat(parts, " ") or "none"
		end
	end
	print(string.format("  %s uid=%s getIsLowered=%s fold=%s attachedTo=%s joints=[%s]",
		tostring(name), tostring(iaVeh.uniqueId), lowered, foldStr, attachedTo, jointState))
end

--- iaLiftState: print lowered/fold state of neighbour attachments (or nearest implement if no neighbour given).
function IANeighbours:consoleCommandIaLiftState(neighbourToken)
	local n = self:resolveNeighbourForConsoleToken(neighbourToken)
	if n ~= nil then
		print("[iaLiftState] Neighbour: " .. tostring(n.name))
		for _, iv in pairs(n.vehicles) do
			self:_iaPrintVehicleLiftState(iv)
		end
		return
	end
	-- Fall back to nearest implement to player
	local px, py, pz = self:resolvePlayerRefPosition()
	if px == nil then print("[iaLiftState] no player position") return end
	local bestD, bestVeh = nil, nil
	for _, neigh in pairs(self.neighbours) do
		for _, iv in pairs(neigh.vehicles) do
			local gv = iv.vehicle
			if gv ~= nil and gv.rootNode ~= nil then
				local vx, _, vz = getWorldTranslation(gv.rootNode)
				local d = (vx-px)*(vx-px) + (vz-pz)*(vz-pz)
				if bestD == nil or d < bestD then bestD, bestVeh = d, iv end
			end
		end
	end
	if bestVeh == nil then print("[iaLiftState] no vehicles found") return end
	self:_iaPrintVehicleLiftState(bestVeh)
end

--- iaLift: force-lift nearest implement or a specific neighbour's attachments.
function IANeighbours:consoleCommandIaLift(neighbourToken)
	local n = self:resolveNeighbourForConsoleToken(neighbourToken)
	if n ~= nil then
		for _, iv in pairs(n.vehicles) do
			print("[iaLift] Lifting: " .. tostring(iv.vehicleName or iv.xmlFilename or "?"))
			self:_iaPrintVehicleLiftState(iv)
			iv:tryLift("console")
			self:_iaPrintVehicleLiftState(iv)
		end
		return
	end
	-- Fall back to nearest implement to player
	local px, py, pz = self:resolvePlayerRefPosition()
	if px == nil then print("[iaLift] no player position") return end
	local bestD, bestVeh = nil, nil
	for _, neigh in pairs(self.neighbours) do
		for _, iv in pairs(neigh.vehicles) do
			local gv = iv.vehicle
			if gv ~= nil and gv.rootNode ~= nil then
				local vx, _, vz = getWorldTranslation(gv.rootNode)
				local d = (vx-px)*(vx-px) + (vz-pz)*(vz-pz)
				if bestD == nil or d < bestD then bestD, bestVeh = d, iv end
			end
		end
	end
	if bestVeh == nil then print("[iaLift] no vehicles found") return end
	print("[iaLift] Lifting nearest: " .. tostring(bestVeh.vehicleName or bestVeh.xmlFilename or "?"))
	self:_iaPrintVehicleLiftState(bestVeh)
	bestVeh:tryLift("console")
	self:_iaPrintVehicleLiftState(bestVeh)
end

--- iaDumpJoints: dump every field of every attacher joint on neighbour 1's tractor.
function IANeighbours:consoleCommandIaDumpJoints()
	local n = self.neighbours[1]
	if n == nil then print("[iaDumpJoints] no neighbour 1") return end
	for _, iv in pairs(n.vehicles) do
		local gv = iv.vehicle
		if gv ~= nil and gv.spec_attacherJoints ~= nil and gv.spec_attacherJoints.attacherJoints ~= nil then
			print("[iaDumpJoints] Tractor: " .. tostring(iv.vehicleName or iv.xmlFilename or "?"))
			for idx, joint in pairs(gv.spec_attacherJoints.attacherJoints) do
				print("  Joint #" .. tostring(idx) .. ":")
				for k, v in pairs(joint) do
					print("    " .. tostring(k) .. " = " .. tostring(v) .. " (type=" .. type(v) .. ")")
				end
			end
		end
	end
end

--- Developer console: iaDumpSeedCalendar
-- Dumps the current month/period/growthMode and the planting calendar
-- (growthDataSeasonal.periods[].plantingAllowed) for all fruit types.
-- Optional argument: a (case-insensitive, partial-match) fruit name filter.
function IANeighbours:consoleCommandIaDumpSeedCalendar(fruitNameFilter)
	local month = getEnvironmentMonth1to12()
	local period = getEnvironmentCurrentPeriodOrNil()
	local growthMode = getMissionGrowthModeOrNil()

	print(string.format("[iaDumpSeedCalendar] === Planting Calendar ==="))
	print(string.format("[iaDumpSeedCalendar] Current month (1-12): %s", tostring(month)))
	print(string.format("[iaDumpSeedCalendar] Current period:        %s", tostring(period)))
	print(string.format("[iaDumpSeedCalendar] Growth mode:           %s", tostring(growthMode)))

	if g_fruitTypeManager == nil then
		print("[iaDumpSeedCalendar] g_fruitTypeManager is not available")
		return "g_fruitTypeManager not available"
	end

	local fruitTypes = g_fruitTypeManager:getFruitTypes()
	if fruitTypes == nil then
		print("[iaDumpSeedCalendar] no fruit types registered")
		return "no fruit types"
	end

	local filter = nil
	if fruitNameFilter ~= nil and fruitNameFilter ~= "" then
		filter = string.lower(tostring(fruitNameFilter))
	end

	-- Period index → month number mapping (12 periods = 12 months, 1-based)
	-- Period 1 = month 1 = early spring, etc.
	local maxPeriods = 12
	local fruitCount = 0

	for _, fruitType in ipairs(fruitTypes) do
		local fruitName = fruitType.name or "?"
		if filter == nil or string.find(string.lower(tostring(fruitName)), filter, 1, true) ~= nil then
			fruitCount = fruitCount + 1
			local parts = {}

			-- Try the preferred engine API first (respects growthMode)
			local hasEngineApi = (fruitType.getIsPlantingAllowedInPeriod ~= nil and growthMode ~= nil)

			for p = 1, maxPeriods do
				local allowed = nil
				if hasEngineApi then
					local ok, r = IAsafeCall("IANeighbours.isFruitTypePlantingAllowed", function()
						return fruitType:getIsPlantingAllowedInPeriod(growthMode, p)
					end)
					if ok and type(r) == "boolean" then
						allowed = r
					else
						local ok2, r2 = IAsafeCall("IANeighbours.isFruitTypePlantingAllowed", function()
							return fruitType:getIsPlantingAllowedInPeriod(p, growthMode)
						end)
						if ok2 and type(r2) == "boolean" then
							allowed = r2
						end
					end
				end
				if allowed == nil then
					-- Fallback: growthDataSeasonal.periods[p].plantingAllowed
					local gd = fruitType.growthDataSeasonal
					if type(gd) == "table" then
						local periods = gd.periods
						if periods == nil and growthMode ~= nil then
							local sub = gd[growthMode]
							if type(sub) == "table" then
								periods = sub.periods
							end
						end
						if type(periods) == "table" then
							local row = periods[p]
							if type(row) == "table" and row.plantingAllowed ~= nil then
								if row.plantingAllowed == true or row.plantingAllowed == 1 then
									allowed = true
								elseif row.plantingAllowed == false or row.plantingAllowed == 0 then
									allowed = false
								end
							end
						end
					end
				end

				if allowed == true then
					table.insert(parts, tostring(p))
				end
			end

			local isCurrentPlantable = false
			if period ~= nil then
				local ok3, r3 = IAsafeCall("IANeighbours.isFruitTypePlantingAllowed", function()
					return iaIsFruitTypePlantingAllowedInPeriod(fruitType.index, period, growthMode)
				end)
				if ok3 then
					isCurrentPlantable = r3
				end
			end

			local marker = ""
			if isCurrentPlantable == true then
				marker = "  <-- PLANTABLE NOW"
			elseif isCurrentPlantable == false then
				marker = "  (not plantable now)"
			else
				marker = "  (no calendar data)"
			end

			local plantableMonths = #parts > 0 and table.concat(parts, ", ") or "none"
			print(string.format("[iaDumpSeedCalendar] %s (idx=%s): plantable months = [%s]%s",
				tostring(fruitName), tostring(fruitType.index), plantableMonths, marker))
		end
	end

	local summary = string.format("[iaDumpSeedCalendar] done: %d fruit type(s) listed, month=%s, period=%s",
		fruitCount, tostring(month), tostring(period))
	print(summary)
	return summary
end

--- Developer console: iaDumpGrowthStates
-- Dumps every fruit type and all of its growth state names, resolved via the
-- global getFruitTypeGrowthStateName(fruitTypeIndex, growthState) helper.
-- Optional argument: a (case-insensitive, partial-match) fruit name filter.
function IANeighbours:consoleCommandIaDumpGrowthStates(fruitNameFilter)
	if g_fruitTypeManager == nil then
		print("[iaDumpGrowthStates] g_fruitTypeManager is not available")
		return "g_fruitTypeManager is not available"
	end

	local fruitTypes = g_fruitTypeManager:getFruitTypes()
	if fruitTypes == nil then
		print("[iaDumpGrowthStates] no fruit types registered")
		return "no fruit types registered"
	end

	local filter = nil
	if fruitNameFilter ~= nil and fruitNameFilter ~= "" then
		filter = string.lower(tostring(fruitNameFilter))
	end

	local fruitCount = 0
	local stateCount = 0
	print("[iaDumpGrowthStates] dumping growth state names via getFruitTypeGrowthStateName" .. (filter ~= nil and (" (filter='" .. filter .. "')") or ""))

	for _, fruitType in ipairs(fruitTypes) do
		local fruitName = fruitType.name or "?"
		if filter == nil or string.find(string.lower(tostring(fruitName)), filter, 1, true) ~= nil then
			fruitCount = fruitCount + 1
			local maxState = 0
			if fruitType.growthStateToName ~= nil then
				for i, _ in ipairs(fruitType.growthStateToName) do
					if i > maxState then
						maxState = i
					end
				end
			end
			print(string.format("[iaDumpGrowthStates] fruit '%s' (index=%s, growthStates=%d)", tostring(fruitName), tostring(fruitType.index), maxState))
			for growthState = 1, maxState do
				local name = getFruitTypeGrowthStateName(fruitType.index, growthState)
				if name ~= nil then
					stateCount = stateCount + 1
					print(string.format("    [%d] %s", growthState, tostring(name)))
				end
			end
		end
	end

	local summary = string.format("[iaDumpGrowthStates] done: %d fruit type(s), %d growth state name(s)", fruitCount, stateCount)
	print(summary)
	return summary
end

--- Build a short label for map-wide vehicle presence debug markers.
function IANeighbours:buildVehiclePresenceDebugLabel(neighbour, ia)
	local parts = {}
	if neighbour ~= nil and neighbour.name ~= nil then
		table.insert(parts, tostring(neighbour.name))
	end
	if ia.type ~= nil and ia.type ~= "" then
		table.insert(parts, tostring(ia.type))
	end
	if ia.category ~= nil and ia.category ~= "" then
		table.insert(parts, "(" .. tostring(ia.category) .. ")")
	end
	if ia.uniqueId ~= nil then
		table.insert(parts, "uid=" .. tostring(ia.uniqueId))
	end
	local ps = ia.presenceState
	if ps ~= nil then
		table.insert(parts, tostring(ps.owner or "?") .. "/" .. tostring(ps.mode or "?"))
	end
	if ia.vehicleIsVisible ~= true then
		table.insert(parts, "engineHidden")
	end
	if ia.isBorrowedByPlayer == true then
		table.insert(parts, "borrowed")
	end
	if #parts == 0 then
		return "vehicle"
	end
	return table.concat(parts, " ")
end

--- Pick drawDebugPoint RGBA from desired presence / visibility (engineHidden = red).
function IANeighbours:vehiclePresenceDebugMarkerColor(ia)
	if ia == nil or ia.vehicleIsVisible ~= true then
		return 255, 40, 40, 200
	end
	local ps = ia.presenceState
	local owner = ps ~= nil and ps.owner or "none"
	if owner == "situation" then
		return 40, 255, 80, 200
	end
	if owner == "homebase" then
		return 80, 180, 255, 200
	end
	if owner == "borrowed" then
		return 220, 120, 255, 200
	end
	return 255, 220, 60, 200
end

--- Every frame: draw markers at actual game vehicle world positions (no range limit; ignores hide state).
function IANeighbours:drawVehiclePresenceDebugMarkers()
	if g_currentMission == nil then
		return
	end
	local neighbours = IANeighbours.neighbours
	if neighbours == nil then
		return
	end
	for _, neighbour in pairs(neighbours) do
		if neighbour ~= nil and not neighbour.isDeleted and neighbour.vehicles ~= nil then
			for _, ia in pairs(neighbour.vehicles) do
				if ia ~= nil then
					local x, y, z = nil, nil, nil
					local gv = ia.vehicle
					if gv ~= nil and gv.rootNode ~= nil and entityExists(gv.rootNode) then
						x, y, z = getWorldTranslation(gv.rootNode)
						ia.realPositionX = x
						ia.realPositionY = y
						ia.realPositionZ = z
					elseif ia.realPositionX ~= nil and ia.realPositionZ ~= nil then
						x, y, z = ia.realPositionX, ia.realPositionY, ia.realPositionZ
					end
					if x ~= nil and y ~= nil and z ~= nil then
						local r, g, b, a = IANeighbours:vehiclePresenceDebugMarkerColor(ia)
						drawDebugPoint(x, y, z, r, g, b, a, false)
						if Utils.renderTextAtWorldPosition and getCorrectTextSize then
							local label = IANeighbours:buildVehiclePresenceDebugLabel(neighbour, ia)
							Utils.renderTextAtWorldPosition(x, y + 0.5, z, label, getCorrectTextSize(0.011), 0)
						end
					end
				end
			end
		end
	end
end

--- Draw one fieldwork border debug point: tier = pillar height (1–4 dots); labels use text size not color.
function IANeighbours:drawFieldworkBorderDebugPoint(x, z, label, tier, sitTag)
	if x == nil or z == nil then
		return
	end
	local y = 0
	if g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
		y = getTerrainHeightAtWorldPos(g_terrainNode, x, 0, z) + 0.25
	end
	local t = math.max(1, math.min(4, math.floor(tonumber(tier) or 1)))
	local step = 0.4
	for i = 0, t - 1 do
		drawDebugPoint(x, y + i * step, z, 50, 50, 50, 100, false)
	end
	if Utils.renderTextAtWorldPosition and getCorrectTextSize and label ~= nil and label ~= "" then
		local textSize = 0.008
		if t >= 4 then
			textSize = 0.016
		elseif t >= 3 then
			textSize = 0.013
		elseif t >= 2 then
			textSize = 0.011
		end
		local prefix = sitTag ~= nil and (tostring(sitTag) .. " ") or ""
		Utils.renderTextAtWorldPosition(x, y + t * step + 0.15, z, prefix .. tostring(label), getCorrectTextSize(textSize), 0)
	end
end

--- Draw a debug line between two XZ points (same neutral color as points).
function IANeighbours:drawFieldworkBorderDebugSegment(x1, z1, x2, z2, yBase)
	if drawDebugLine == nil or x1 == nil or z1 == nil or x2 == nil or z2 == nil then
		return
	end
	local y1, y2 = yBase or 0, yBase or 0
	if g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
		y1 = getTerrainHeightAtWorldPos(g_terrainNode, x1, 0, z1) + 0.35
		y2 = getTerrainHeightAtWorldPos(g_terrainNode, x2, 0, z2) + 0.35
	end
	drawDebugLine(x1, y1, z1, 50, 50, 50, x2, y2, z2, 50, 50, 50)
end

--- Every frame: field polygon + longest-edge spawn geometry for all active fieldwork situations (no draw range limit).
function IANeighbours:drawFieldworkBorderDebugMarkers()
	if g_currentMission == nil or type(IAHelper_collectFieldBorderSpawnDebugPoints) ~= "function" then
		return
	end
	local situations = self:getAllActiveSituations()
	for _, situation in ipairs(situations) do
		if situation ~= nil and situation.jobType ~= nil and situation.farmland ~= nil and situation.farmland.field ~= nil then
			local field = situation.farmland.field
			local combined = 0
			if type(situation.iaResolveCombinedFieldworkWidth) == "function" then
				combined = situation:iaResolveCombinedFieldworkWidth()
			end
			local sitTag = tostring(situation.id or situation.farmlandId or "?")
			local points = IAHelper_collectFieldBorderSpawnDebugPoints(field, combined, nil)
			for _, p in ipairs(points) do
				if p.segment == true then
					IANeighbours:drawFieldworkBorderDebugSegment(p.x1, p.z1, p.x2, p.z2, nil)
				elseif p.x ~= nil and p.z ~= nil then
					IANeighbours:drawFieldworkBorderDebugPoint(p.x, p.z, p.label, p.tier, sitTag)
				end
			end
			if situation.positionX ~= nil and situation.positionZ ~= nil then
				IANeighbours:drawFieldworkBorderDebugPoint(situation.positionX, situation.positionZ, "[SIT] stored pose", 3, sitTag)
				if situation.rotation ~= nil and MathUtil ~= nil and type(MathUtil.getDirectionFromYRotation) == "function" then
					local fwdX, fwdZ = MathUtil.getDirectionFromYRotation(situation.rotation)
					local tx, tz = situation.positionX + fwdX * 4, situation.positionZ + fwdZ * 4
					IANeighbours:drawFieldworkBorderDebugPoint(tx, tz, "[SIT-YAW] heading", 2, sitTag)
					IANeighbours:drawFieldworkBorderDebugSegment(situation.positionX, situation.positionZ, tx, tz, nil)
				end
			end
		end
	end
end

--- Performance debugging: iaPerfToggleNeighbours
function IANeighbours:consoleCommandIaPerfToggleNeighbours()
	IANeighbours.skipNeighbourUpdate = not IANeighbours.skipNeighbourUpdate
	print("[iaPerf] skipNeighbourUpdate = " .. tostring(IANeighbours.skipNeighbourUpdate))
end

--- Performance debugging: iaPerfToggleDebugDrawing
function IANeighbours:consoleCommandIaPerfToggleDebugDrawing()
	IANeighbours.skipDebugDrawing = not IANeighbours.skipDebugDrawing
	print("[iaPerf] skipDebugDrawing = " .. tostring(IANeighbours.skipDebugDrawing))
end

--- Performance debugging: iaPerfToggleBorrowUpdate
function IANeighbours:consoleCommandIaPerfToggleBorrowUpdate()
	IANeighbours.skipBorrowUpdate = not IANeighbours.skipBorrowUpdate
	print("[iaPerf] skipBorrowUpdate = " .. tostring(IANeighbours.skipBorrowUpdate))
end

--- Performance debugging: iaPerfStatus — print all toggle states
function IANeighbours:consoleCommandIaPerfStatus()
	print("=== [iaPerf] Performance Debug State ===")
	print("  debugPerformance       = " .. tostring(IANeighbours.debugPerformance))
	print("  frameTimeLogThresholdMs = " .. tostring(IANeighbours.frameTimeLogThresholdMs))
	print("  skipNeighbourUpdate     = " .. tostring(IANeighbours.skipNeighbourUpdate))
	print("  skipDebugDrawing        = " .. tostring(IANeighbours.skipDebugDrawing))
	print("  skipBorrowUpdate        = " .. tostring(IANeighbours.skipBorrowUpdate))
	print("=======================================")
end

function IANeighbours:installPerformanceInstrumentation()
	if self._mainFunctionsProfiled or IAHelper_profileWrap == nil then
		return self._mainFunctionsProfiled == true
	end
	self._mainFunctionsProfiled = true
	self.updateFarmlands = IAHelper_profileWrap("IANeighbours:updateFarmlands", self.updateFarmlands)
	if IANeighbour ~= nil then
		IANeighbour.update = IAHelper_profileWrap("IANeighbour:update", IANeighbour.update)
	end
	if IASituation ~= nil then
		IASituation.update = IAHelper_profileWrap("IASituation:update", IASituation.update)
	end
	if IAConversation ~= nil then
		IAConversation.update = IAHelper_profileWrap("IAConversation:update", IAConversation.update)
	end
	if IAFieldOutcomeMission ~= nil then
		IAFieldOutcomeMission.update = IAHelper_profileWrap("IAFieldOutcomeMission:update", IAFieldOutcomeMission.update)
	end
	if IAGameLoopHelper ~= nil then
		IAGameLoopHelper.selectNewSituation = IAHelper_profileWrap(
			"IAGameLoopHelper:selectNewSituation", IAGameLoopHelper.selectNewSituation)
		IAGameLoopHelper.generateNewSituation = IAHelper_profileWrap(
			"IAGameLoopHelper:generateNewSituation", IAGameLoopHelper.generateNewSituation)
		IAGameLoopHelper.selectRandomPlaceForSituation = IAHelper_profileWrap(
			"IAGameLoopHelper:selectRandomPlaceForSituation", IAGameLoopHelper.selectRandomPlaceForSituation)
		IAGameLoopHelper.rebuildDailySituationSchedule = IAHelper_profileWrap(
			"IAGameLoopHelper:rebuildDailySituationSchedule", IAGameLoopHelper.rebuildDailySituationSchedule)
		IAGameLoopHelper.collectOpenFieldworkCandidates = IAHelper_profileWrap(
			"IAGameLoopHelper:collectOpenFieldworkCandidates", IAGameLoopHelper.collectOpenFieldworkCandidates)
		IAGameLoopHelper.validateScheduleEntry = IAHelper_profileWrap(
			"IAGameLoopHelper:validateScheduleEntry", IAGameLoopHelper.validateScheduleEntry)
	end
	return true
end

--- Performance debugging: iaPerfEnableAll [thresholdMs] — enable labeled profiling.
function IANeighbours:consoleCommandIaPerfEnableAll(thresholdMs)
	local threshold = tonumber(thresholdMs)
	if threshold ~= nil then
		IANeighbours.frameTimeLogThresholdMs = math.max(0, threshold)
	elseif tonumber(IANeighbours.frameTimeLogThresholdMs) == nil then
		IANeighbours.frameTimeLogThresholdMs = 2
	end
	IANeighbours.debugPerformance = true
	IANeighbours:installPerformanceInstrumentation()
	print("[iaPerf] debugPerformance = true, frameTimeLogThresholdMs = "
		.. tostring(IANeighbours.frameTimeLogThresholdMs) .. " (logged only above threshold)")
end

--- Performance debugging: iaPerfDisableAll — disable profiling and reset all skip guards
function IANeighbours:consoleCommandIaPerfDisableAll()
	IANeighbours.debugPerformance = false
	IANeighbours.frameTimeLogThresholdMs = 2
	IANeighbours.skipNeighbourUpdate = false
	IANeighbours.skipDebugDrawing = false
	IANeighbours.skipBorrowUpdate = false
	print("[iaPerf] All performance debugging reset: profiling OFF, all skip guards cleared")
end

--- Developer console: iaForceSituation [index|id|name]; [situationId]
function IANeighbours:consoleCommandIaForceSituation(neighbourToken, situationToken)
	if self.BlockMod == true or self.removeModRequested == true then
		print("[iaForceSituation] Mod inactive (multiplayer or removed).")
		return
	end
	local function trimToken(v)
		if v == nil then
			return nil
		end
		local s = tostring(v):match("^%s*(.-)%s*$") or ""
		if s == "" then
			return nil
		end
		return s
	end
	neighbourToken = trimToken(neighbourToken)
	situationToken = trimToken(situationToken)
	if neighbourToken == nil or situationToken == nil then
		print("[iaForceSituation] Usage: iaForceSituation <1-based index | characterId | name> <situationId>  (two separate args)")
		local list = self.neighbours or {}
		for i = 1, #list do
			local n = list[i]
			if n ~= nil then
				print(string.format("  [%d] id=%s name=%s", i, tostring(n.id), tostring(n.name)))
			end
		end
		return
	end
	local neighbour = self:resolveNeighbourForConsoleToken(neighbourToken)
	if neighbour == nil then
		print("[iaForceSituation] No neighbour matches: " .. tostring(neighbourToken))
		return
	end
	local ok, err = neighbour:forceNewSituation(situationToken)
	if ok then
		print("[iaForceSituation] OK: " .. tostring(neighbour.name) .. " -> situation " .. tostring(neighbour.activeSituationId))
	else
		print("[iaForceSituation] Failed for " .. tostring(neighbour.name) .. " (situation " .. tostring(situationToken) .. "): " .. tostring(err))
	end
end

--- Developer console: iaForceFieldwork [index|id|name]
function IANeighbours:consoleCommandIaForceFieldwork(argStr)
	if self.BlockMod == true or self.removeModRequested == true then
		print("[iaForceFieldwork] Mod inactive (multiplayer or removed).")
		return
	end
	local token
	if type(argStr) == "string" then
		token = argStr:match("^%s*(.-)%s*$") or ""
	else
		token = tostring(argStr or ""):match("^%s*(.-)%s*$") or ""
	end
	if token == "" then
		print("[iaForceFieldwork] Usage: iaForceFieldwork <1-based index | characterId | name>")
		local list = self.neighbours or {}
		for i = 1, #list do
			local n = list[i]
			if n ~= nil then
				print(string.format("  [%d] id=%s name=%s", i, tostring(n.id), tostring(n.name)))
			end
		end
		return
	end
	local neighbour = self:resolveNeighbourForConsoleToken(token)
	if neighbour == nil then
		print("[iaForceFieldwork] No neighbour matches: " .. token)
		return
	end
	local ok, err = neighbour:forceNewFieldworkSituation()
	if ok then
		print("[iaForceFieldwork] OK: " .. tostring(neighbour.name) .. " -> situation " .. tostring(neighbour.activeSituationId))
	else
		print("[iaForceFieldwork] Failed for " .. tostring(neighbour.name) .. ": " .. tostring(err))
	end
end

--- Rebuild a neighbour's daily fieldwork schedule (regenerates contract offers immediately).
function IANeighbours:consoleCommandIaRebuildSchedule(argStr)
	if self.BlockMod == true or self.removeModRequested == true then
		print("[iaRebuildSchedule] Mod inactive.")
		return
	end
	local token
	if type(argStr) == "string" then
		token = argStr:match("^%s*(.-)%s*$") or ""
	else
		token = tostring(argStr or ""):match("^%s*(.-)%s*$") or ""
	end
	if token == "" then
		print("[iaRebuildSchedule] Usage: iaRebuildSchedule <1-based index | characterId | name>")
		local list = self.neighbours or {}
		for i = 1, #list do
			local n = list[i]
			if n ~= nil then
				print(string.format("  [%d] id=%s name=%s", i, tostring(n.id), tostring(n.name)))
			end
		end
		return
	end
	local neighbour = self:resolveNeighbourForConsoleToken(token)
	if neighbour == nil then
		print("[iaRebuildSchedule] No neighbour matches: " .. token)
		return
	end
	if self.gameLoopHelper == nil or self.gameLoopHelper.rebuildDailySituationSchedule == nil then
		print("[iaRebuildSchedule] gameLoopHelper not available")
		return
	end
	self.gameLoopHelper:rebuildDailySituationSchedule(neighbour)
	local tasks = neighbour.situationScheduleTasks or {}
	local contractCount = 0
	for _, row in ipairs(tasks) do
		if row ~= nil and row.contractEnabled == true then
			contractCount = contractCount + 1
		end
	end
	print(string.format("[iaRebuildSchedule] Done: %s -> %d tasks, %d contract offers",
		tostring(neighbour.name), #tasks, contractCount))
end
]=====]

--- Best-effort cleanup: each neighbour's :delete() (situations, vehicles, NPCs, hotspots), then clear mod runtime tables.
function IANeighbours:performRemoveModCleanup()
	-- Never leave a waiting tone / calling UI behind when the mod is removed mid-call.
	IAsafeCall("IANeighbours.delete", function()
		IANeighbours.cancelOutgoingQuestCompletionCall(IANeighbours.OutgoingCallEndReason.MOD_REMOVED)
	end)
	IAsafeCall("IANeighbours.delete",
		function() IANeighbours.stopOutgoingCallWaitingSound(IANeighbours.OutgoingCallEndReason.MOD_REMOVED) end)
	IAsafeCall("IANeighbours.delete", function() IANeighbours:clearAllDebugPoints() end)
	self.mapInitPlaceMarkersVisible = false

	local nbs = self.neighbours or {}
	local copy = {}
	for i = 1, #nbs do
		copy[#copy + 1] = nbs[i]
	end
	self.neighbours = {}
	for _, neighbour in ipairs(copy) do
		if neighbour ~= nil and neighbour.delete ~= nil then
			IAsafeCall("IANeighbours.deleteNeighbour", function() neighbour:delete() end)
		end
	end

	self.activeDialog = nil
	self.activeDialogText = ""
	self.situationConfigs = {}
	self.vehicleIdMapping = {}
	self.placeableIdMapping = {}
	IANeighbours.clearPlayerStyleTemplates()
	-- Clean up orphaned farm 99 vehicles that are no longer tracked by any neighbour
	if self.xmlHelper ~= nil and self.xmlHelper.removeOrphanedFarm99Vehicles ~= nil then
		self.xmlHelper:removeOrphanedFarm99Vehicles()
	end
end

--- Remove one neighbour from the list and run full :delete() (same teardown as remove-mod per character).
function IANeighbours:deleteNeighbour(neighbour)
	if neighbour == nil then
		return
	end
	for i = #self.neighbours, 1, -1 do
		if self.neighbours[i] == neighbour then
			table.remove(self.neighbours, i)
			break
		end
	end
	if neighbour.delete ~= nil then
		IAsafeCall("IANeighbours.deleteNeighbour", function() neighbour:delete() end)
	end
end

--[=====[
--- Ensure the Map Init dialog is loaded (for Shift+F3 when no map config).
-- @return boolean true if the dialog can be shown
function IANeighbours.ensureMapInitDialogLoaded()
	if g_gui == nil then
		return false
	end
	if g_gui.guis ~= nil and g_gui.guis["IAMapInitDialogGUI"] ~= nil then
		return true
	end
	local baseDir = IANeighbours.dir
	if baseDir == nil then
		return false
	end
	local path = baseDir .. "gui/IAMapInitDialogGUI.xml"
	local controller = IAMapInitDialogGUI.new(g_gui)
	g_gui:loadGui(path, "IAMapInitDialogGUI", controller, false)
	return g_gui.guis ~= nil and g_gui.guis["IAMapInitDialogGUI"] ~= nil
end

--- Ensure the first-run map places warning dialog is registered.
-- @return boolean true if the GUI is available to show
function IANeighbours.ensureMapPlacesGenDialogLoaded()
	if g_gui == nil then
		return false
	end
	if g_gui.guis ~= nil and g_gui.guis["IAMapPlacesGenDialogGUI"] ~= nil then
		return true
	end
	local baseDir = IANeighbours.dir
	if baseDir == nil then
		return false
	end
	local path = baseDir .. "gui/IAMapPlacesGenDialogGUI.xml"
	local controller = IAMapPlacesGenDialogGUI.new(g_gui)
	g_gui:loadGui(path, "IAMapPlacesGenDialogGUI", controller, false)
	return g_gui.guis ~= nil and g_gui.guis["IAMapPlacesGenDialogGUI"] ~= nil
end

--- First two dot-separated parts of requiredVoicePackVersion for UI (matches major.minor check; patch hidden).
function IANeighbours.requiredVoicePackVersionLabel()
	local full = IANeighbours.requiredVoicePackVersion or ""
	if full == nil or full == "" then
		return ""
	end
	local s = tostring(full):gsub("^%s+", ""):gsub("%s+$", "")
	local parts = {}
	for p in string.gmatch(s, "[^.]+") do
		parts[#parts + 1] = p
		if #parts >= 2 then
			break
		end
	end
	if #parts == 0 then
		return s
	end
	if #parts == 1 then
		return parts[1]
	end
	return parts[1] .. "." .. parts[2]
end

--- Ensure the first-load tutorial dialog is registered (shown when savegame isn't saved yet).
-- @return boolean true if the dialog can be shown
function IANeighbours.ensureFirstLoadTutorialDialogLoaded()
	if g_gui == nil then
		return false
	end
	if g_gui.guis ~= nil and g_gui.guis["IAMapFirstLoadTutorialDialogGUI"] ~= nil then
		return true
	end
	local baseDir = IANeighbours.dir
	if baseDir == nil then
		return false
	end
	local path = baseDir .. "gui/IAMapFirstLoadTutorialDialogGUI.xml"
	local controller = IAMapFirstLoadTutorialDialogGUI.new(g_gui)
	g_gui:loadGui(path, "IAMapFirstLoadTutorialDialogGUI", controller, false)
	return g_gui.guis ~= nil and g_gui.guis["IAMapFirstLoadTutorialDialogGUI"] ~= nil
end

--- Show intro/tutorial dialog once when `savegameDirectory` is nil.
function IANeighbours:maybeShowFirstLoadTutorialDialog()
	if self.firstLoadTutorialDialogShown == true then
		return false
	end
	if g_currentMission == nil or g_currentMission.missionInfo == nil then
		return false
	end
	if g_currentMission.missionInfo.savegameDirectory ~= nil then
		return false
	end
	if g_gui == nil then
		return false
	end
	if g_inGameMenu ~= nil and g_inGameMenu.isOpen == true then
		return false
	end

	if not self.ensureFirstLoadTutorialDialogLoaded() then
		return false
	end

	local dialog = g_gui:showDialog("IAMapFirstLoadTutorialDialogGUI")
	if dialog ~= nil then
		self.firstLoadTutorialDialogShown = true
		if dialog.target and dialog.target.setDialog then
			dialog.target:setDialog(dialog)
		end
		return true
	end
	return false
end

--- Register shared phone dialog (tutorial-style shell; reuse for any phone-related UI).
function IANeighbours.ensurePhoneDialogLoaded()
	if g_gui == nil then
		return false
	end
	if g_gui.guis ~= nil and g_gui.guis["IAPhoneDialogGUI"] ~= nil then
		return true
	end
	local baseDir = IANeighbours.dir
	if baseDir == nil then
		return false
	end

	local path = baseDir .. "gui/IAPhoneDialogGUI.xml"
	local controller = IAPhoneDialogGUI.new(g_gui)
	g_gui:loadGui(path, "IAPhoneDialogGUI", controller, false)
	return g_gui.guis ~= nil and g_gui.guis["IAPhoneDialogGUI"] ~= nil
end

function IANeighbours.stopIncomingCallRingSound()
	if IANeighbours._incomingCallRingSample ~= nil then
		delete(IANeighbours._incomingCallRingSample)
		IANeighbours._incomingCallRingSample = nil
	end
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
	IANeighbours._incomingPhonePayload = nil
	IANeighbours.pendingIncomingPhoneNeighbourId = nil
	IANeighbours._pendingIncomingPhoneStartedWallClockSec = nil
	IANeighbours.stopIncomingCallRingSound()
	if IANeighbours.debug and reason ~= nil then
		local missed = reason == IANeighbours.IncomingCallEndReason.MISSED_RING_FINISHED or reason == IANeighbours.IncomingCallEndReason.MISSED_TIMEOUT
		if missed then
			print("--- IANeighbours.clearPendingIncomingPhoneOffer() MISSED / not answered — reason=" .. tostring(reason))
		end
	end
	if IAPhoneDialogGUI ~= nil and type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
		IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
	end
end

--- While `_incomingPhonePayload` is set, enforce
--- `PENDING_INCOMING_PHONE_MAX_SEC`. `MISSED_RING_FINISHED` applies only if the
--- sample stops without deletion; looping rings normally end via timeout or
--- `clearPendingIncomingPhoneOffer`.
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

--- Active standalone phone conversation or phone GUI open (blocks stacking rings / duplicate opens). Pending audio-only incoming does not set this.
function IANeighbours.isIncomingPhoneSessionActive()
	if IANeighbours.activeStandalonePhoneConversation ~= nil then
		return true
	end
	if IANeighbours.incomingPhoneRingDialogOpen == true then
		return true
	end
	return false
end

--- Recomputes _activeConversationKind / _activeConversationNeighbourId (phone ring, phone talk, or in-world IAConversationDialog).
function IANeighbours.refreshActiveConversationState()
	IANeighbours._activeConversationKind = nil
	IANeighbours._activeConversationNeighbourId = nil
	if IANeighbours.incomingPhoneRingDialogOpen == true then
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
		print("--- IANeighbours.noteGlobalInboundPhoneCallOpened() - Set Cooldown to inbound call w=" .. tostring(w))
	end
	IANeighbours._globalInboundPhoneCooldownUntilWallClockSec = w + IANeighbours.GLOBAL_INBOUND_PHONE_COOLDOWN_SEC
end

function IANeighbours.onStandalonePhoneConversationClosed(conv)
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

--- @param table p { neighbourId, neighbourName?, conversation, isContractFieldMissionOffer? } — `conversation` must be a ready IAConversation (caller-built, e.g. via dynamicConversationData).
function IANeighbours.answerIncomingPhoneFromPayload(p)
	if p == nil or p.conversation == nil then
		if IANeighbours.debug then
			print("--- IANeighbours.answerIncomingPhoneFromPayload() - missing payload or conversation")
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
			print("--- IANeighbours.answerIncomingPhoneFromPayload() - neighbour not found id=" .. tostring(p.neighbourId))
		end
		return
	end
	if p.isContractFieldMissionOffer == true then
		neighbour.contractCallRingAnsweredToday = true
	end
	local conv = p.conversation
	conv.isStandalonePhoneCall = true
	if conv.mainMenuOptions == nil and neighbour.role ~= nil and neighbour.job ~= nil then
		conv.mainMenuOptions = IAConversation.buildMainMenuOptionsFromRoleAndJob(neighbour.role, neighbour.job)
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
--- @param table ringPayload { neighbourId, neighbourName?, conversation, isContractFieldMissionOffer?, skipGlobalInboundWallClock? }
--- @return boolean true if ring sound + payload were applied
function IANeighbours.tryShowIncomingPhoneRing(neighbour, ringPayload)
	if neighbour == nil or ringPayload == nil or ringPayload.conversation == nil then
		return false
	end
	local nid = ringPayload.neighbourId or neighbour.id
	if neighbour.id ~= nid then
		if IANeighbours.debug then
			print("--- IANeighbours.tryShowIncomingPhoneRing() - neighbourId mismatch")
		end
		return false
	end
	if IANeighbours._incomingPhonePayload ~= nil then
		if IANeighbours.debug then
			print("--- IANeighbours.tryShowIncomingPhoneRing() - blocked (incoming already pending or UI holds payload)")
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
	}
	IANeighbours._pendingIncomingPhoneStartedWallClockSec = IANeighbours._wallClockSec or 0
	IANeighbours.playIncomingCallRingSound()
	if not ringPayload.skipGlobalInboundWallClock then
		IANeighbours.noteGlobalInboundPhoneCallOpened()
	end
	IANeighbours.addIncomingPhoneIngameNotification(ringPayload.neighbourName or neighbour.name)
	if IATestRunner ~= nil and IATestRunner.onPhoneRingStart ~= nil then
		IATestRunner.onPhoneRingStart(neighbour)
	end
	return true
end

--- Console command: trigger the next incoming phone call immediately, bypassing all cooldowns,
--- time-of-day checks, per-day caps, and retry intervals. Clears any pending ring first.
--- @param argStr string|nil optional neighbour identifier (index|id|name); if omitted, picks the first farmer with contract rows.
function IANeighbours:consoleCommandIaTriggerNextCall(argStr)
	if self.BlockMod == true or self.removeModRequested == true then
		print("[iaTriggerNextCall] Mod inactive (multiplayer or removed).")
		return
	end

	-- Resolve the target neighbour (or pick the first eligible farmer).
	local target = nil
	local token = nil
	if type(argStr) == "string" then
		token = argStr:match("^%s*(.-)%s*$") or ""
	else
		token = tostring(argStr or ""):match("^%s*(.-)%s*$") or ""
	end
	if token ~= nil and token ~= "" then
		target = self:resolveNeighbourForConsoleToken(token)
		if target == nil then
			print("[iaTriggerNextCall] No neighbour matches: " .. token)
			return
		end
	else
		-- No argument: pick the first farmer neighbour with contract-enabled tasks.
		local nbs = self.neighbours or {}
		for i = 1, #nbs do
			local n = nbs[i]
			if n ~= nil and n.initialized and n.job == "Farmer" and n.role == "Neighbour" then
				local tasks = n.situationScheduleTasks
				if tasks ~= nil then
					for _, row in ipairs(tasks) do
						if row ~= nil and row.contractEnabled == true then
							target = n
							break
						end
					end
				end
			end
			if target ~= nil then
				break
			end
		end
		if target == nil then
			print("[iaTriggerNextCall] No farmer neighbour with contract-enabled tasks found. " ..
				"Provide a neighbour argument (iaTriggerNextCall <index|id|name>) to target a specific neighbour.")
			return
		end
	end

	-- Bypass checks.
	if target.job ~= "Farmer" or target.role ~= "Neighbour" then
		print("[iaTriggerNextCall] Neighbour " .. tostring(target.name) .. " is not a Farmer/Neighbour (job=" .. tostring(target.job) .. " role=" .. tostring(target.role) .. ").")
		return
	end

	-- Clear any currently pending phone ring so it doesn't block the forced one.
	if IANeighbours._incomingPhonePayload ~= nil then
		print("[iaTriggerNextCall] Clearing existing pending phone payload before forcing new call.")
		IANeighbours.clearPendingIncomingPhoneOffer(IANeighbours.IncomingCallEndReason.DECLINED)
	end

	-- Reset the global inbound phone cooldown.
	IANeighbours._globalInboundPhoneCooldownUntilWallClockSec = 0

	-- Reset per-neighbour daily state so onContractCallTimeTriggered isn't blocked by already-answered / ring-limit checks.
	target.contractCallRingAnsweredToday = false
	target.contractCallRingOpensCount = 0
	target.contractCallLastRingScheduleKey = nil
	target.contractCallLastRingTotalMinutes = nil
	target.contractCallTriggerFiredForScheduleKey = nil

	if IANeighbours.debug then
		print("[iaTriggerNextCall] Forcing call from neighbour " .. tostring(target.name) .. " (id=" .. tostring(target.id) .. ")")
	end

	local showed = target:onContractCallTimeTriggered()
	if showed then
		print("[iaTriggerNextCall] OK: incoming call ring triggered for " .. tostring(target.name))
	else
		print("[iaTriggerNextCall] Failed: onContractCallTimeTriggered returned false for " .. tostring(target.name) ..
			" (no valid contract rows, player in conversation, or dialog blocked).")
	end
end

--- Open phone shell from IAStartConversation when no NPC conversation is active.
--- @return boolean true if dialog was shown
function IANeighbours.tryOpenPhoneDialogFromPlayerKeybind()
	if g_gui == nil then
		return false
	end
	if not IANeighbours.ensurePhoneDialogLoaded() then
		return false
	end
	local dialog = g_gui:showDialog("IAPhoneDialogGUI")
	if dialog == nil or dialog.target == nil then
		return false
	end
	if dialog.target.setDialog then
		dialog.target:setDialog(dialog)
	end
	return true
end

--- Re-run auto-assignment for homebase and workplace now that IANeighbours.places exists (map XML / bootstrap finished after initialize()).
function IANeighbours.refreshHomebaseAssignmentsAfterPlacesBootstrap()
	for _, neighbour in pairs(IANeighbours.neighbours or {}) do
		if neighbour ~= nil and type(neighbour.tryAutoAssignHomebasePlacesIfNeeded) == "function" then
			neighbour:tryAutoAssignHomebasePlacesIfNeeded()
		end
		if neighbour ~= nil and type(neighbour.tryAutoAssignWorkplacePlacesIfNeeded) == "function" then
			neighbour:tryAutoAssignWorkplacePlacesIfNeeded()
		end
	end
	local mapId = g_currentMission and g_currentMission.missionInfo and g_currentMission.missionInfo.mapId
	if mapId ~= nil and IANeighbours.xmlHelper and IANeighbours.xmlHelper.saveMapConfigToFile then
		if IANeighbours.debug then
			print("--- saveMapConfigToFile caller: IANeighbours.refreshHomebaseAssignmentsAfterPlacesBootstrap mapId=" .. tostring(mapId))
		end
		IANeighbours.xmlHelper:saveMapConfigToFile(mapId)
	end
end

--- Run after user confirms IAMapPlacesGenDialogGUI: heavy bootstrap + roadside splines, then map-init mode.
function IANeighbours.onMapPlacesBootstrapConfirmed()
	if IANeighbours.xmlHelper then
		IANeighbours.xmlHelper:bootstrapFirstRunMapPlaces()
	end
	if g_currentMission and g_currentMission.missionInfo and g_currentMission.missionInfo.mapId then
		IAMapInitJob.saveAutoPlaces(IANeighbours)
	end
	IANeighbours.refreshHomebaseAssignmentsAfterPlacesBootstrap()
	IANeighbours:reclassifyPlacesByPlayerFarmland()
	IANeighbours.mapInitJobRun = true
	IANeighbours.pendingMapPlacesBootstrap = false
	IANeighbours.mapPlacesBootstrapDialogShown = false
	if IANeighbours.debug then
		print("--- IANeighbours.onMapPlacesBootstrapConfirmed() - First-run map places generation finished")
	end
end

function IANeighbours:getModDirectory()
	return IANeighbours.dir
end
]=====]

--- Report AutoDrive detection and whether the current map has a waypoint network, once per mission.
--- Empty graphs are deferred briefly because AutoDrive can expose its graph manager before loading
--- the map's waypoint data.
function IANeighbours:updateAutoDriveStartupNotification(dt)
	if self._autoDriveStartupNotificationShown or not self.outboundXMLLoaded then
		return
	end
	if IAAutoDriveHelper == nil or type(IAAutoDriveHelper.getAD) ~= "function" then
		return
	end

	local messageKey
	local waypointCount = 0
	local autoDrive = IAAutoDriveHelper.getAD()
	if autoDrive == nil then
		messageKey = "ia_autodrive_startup_absent"
	else
		local ready = false
		if type(IAAutoDriveHelper.isAutoDriveReady) == "function" then
			ready = IAAutoDriveHelper.isAutoDriveReady()
		end
		if not ready or type(IAAutoDriveHelper.getADGM) ~= "function" then
			return
		end

		local graphManager = IAAutoDriveHelper.getADGM()
		if graphManager == nil or type(graphManager.getWayPoints) ~= "function" then
			return
		end
		local ok, waypoints = IAsafeCall("IANeighbours.getAutoDriveWaypoints",
			graphManager.getWayPoints, graphManager)
		if not ok or type(waypoints) ~= "table" then
			return
		end
		for _ in pairs(waypoints) do
			waypointCount = waypointCount + 1
		end

		if waypointCount == 0 then
			self._autoDriveStartupGraphWaitSec = (self._autoDriveStartupGraphWaitSec or 0) + ((dt or 0) / 1000)
			if self._autoDriveStartupGraphWaitSec < 15 then
				return
			end
			messageKey = "ia_autodrive_startup_no_course"
		else
			messageKey = "ia_autodrive_startup_course"
		end
	end

	if g_currentMission == nil or type(g_currentMission.addIngameNotification) ~= "function" then
		return
	end
	local msg = nil
	if g_i18n ~= nil and type(g_i18n.getText) == "function" then
		msg = g_i18n:getText(messageKey)
	end
	if msg == nil or msg == "" or msg == messageKey then
		if messageKey == "ia_autodrive_startup_absent" then
			msg = "AutoDrive was not detected. No AutoDrive course/network is available."
		elseif messageKey == "ia_autodrive_startup_course" then
			msg = string.format("AutoDrive detected. A course/network is available (%d waypoints).", waypointCount)
		else
			msg = "AutoDrive detected, but no course/network is available."
		end
	elseif messageKey == "ia_autodrive_startup_course" then
		msg = string.format(msg, waypointCount)
	end
	-- Brand prefix so the notification is recognisable as a Fields of Stories message.
	msg = "FoS: " .. msg

	local notificationType = nil
	if FSBaseMission ~= nil then
		notificationType = FSBaseMission.INGAME_NOTIFICATION_INFO or FSBaseMission.INGAME_NOTIFICATION_OK
	end
	if notificationType ~= nil then
		local ok = IAsafeCall("IANeighbours.addNotification",
			g_currentMission.addIngameNotification, g_currentMission, notificationType, msg)
		if ok then
			self._autoDriveStartupNotificationShown = true
		end
	end
end

--- executed per frame
-- @param number dt delta time in milliseconds (same convention as gameMs / inbound timers in this class)
function IANeighbours:update(dt)
	-- Per-frame profiling: measure wall-clock time spent in this update (reported below if over threshold).
	-- Gated by debugPerformance so nothing is computed when profiling is off.
	local frameTimer = IANeighbours.debugPerformance and IAHelper_frameTimerStart() or nil
	local perfCapture = frameTimer ~= nil and IANeighbours._missionFramePerformanceCapture or nil
	local perfCapturePhase = perfCapture ~= nil and perfCapture.phase or nil

	if g_currentMission == nil or g_currentMission.missionInfo == nil then
		return
	end

	if g_currentMission.missionDynamicInfo ~= nil and g_currentMission.missionDynamicInfo.isMultiplayer then
		self.BlockMod = true
		return
	end

	-- First run: savegame isn't persisted yet -> show tutorial once (savegameDirectory == nil).
	-- Initialization no longer waits for the first save: persistence is gated on FSCareerMissionInfo.saveToXMLFile
	-- and every writer guards savegameDirectory == nil, so we only show the tutorial here and let update() proceed.
	if g_currentMission.missionInfo.savegameDirectory == nil and IANeighbours.firstLoadTutorialDialogShown ~= true then
		IANeighbours:maybeShowFirstLoadTutorialDialog()
	end
	if g_localPlayer == nil then
		return
	end

	-- Real-time accumulator for inbound-phone cooldown (dt is ms per frame; not in-game clock).
	local lifecycleTimer = IANeighbours.debugPerformance and IAHelper_frameTimerStart() or nil
	IANeighbours._wallClockSec = (IANeighbours._wallClockSec or 0) + ((dt or 0) / 1000)
	IANeighbours.updatePendingIncomingPhoneLifecycle()
	IANeighbours.updateOutgoingCallLifecycle()
	-- R17: drive the time-skip cinematic (dt is milliseconds, same as this update).
	if IATimeSkipCinematic ~= nil and type(IATimeSkipCinematic.update) == "function" then
		IATimeSkipCinematic.update(dt)
	end
	if lifecycleTimer ~= nil then
		IAHelper_frameTimerEnd(lifecycleTimer, IANeighbours.frameTimeLogThresholdMs, "IANeighbours:update.phoneLifecycle")
	end

	-- Opening the in-game menu (ESC) can dismiss the conversation dialog without IAConversationDialog:onClose();
	-- when the menu closes, sync so onExternalDialogClose runs (cursor + situation refs) and controls work again.
	local menuOpen = g_inGameMenu ~= nil and g_inGameMenu.isOpen == true
	if IANeighbours._prevInGameMenuOpen and not menuOpen then
		IANeighbours.onInGameMenuJustClosed()
	end
	IANeighbours._prevInGameMenuOpen = menuOpen

	-- Reset roadside parking reservations each frame before neighbours run (on-foot vehicle spawn uses same-frame exclusivity)
	self.roadsideParkingReservedKeys = {}

	-- Map init job update (e.g. pending map nodes debug when requested via keybind)
	if IANeighbours.mapInitJob ~= nil and IANeighbours.mapInitJob.update ~= nil then
		IANeighbours.mapInitJob:update(dt)
	end

	if self.BlockMod == true then
		return
	end

	local activePhoneConversation = IANeighbours.activeStandalonePhoneConversation
	if activePhoneConversation ~= nil and type(activePhoneConversation.update) == "function" then
		activePhoneConversation:update(dt)
	end

	if self.savegameEventsBound == false then
		self:bindSavegameEvents()
		self.savegameEventsBound = true
	end

	-- Increment timers
	local game5Seconds = false
	self.inboundLoadTimer = self.inboundLoadTimer + dt
	self.outboundSaveTimer = self.outboundSaveTimer + dt
	self.inboundCheckTimer = self.inboundCheckTimer + dt
	self.gameMs = self.gameMs + dt
	

	if self.gameSeconds >= 5 then
		getCurrentGameHours()
		self:updateFarmlands()
		self:resetFarmlandsToDefault()
		self.gameSeconds = 0
		game5Seconds = true
	end
	if IANeighbours.gameMs >= 1000 then
		self.gameSeconds = self.gameSeconds + 1
		self.gameMs = self.gameMs - 1000
	end
		


	--drawDebugPoint(-634.0900268554688, 47.20000076293945, 100.95999908447266,50,50,50,100,false)

	-- Load outbound XML once as soon as the map is known (no longer waits for the first save / savegameDirectory).
	-- On a fresh game the outbound file doesn't exist yet; loadData() cleanly falls back to the scenario preset seed.
	if not self.outboundXMLLoaded and g_currentMission.missionInfo.mapId ~= nil then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours:update", "Loading outbound XML once")
		end
		-- Check configuration before loading (succeeds even when map config is missing; neighbours/vehicles still load)
		if not self.xmlHelper:checkConfiguration() then
			if IANeighbours.debug then
				IAprintConsole("IANeighbours:update", "Configuration check failed, skipping XML load")
			end
			self.BlockMod = true
			return false
		end

		self.xmlHelper:loadData()
		self.outboundXMLLoaded = true

		-- Register NPC objects for farmer neighbours in g_npcManager
		-- This must happen AFTER neighbours are loaded from XML
		if not self._farmerNPCsRegistered then
			self:registerFarmerNPCs()
			self._farmerNPCsRegistered = true
		end

		-- Rebuild borrow-access O(1) lookup set after fleet load (may have persisted borrows)
		if IABorrowAccess ~= nil and IABorrowAccess.rebuildBorrowedIdSet ~= nil then
			IABorrowAccess.rebuildBorrowedIdSet()
		end
		self._r17OrphanBorrowFrames = 0

		-- R17: run the auto-run sequence whenever a test is armed — independent of the debug log.
		if IANeighbours.isTestHarnessActive() and IATestRegistry ~= nil and IATestRegistry.verbose then
			IAprintDebug("IANeighbours:update", "[FOS_TEST] IATestRunner: outboundXMLLoaded = true, will call tryAutoRun()")
		end
		if IANeighbours.isTestHarnessActive() then
			-- Auto-run test system: start the auto-run sequence once the mod is fully loaded
			IATestRunner.tryAutoRun()
		end

		-- When map config was missing and bootstrap was not deferred to the dialog: enable map init + roadside splines (headless path)
		if self.xmlHelper.mapConfigFileNotFound and not self.mapInitJobRun and not IANeighbours.pendingMapPlacesBootstrap then
			self.mapInitJobRun = true
			if IANeighbours.debug then
				IAprintDebug("IANeighbours:update", "Map init mode enabled (no map config for active map)")
			end
			local mapId = g_currentMission.missionInfo.mapId
			if mapId then
				local added = IAMapInitJob.saveAutoPlaces(self)
				if IANeighbours.debug and added > 0 then
					IAprintDebug("IANeighbours:update", "saveAutoPlaces added " .. tostring(added) .. " roadside places")
				end
			end
		end
	end

	-- Voice pack missing or wrong version (set in IAXMLHelper:loadData): show a one-time fail-style in-game notification
	if self.outboundXMLLoaded and IANeighbours.pendingVoicePackWarning
		and not IANeighbours.voicePackWarningNotificationShown
		and g_currentMission ~= nil and g_currentMission.addIngameNotification ~= nil
		and FSBaseMission ~= nil and FSBaseMission.INGAME_NOTIFICATION_CRITICAL ~= nil
		and g_i18n ~= nil and g_i18n.getText ~= nil then
		local tmpl = g_i18n:getText("gui_voice_pack_warn_message")
		local msg = tmpl
		if tmpl ~= nil and tmpl ~= "" then
			msg = string.format(tmpl, IANeighbours.requiredVoicePackVersionLabel())
		end
		if msg ~= nil and msg ~= "" then
			g_currentMission:addIngameNotification(FSBaseMission.INGAME_NOTIFICATION_CRITICAL, msg)
			IANeighbours.voicePackWarningNotificationShown = true
		end
	end

	-- Recurring real-time warning while any character's homebase setup is incomplete.
	IANeighbours:updateAutoDriveStartupNotification(dt)
	IANeighbours:updateHomebaseSetupWarning(dt)

	-- R17: one-shot orphan-borrow sweep (IAQuestManager:releaseOrphanBorrows). `isBorrowedByPlayer` is
	-- persisted, so a run cancelled by an older build left its machines flagged borrowed and every
	-- later quest asking for them failed with "no free fleet vehicle" (marcus_return_machine,
	-- marcus_repair_marathon). Deferred ~60 frames after the outbound XML loaded so quest runtimes,
	-- the fleet and the contract-borrow sessions are all restored before deciding who owns what.
	if self.outboundXMLLoaded and not self._r17OrphanBorrowSwept and self._r17OrphanBorrowFrames ~= nil then
		self._r17OrphanBorrowFrames = self._r17OrphanBorrowFrames + 1
		if self._r17OrphanBorrowFrames >= 60 then
			self._r17OrphanBorrowSwept = true
			local manager = self.questManager
			if manager ~= nil and type(manager.releaseOrphanBorrows) == "function" then
				IAsafeCall("IANeighbours.releaseOrphanBorrows", manager.releaseOrphanBorrows, manager, "load")
			end
		end
	end

	-- Deferred first-run places: show warning dialog once (after outbound load), OK runs bootstrap + saveAutoPlaces
	if self.outboundXMLLoaded and IANeighbours.pendingMapPlacesBootstrap
		and not IANeighbours.mapPlacesBootstrapDialogShown
		and g_gui ~= nil and g_inGameMenu ~= nil and g_inGameMenu.isOpen == false then
		if IANeighbours.ensureMapPlacesGenDialogLoaded() then
			local dialog = g_gui:showDialog("IAMapPlacesGenDialogGUI")
			if dialog ~= nil then
				IANeighbours.mapPlacesBootstrapDialogShown = true
				if dialog.target and dialog.target.setDialog then
					dialog.target:setDialog(dialog)
				end
			end
		end
	end

	-- Check if it's time to save outbound XML (separate timer)
	--if self.outboundSaveTimer >= self.outboundSaveInterval then
	--	if IANeighbours.debug then
	--		IAprintDebug("IANeighbours:update", "Saving outbound XML")
	--	end
	--	IANeighbours.xmlHelper:saveOutboundXMLToXMLFile()
	--	self.outboundSaveTimer = 0  -- Reset timer
		

		--IAprintDebug("IANeighbours:update", "Player count: "..tostring(g_currentMission.playerSystem:getPlayerCount()))
		--printObj(g_currentMission.playerSystem:getPlayers(),2,"g_currentMission.playerSystem:getPlayers")
		--printObj(g_currentMission.playerSystem:getPlayerByIndex(1),2,"Player1")
		--printObj(g_currentMission.playerSystem:getPlayerByIndex(2),2,"Player2")
		

	--	if IANeighbours.debug then
	--		IAprintDebug("IANeighbours", "Auto-saved outbound XML")
	--	end
	--end


	local neighbourTimer = IANeighbours.debugPerformance and IAHelper_frameTimerStart() or nil
	IANeighbours:updateNeighbours(dt,self.gameSeconds,game5Seconds)
	if neighbourTimer ~= nil then
		IAHelper_frameTimerEnd(neighbourTimer, IANeighbours.frameTimeLogThresholdMs, "IANeighbours:update.neighbours")
	end

	-- Daily phone-based quest offers (Phase C4): once per in-game day per character it rings a
	-- quest-offer conversation when an offerable quest is available. Pending offers are resolved
	-- here (accept starts the quest, decline/miss clears the offer for the day).
	local questServicesTimer = IANeighbours.debugPerformance and IAHelper_frameTimerStart() or nil
	if IAQuestOfferTrigger ~= nil and IAQuestOfferTrigger.tick ~= nil then
		IAQuestOfferTrigger.tick(self)
	end

	-- Tool placeable detection: convert placed markers into real IAMapPlace entries
	if IAPlaceablePlacementDetector ~= nil and IAPlaceablePlacementDetector.checkForNewToolPlaceables ~= nil then
		IAPlaceablePlacementDetector:checkForNewToolPlaceables()
		-- Live preview + construction-context keybind (self-contained in detector)
		IAPlaceablePlacementDetector:checkForPreview()
	end

	if not IANeighbours.skipBorrowUpdate and IAMissionBorrow ~= nil and type(IAMissionBorrow.update) == "function" then
		IAMissionBorrow.update(dt)
	end
	if questServicesTimer ~= nil then
		IAHelper_frameTimerEnd(questServicesTimer, IANeighbours.frameTimeLogThresholdMs,
			"IANeighbours:update.questAndBorrowServices")
	end

	-- AI-assisted test runner: process action queue when a test is active.
	-- R17: gated on the test harness state, NOT on IANeighbours.debug (which now defaults to false).
	local testRunnerTimer = IANeighbours.debugPerformance and IAHelper_frameTimerStart() or nil
	if IANeighbours.isTestHarnessActive() then
		IATestRunner.update(dt)

		-- Auto-run system: count down the startup delay and launch tests when ready.
		-- Only active after outbound XML is loaded (safe to call every frame).
		if self.outboundXMLLoaded then
			IATestRunner.tryAutoRun()
		end
	end
	if testRunnerTimer ~= nil then
		IAHelper_frameTimerEnd(testRunnerTimer, IANeighbours.frameTimeLogThresholdMs, "IANeighbours:update.testRunner")
	end

	-- Debug drawing block: skipped entirely when skipDebugDrawing is true
	local debugDrawTimer = IANeighbours.debugPerformance and IAHelper_frameTimerStart() or nil
	if not IANeighbours.skipDebugDrawing then
	if IANeighbours.debugVehiclePresencePositions == true then
		IANeighbours:drawVehiclePresenceDebugMarkers()
	end

	if IANeighbours.debugFieldworkBorderGeometry == true then
		IANeighbours:drawFieldworkBorderDebugMarkers()
	end

	local hasDebugPoints = next(IANeighbours.debugPoints) ~= nil
	local markersOn = IANeighbours.mapInitPlaceMarkersVisible == true
	local hasProbeSpheres = markersOn and IANeighbours.collisionProbeSpheres ~= nil and #IANeighbours.collisionProbeSpheres > 0
	local hasPlaceBoxes = markersOn and IANeighbours.mapInitPlaceDebugBoxes ~= nil and #IANeighbours.mapInitPlaceDebugBoxes > 0
	-- Place markers belong to the construction menu: hide them while it is closed.
	-- Probe/outcome debug points are NOT flagged as constructionSuppressed, so they keep drawing.
	local suppressPlaceMarkers = false
	if g_constructionScreen == nil or not g_constructionScreen.isOpen then
		markersOn = false
		hasProbeSpheres = false
		hasPlaceBoxes = false
		suppressPlaceMarkers = true
	end
	if hasDebugPoints or hasProbeSpheres or hasPlaceBoxes then
		-- Only draw debug markers within this distance (m) from player / current vehicle
		local debugPointDrawRangeSq = 200 * 200
		local refX, refY, refZ = nil, nil, nil
		if g_localPlayer then
			local v = g_localPlayer.getCurrentVehicle and g_localPlayer:getCurrentVehicle()
			if v ~= nil and v.rootNode ~= nil and entityExists(v.rootNode) then
				refX, refY, refZ = getWorldTranslation(v.rootNode)
			end
			if refX == nil and g_localPlayer.getPosition then
				refX, refY, refZ = g_localPlayer:getPosition()
			end
		end

		-- Second reference: construction menu cursor position (if open and valid)
		local cursorRefX, cursorRefY, cursorRefZ = nil, nil, nil
		if g_constructionScreen ~= nil and g_constructionScreen.isOpen and g_constructionScreen.cursor ~= nil then
			local cx = g_constructionScreen.cursor.currentHitX
			local cy = g_constructionScreen.cursor.currentHitY
			local cz = g_constructionScreen.cursor.currentHitZ
			if cx ~= nil and cz ~= nil and cy ~= nil and cy == cy then
				cursorRefX = cx
				cursorRefY = cy
				cursorRefZ = cz
			end
		end

		-- Helper: true if a point (x,y,z) is within rangeSq of EITHER ref point
		local function inRangeOf(x, y, z, rangeSq, rx, ry, rz, crx, cry, crz)
			if rx ~= nil then
				local dx, dy, dz = x - rx, y - ry, z - rz
				if (dx * dx + dy * dy + dz * dz) <= rangeSq then return true end
			end
			if crx ~= nil then
				local dx, dy, dz = x - crx, y - cry, z - crz
				if (dx * dx + dy * dy + dz * dz) <= rangeSq then return true end
			end
			return false
		end

		if hasProbeSpheres then
			for _, sp in ipairs(IANeighbours.collisionProbeSpheres) do
				if sp ~= nil and sp.x ~= nil and sp.z ~= nil and sp.radius ~= nil and sp.radius > 0 then
					local sy = sp.y or 0
					if inRangeOf(sp.x, sy, sp.z, debugPointDrawRangeSq,
						refX, refY, refZ, cursorRefX, cursorRefY, cursorRefZ) then
						IANeighbours.drawCollisionProbeSphereWireframe(sp.x, sy, sp.z, sp.radius, sp.r, sp.g, sp.b)
					end
				end
			end
		end

		for _, debugPoint in pairs(IANeighbours.debugPoints) do
			if debugPoint ~= nil then
				local node = type(debugPoint) == "table" and debugPoint.node or debugPoint
				local label = type(debugPoint) == "table" and debugPoint.text or nil
				local isPlaceMarker = type(debugPoint) == "table" and debugPoint.constructionSuppressed == true
				if not (suppressPlaceMarkers and isPlaceMarker) then
					if node ~= nil and entityExists(node) then
						local x, y, z = getWorldTranslation(node)
						if x ~= nil and y ~= nil and z ~= nil then
							if inRangeOf(x, y, z, debugPointDrawRangeSq,
								refX, refY, refZ, cursorRefX, cursorRefY, cursorRefZ) then
								drawDebugPoint(x, y, z, 50, 50, 50, 100, false)
								if label ~= nil and label ~= "" and Utils.renderTextAtWorldPosition and getCorrectTextSize then
									Utils.renderTextAtWorldPosition(x, y, z, label, getCorrectTextSize(0.012), 0)
								end
							end
						end
					end
				end
			end
		end

		if hasPlaceBoxes then
			IAHelper_drawMapInitPlaceDebugBoxes(IANeighbours, refX, refY, refZ, debugPointDrawRangeSq,
				cursorRefX, cursorRefY, cursorRefZ)
		end
	end
	end -- IANeighbours.skipDebugDrawing guard
	if debugDrawTimer ~= nil then
		IAHelper_frameTimerEnd(debugDrawTimer, IANeighbours.frameTimeLogThresholdMs, "IANeighbours:update.debugDrawing")
	end

	if frameTimer ~= nil then
		local elapsedMs = IAHelper_frameTimerEnd(frameTimer, IANeighbours.frameTimeLogThresholdMs, "IANeighbours:update")
		if perfCapture ~= nil then
			IANeighbours:recordMissionFramePerformanceSample(perfCapturePhase, "fosUpdate", elapsedMs)
		end
	end

end
function IANeighbours:bindSavegameEvents()

	FSCareerMissionInfo.saveToXMLFile = Utils.appendedFunction(FSCareerMissionInfo.saveToXMLFile, function()
		if IANeighbours.xmlHelper ~= nil then
			IAsafeCall("IANeighbours.saveOutboundXML", function() IANeighbours.xmlHelper:saveOutboundXMLToXMLFile() end)
			IAsafeCall("IANeighbours.saveInboundXML", function() IANeighbours.xmlHelper:saveInboundXMLToXMLFile() end)
		end
	end)

end

function IANeighbours:hideDialog()
	if IANeighbours.nearbySituation ~= nil then
		IANeighbours.nearbySituation:hideConversation()
	end
end
--[=====[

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
			print("--- IANeighbours:enableConversationKeybind()")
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
		print("--- IANeighbours:disableConversationKeybind()")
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
	if IANeighbours.incomingPhoneRingDialogOpen == true then
		IAprintDebug("IANeighbours:onStartConversation","blocked (incoming phone ring dialog open)", nil, nil, nil)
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
	if IANeighbours.incomingPhoneRingDialogOpen == true then
		IAprintDebug("IANeighbours:onUsePhone","blocked (incoming phone ring dialog open)", nil, nil, nil)
		return
	end
	if g_inGameMenu ~= nil and g_inGameMenu.isOpen == true then
		IAprintDebug("IANeighbours:onUsePhone","blocked (in game menu open)", nil, nil, nil)
		return
	end
	IANeighbours.tryOpenPhoneDialogFromPlayerKeybind()
end

function IANeighbours:makeIANeighboursEnabledPredicate()
	return function () return true end
end

--- Set place.type to player_farm when on player-owned farmland, else restore basePlaceType (semantic type).
function IANeighbours:reclassifyPlacesByPlayerFarmland()
	-- DISABLED for now — the override causes misleading "waiting at your farm"
    -- notifications for places that aren't semantically farms (e.g. public_place,
    -- workshop, shop) but happen to sit on player-owned farmland.
    
	--return

	--if self.places == nil or g_farmlandManager == nil or g_farmlandManager.getFarmlandAtWorldPosition == nil then
	--	return
	--end
	--for _, place in ipairs(self.places) do
	--	if place == nil or place.id == nil then
	--		-- Skip ephemeral places (e.g. fieldwork with nil id)
	--	elseif place.hasWorldPosition == nil or not place:hasWorldPosition() then
	--		-- No world position yet
	--	elseif place.isPlaceableRelative and place:isPlaceableRelative() and place.x == 0 and place.z == 0 then
	--		-- Unresolved placeable-relative
	--	else
	--		if place.basePlaceType == nil then
	--			place.basePlaceType = place.type
	--		end
	--		local farmland = g_farmlandManager:getFarmlandAtWorldPosition(place.x, place.z)
	--		local playerOwned = farmland ~= nil and farmland.isOwned == true and farmland.farmId ~= 99
	--		if playerOwned then
	--			place.type = "player_farm"
	--		else
	--			place.type = place.basePlaceType
	--		end
	--	end
	--end
end

function IANeighbours:updateFarmlands()
	self:reclassifyPlacesByPlayerFarmland()
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:updateFarmlands", "Starting farmland update")
	end

	-- Only strip vanilla missions in realistic mode; classic mode leaves them intact.
	if IASettings == nil or type(IASettings.isMissionOfferModeClassic) ~= "function" or not IASettings.isMissionOfferModeClassic() then
		-- Whole map: vanilla contract / mission generation skips fields when isMissionAllowed is false (see e.g. missionTypeContractGenerator).
		if g_fieldManager ~= nil then
			local fieldsList = nil
			if type(g_fieldManager.getFields) == "function" then
				local ok, list = IAsafeCall("IANeighbours.getFields", function()
					return g_fieldManager:getFields()
				end)
				if ok and list ~= nil then
					fieldsList = list
				end
			end
			if fieldsList == nil and type(g_fieldManager.fields) == "table" then
				fieldsList = g_fieldManager.fields
			end
			if fieldsList ~= nil then
				local stripNow = not IANeighbours.didStripVanillaFieldMissionsOnLoad
				if stripNow then
					IANeighbours.didStripVanillaFieldMissionsOnLoad = true
				end
				for _, field in pairs(fieldsList) do
					if field ~= nil then
						field.isMissionAllowed = false
						if stripNow and field.currentMission ~= nil then
							local m = field.currentMission
							local skip = m.iaFieldsOfStoriesMission == true
							if not skip and IAFieldOutcomeMission ~= nil and type(m.getMissionTypeName) == "function" then
								local okT, typeName = IAsafeCall("IANeighbours.isFieldOutcomeMission",
									m.getMissionTypeName, m)
								if okT and typeName == IAFieldOutcomeMission.NAME then
									skip = true
								end
							end
							if not skip and m.ownerFarmId == 0 and type(m.delete) == "function" then
								if IANeighbours.debug then
									print("--- IANeighbours:updateFarmlands() - First-load strip vanilla field mission id=" .. tostring(m.id))
								end
								m:delete()
							end
						end
					end
				end
			end
		end
	else
		-- Classic mode: restore isMissionAllowed so vanilla contracts can exist and aren't removed by the engine.
		if g_fieldManager ~= nil then
			local fieldsList = nil
			if type(g_fieldManager.getFields) == "function" then
				local ok, list = IAsafeCall("IANeighbours.getFields", function()
					return g_fieldManager:getFields()
				end)
				if ok and list ~= nil then
					fieldsList = list
				end
			end
			if fieldsList == nil and type(g_fieldManager.fields) == "table" then
				fieldsList = g_fieldManager.fields
			end
			if fieldsList ~= nil then
				for _, field in pairs(fieldsList) do
					if field ~= nil then
						field.isMissionAllowed = true
					end
				end
			end
		end
	end
	
	local farmlands = g_farmlandManager:getFarmlands()

	-- Live density sample vs Field cache: FieldState:update(worldX, worldZ) (engine; see FieldManager debug / GDN).
	local IA_DEBUG_FIELDSTATE_FARMLAND_ID = nil--110
	if IANeighbours.debug then
		local dbgFarmland = nil
		for _, f in pairs(farmlands) do
			if f ~= nil and f.id == IA_DEBUG_FIELDSTATE_FARMLAND_ID then
				dbgFarmland = f
				break
			end
		end
		if dbgFarmland ~= nil and dbgFarmland.field ~= nil then
			local field = dbgFarmland.field
			local cx, cz = nil, nil
			if type(field.getCenterOfFieldWorldPosition) == "function" then
				cx, cz = field:getCenterOfFieldWorldPosition()
			end
			local function fieldStateToStr(label, fs)
				if fs == nil then
					return label .. "=nil"
				end
				return string.format(
					"%s valid=%s fruit=%s growth=%s ground=%s spray=%s/%s lime=%s plow=%s weed=%s roller=%s stones=%s",
					label,
					tostring(fs.isValid),
					tostring(fs.fruitTypeIndex),
					tostring(fs.growthState),
					tostring(fs.groundType),
					tostring(fs.sprayType),
					tostring(fs.sprayLevel),
					tostring(fs.limeLevel),
					tostring(fs.plowLevel),
					tostring(fs.weedState),
					tostring(fs.rollerLevel),
					tostring(fs.stoneLevel)
				)
			end
			local cachedStr = "cached=n/a"
			if type(field.getFieldState) == "function" then
				local okC, fsCached = IAsafeCall("IANeighbours.getFieldState", field.getFieldState, field)
				if okC and fsCached ~= nil then
					cachedStr = fieldStateToStr("cached", fsCached)
				elseif not okC then
					cachedStr = "cached pcall error: " .. tostring(fsCached)
				end
			end
			local sampledStr = "sampled=n/a"
			if cx ~= nil and cz ~= nil and FieldState ~= nil and type(FieldState.new) == "function" then
				local probe = FieldState.new()
				if type(probe.update) == "function" then
					local okU, errU = IAsafeCall("IANeighbours.updateFieldProbe", probe.update, probe, cx, cz)
					if okU then
						sampledStr = fieldStateToStr("sampled(FieldState:update)", probe)
					else
						sampledStr = "sampled FieldState:update error: " .. tostring(errU)
					end
				else
					sampledStr = "sampled: FieldState instance has no update()"
				end
			elseif cx == nil or cz == nil then
				sampledStr = "sampled: no field center (getCenterOfFieldWorldPosition)"
			end
			print(string.format(
				"--- IANeighbours:updateFarmlands() - fieldState debug farmlandId=%s center=(%.2f, %.2f) | %s | %s",
				tostring(IA_DEBUG_FIELDSTATE_FARMLAND_ID),
				cx or 0,
				cz or 0,
				cachedStr,
				sampledStr
			))
		else
			--IAprintDebug("IANeighbours:updateFarmlands", "fieldState debug: no farmland or field for id " .. tostring(IA_DEBUG_FIELDSTATE_FARMLAND_ID))
		end
	end

	local totalFarmlands = 0
	local ownedFarmlands = 0
	local unownedFarmlandsCount = 0
	for _, farmland in pairs(farmlands) do
		if farmland ~= nil then
			totalFarmlands = totalFarmlands + 1
			if farmland.isOwned == true and farmland.farmId ~= 99 then
				ownedFarmlands = ownedFarmlands + 1
			else
				unownedFarmlandsCount = unownedFarmlandsCount + 1
				if farmland.farmId == 0 then
					--farmland:setOwnerFarmId(99)
					--farmland.npcIndex = 0
				end
				--farmland.showOnFarmlandsScreen = false
			end
		end
	end
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:updateFarmlands", "Total farmlands: "..tostring(totalFarmlands)..", Owned: "..tostring(ownedFarmlands)..", Unowned: "..tostring(unownedFarmlandsCount))
	end
	
	-- First, remove farmlands from assignedFarmlands if they are now owned by player
	local removedCount = 0
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and neighbour.assignedFarmlands ~= nil then
			local toRemove = {}
			for i, farmlandId in ipairs(neighbour.assignedFarmlands) do
				-- Find farmland by ID
				local farmland = nil
				for _, f in pairs(farmlands) do
					if f ~= nil and f.id == farmlandId then
						farmland = f
						break
					end
				end
				if farmland ~= nil and farmland.isOwned == true and farmland.farmId ~= 99 then
					table.insert(toRemove, i)
					if IANeighbours.debug then
						print("--- IANeighbours:updateFarmlands() - Removing farmland "..tostring(farmlandId).." from "..neighbour.name.." (now owned by player)")
					end
				end
			end
			-- Remove in reverse order to maintain indices; clear lastCrop for unassigned farmlands
			for i = #toRemove, 1, -1 do
				local farmlandId = neighbour.assignedFarmlands[toRemove[i]]
				table.remove(neighbour.assignedFarmlands, toRemove[i])
				if farmlandId ~= nil then
					if neighbour.assignedFarmlandLastCrop ~= nil then
						neighbour.assignedFarmlandLastCrop[farmlandId] = nil
					end
					if neighbour.assignedFarmlandNextCrop ~= nil then
						neighbour.assignedFarmlandNextCrop[farmlandId] = nil
					end
				end
				removedCount = removedCount + 1
			end
		end
	end
	if IANeighbours.debug and removedCount > 0 then
		--IAprintDebug("IANeighbours:updateFarmlands", "Removed "..tostring(removedCount).." farmlands from neighbours (now owned)")
	end
	
	-- Get all farmer neighbours (job=Farmer and role=Neighbour)
	local farmerNeighbours = {}
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil then
			if IANeighbours.debug then
				--IAprintDebug("IANeighbours:updateFarmlands", "Checking neighbour: "..neighbour.name..", job: "..tostring(neighbour.job)..", role: "..tostring(neighbour.role))
			end
			if neighbour.job == "Farmer" and neighbour.role == "Neighbour" then
				table.insert(farmerNeighbours, neighbour)
				if IANeighbours.debug then
					--IAprintDebug("IANeighbours:updateFarmlands", "Added farmer neighbour: "..neighbour.name)
				end
			end
		end
	end
	
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:updateFarmlands", "Found "..tostring(#farmerNeighbours).." farmer neighbours")
	end
	
	-- If no farmer neighbours exist, return early
	if #farmerNeighbours == 0 then
		if IANeighbours.debug then
			--IAprintDebug("IANeighbours:updateFarmlands", "No farmer neighbours found, returning early")
		end
		return
	end
	
	-- Track which farmlands are already assigned
	local assignedFarmlandIds = {}
	for _, neighbour in pairs(farmerNeighbours) do
		if neighbour.assignedFarmlands ~= nil then
			if IANeighbours.debug then
				--IAprintDebug("IANeighbours:updateFarmlands", neighbour.name.." has "..tostring(#neighbour.assignedFarmlands).." assigned farmlands")
			end
			for _, farmlandId in ipairs(neighbour.assignedFarmlands) do
				assignedFarmlandIds[farmlandId] = true
			end
		end
	end
	
	-- Assign unowned farmlands to farmer neighbours (only farmlands that actually have fields)
	local unownedFarmlands = {}
	for _, farmland in pairs(farmlands) do
		if farmland ~= nil and farmland.field ~= nil and (farmland.isOwned == false or farmland.farmId == 99) and not assignedFarmlandIds[farmland.id] then
			table.insert(unownedFarmlands, farmland.id)
		end
	end
	
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:updateFarmlands", "Found "..tostring(#unownedFarmlands).." unowned farmlands to assign")
	end
	
	-- Distribute unowned farmlands evenly among farmer neighbours
	if #unownedFarmlands > 0 then
		local currentNeighbourIndex = 1
		local assignedCount = 0
		for _, farmlandId in ipairs(unownedFarmlands) do
			local neighbour = farmerNeighbours[currentNeighbourIndex]
			if neighbour ~= nil then
				if neighbour.assignedFarmlands == nil then
					neighbour.assignedFarmlands = {}
				end
				table.insert(neighbour.assignedFarmlands, farmlandId)
				assignedCount = assignedCount + 1
				if IANeighbours.debug then
					print("--- IANeighbours:updateFarmlands() - Assigned farmland "..tostring(farmlandId).." to "..neighbour.name)
				end
				currentNeighbourIndex = currentNeighbourIndex + 1
				if currentNeighbourIndex > #farmerNeighbours then
					currentNeighbourIndex = 1
				end
			end
		end
		if IANeighbours.debug then
			--IAprintDebug("IANeighbours:updateFarmlands", "Assigned "..tostring(assignedCount).." farmlands to farmer neighbours")
		end
	end
	
	-- Sync last crop from field state only when the field has a valid fruit type (e.g. growing or harvested).
	-- When the field has no fruitTypeIndex (plowed/cultivated) we do not overwrite – keep the last known value.
	for _, neighbour in pairs(farmerNeighbours) do
		if neighbour ~= nil and neighbour.assignedFarmlands ~= nil then
			if neighbour.assignedFarmlandLastCrop == nil then
				neighbour.assignedFarmlandLastCrop = {}
			end
			for _, farmlandId in ipairs(neighbour.assignedFarmlands) do
				local farmland = nil
				for _, f in pairs(farmlands) do
					if f ~= nil and f.id == farmlandId then
						farmland = f
						break
					end
				end
				local fieldState = (farmland and farmland.field and farmland.field.fieldState) and farmland.field.fieldState or nil
				local idx = (fieldState and fieldState.fruitTypeIndex ~= nil) and fieldState.fruitTypeIndex or nil
				-- Only update when field has a valid crop index; do not overwrite with nil/0/UNKNOWN (keeps last known value)
				if idx ~= nil and (FruitType.UNKNOWN == nil or idx ~= FruitType.UNKNOWN) and idx ~= 0 then
					local prevLast = neighbour.assignedFarmlandLastCrop ~= nil and neighbour.assignedFarmlandLastCrop[farmlandId] or nil
					neighbour.assignedFarmlandLastCrop[farmlandId] = idx
					-- Update stored next crop only when lastCrop changed or we have none (avoid re-rolling every frame)
					if neighbour.assignedFarmlandNextCrop == nil then
						neighbour.assignedFarmlandNextCrop = {}
					end
					if prevLast ~= idx or neighbour.assignedFarmlandNextCrop[farmlandId] == nil then
						if IANeighbours.gameLoopHelper ~= nil then
							local nextCrop = IANeighbours.gameLoopHelper:getNextCropForField(neighbour, farmlandId)
							neighbour.assignedFarmlandNextCrop[farmlandId] = nextCrop
						end
					end
					if IANeighbours.debug then
						local ft = (g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByIndex) and g_fruitTypeManager:getFruitTypeByIndex(idx)
						local nameStr = (ft and ft.name) or tostring(idx)
						--IAprintDebug("IANeighbours:updateFarmlands", "Sync lastCrop "..tostring(neighbour.name).." farmland "..tostring(farmlandId).." -> "..tostring(nameStr).." ("..tostring(idx)..")")
					end
				elseif idx == nil or idx == 0 or (FruitType.UNKNOWN ~= nil and idx == FruitType.UNKNOWN) then
					-- Bare / fallow: no fruitTypeIndex sync, but still assign planned next crop once (SEED / schedule / outbound XML).
					if neighbour.assignedFarmlandNextCrop == nil then
						neighbour.assignedFarmlandNextCrop = {}
					end
					if neighbour.assignedFarmlandNextCrop[farmlandId] == nil and IANeighbours.gameLoopHelper ~= nil then
						neighbour.assignedFarmlandNextCrop[farmlandId] = IANeighbours.gameLoopHelper:getNextCropForField(neighbour, farmlandId)
					end
				end


				-- Set NPC index for this farmland to the neighbour's registered NPC
				if neighbour.registeredNpc ~= nil then
					farmland.npcIndex = neighbour.registeredNpc.index
				end
			end
		end
	end

	-- First-time only (brand-new save): normalize foreign crops on character-assigned fields to wheat (harvest-ready).
	self:normalizeAssignedFieldCropsOnFirstLoad(farmlands, farmerNeighbours)
	
	if IANeighbours.debug then
		for _, neighbour in pairs(farmerNeighbours) do
			local count = neighbour.assignedFarmlands ~= nil and #neighbour.assignedFarmlands or 0
			--IAprintDebug("IANeighbours:updateFarmlands", tostring(neighbour.name).." has "..tostring(count).." assigned farmlands")
		end
		--IAprintDebug("IANeighbours:updateFarmlands", "Finished farmland update")
	end
end

--- First-time-only pass (runs once on a brand-new save, savegameDirectory == nil): for every farmland just
--- assigned to a Farmer neighbour, read the field's current crop. If a crop is seeded that is NOT in the
--- character's allowed harvest list (IAFieldwork.CHARACTER_HARVEST_FRUIT_NAMES), switch that field to wheat
--- in a harvest-ready state. Empty/fallow fields are left untouched.
-- @param table farmlands g_farmlandManager:getFarmlands() result (kept in sync with caller)
-- @param table farmerNeighbours list of Farmer/Neighbour entries with assignedFarmlands
function IANeighbours:normalizeAssignedFieldCropsOnFirstLoad(farmlands, farmerNeighbours)
	if IANeighbours.didNormalizeAssignedFieldCropsOnFirstLoad == true then
		return
	end
	-- Only on a fresh game start (no persisted savegame yet).
	if g_currentMission == nil or g_currentMission.missionInfo == nil or g_currentMission.missionInfo.savegameDirectory ~= nil then
		return
	end
	if IAFieldwork == nil or type(IAFieldwork.isFruitTypeInCharacterHarvestList) ~= "function" then
		return
	end
	if farmerNeighbours == nil or #farmerNeighbours == 0 then
		return
	end

	-- Wait until assignment actually produced farmlands (field density maps are loaded by the time the mission runs).
	local anyAssigned = false
	for _, neighbour in pairs(farmerNeighbours) do
		if neighbour ~= nil and neighbour.assignedFarmlands ~= nil and #neighbour.assignedFarmlands > 0 then
			anyAssigned = true
			break
		end
	end
	if not anyAssigned then
		return
	end

	local function findFarmland(farmlandId)
		for _, f in pairs(farmlands) do
			if f ~= nil and f.id == farmlandId then
				return f
			end
		end
		return nil
	end

	local convertedCount = 0
	local processedFarmlands = {}

	for _, neighbour in pairs(farmerNeighbours) do
		if neighbour ~= nil and neighbour.assignedFarmlands ~= nil then
			for _, farmlandId in ipairs(neighbour.assignedFarmlands) do
				if not processedFarmlands[farmlandId] then
					processedFarmlands[farmlandId] = true
					local farmland = findFarmland(farmlandId)
					local field = (farmland ~= nil) and farmland.field or nil
					local fieldState = (field ~= nil) and field.fieldState or nil
					local fruitIndex = (fieldState ~= nil) and fieldState.fruitTypeIndex or nil
					-- Only act on fields that actually have a (valid, non-empty) crop seeded.
					local hasCrop = fruitIndex ~= nil and fruitIndex ~= 0
						and (FruitType.UNKNOWN == nil or fruitIndex ~= FruitType.UNKNOWN)
					if hasCrop and not IAFieldwork.isFruitTypeInCharacterHarvestList(fruitIndex) then
						-- Pick a random allowed crop for this field instead of always wheat.
						local newCrop = IAFieldwork.getRandomCharacterHarvestFruitIndex(fruitIndex)
						if newCrop ~= nil and IAFieldwork.enqueueSetFieldToCropHarvestReady(field, newCrop) then
							convertedCount = convertedCount + 1
							-- Keep the neighbour's crop bookkeeping consistent with the new crop.
							if neighbour.assignedFarmlandLastCrop == nil then
								neighbour.assignedFarmlandLastCrop = {}
							end
							neighbour.assignedFarmlandLastCrop[farmlandId] = newCrop
							if IANeighbours.debug then
								local fromFt = (g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByIndex) and g_fruitTypeManager:getFruitTypeByIndex(fruitIndex)
								local fromName = (fromFt and fromFt.name) or tostring(fruitIndex)
								local toFt = (g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByIndex) and g_fruitTypeManager:getFruitTypeByIndex(newCrop)
								local toName = (toFt and toFt.name) or tostring(newCrop)
								print(
									"--- IANeighbours:normalizeAssignedFieldCropsOnFirstLoad() - " ..
									tostring(neighbour.name) .. " farmland " ..
									tostring(farmlandId) .. ": foreign crop " ..
									tostring(fromName) .. " -> " .. tostring(toName) ..
									" (harvest-ready)")
							end
						end
					end
				end
			end
		end
	end

	IANeighbours.didNormalizeAssignedFieldCropsOnFirstLoad = true
	if IANeighbours.debug then
		print("--- IANeighbours:normalizeAssignedFieldCropsOnFirstLoad() - Converted "..tostring(convertedCount).." foreign-crop field(s) to wheat (harvest-ready)")
	end
end
]=====]
function IANeighbours:updateNeighbours(dt,gameSeconds,game5Seconds)
	-- Performance guard: skip entire neighbour update loop when toggled via iaPerfToggleNeighbours
	if IANeighbours.skipNeighbourUpdate then
		return
	end
	local _timer = IANeighbours.debugPerformance and IAHelper_frameTimerStart() or nil
	local neighbourInRange = false
	local nearbySituation = nil
	local bestDistance = nil
	-- Update all initialized neighbours and check if any is in conversation range
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and type(neighbour.update) == "function" then
			neighbour:update(dt,gameSeconds,game5Seconds)
			-- Check if this neighbour is in conversation range
			--IAprintDebug("IANeighbours:updateNeighbours", neighbour.name.." distance to player: "..tostring(neighbour.distanceToPlayer))
			if g_localPlayer ~= nil and IANeighbours.conversationKeybind ~= nil then
				if neighbour.initialized and neighbour.distanceToPlayer ~= nil then
					-- Check if neighbour is in conversation range (distance < 20)
					local sit = neighbour.activeSituation
					--IAprintDebug("IANeighbours:updateNeighbours", neighbour.name.." distance to player: "..tostring(neighbour.distanceToPlayer))
					--IAprintDebug("IANeighbours:updateNeighbours", neighbour.name.." activeSituation: "..tostring(sit))
					--IAprintDebug("IANeighbours:updateNeighbours", neighbour.name.." characterVisibility: "..tostring(sit ~= nil and sit.characterVisibility or nil))
					-- Fieldwork forces characterVisibility to "no" in IASituation; when AI is paused and NPC is shown on foot (npcVisibleWhilePaused), allow conversation range like "yes"/"in_car".
					local visibilityOk = sit ~= nil and (sit.characterVisibility == "yes" or sit.characterVisibility == "in_car")
					local fieldworkOnFoot = sit ~= nil and sit.jobType ~= nil and sit.npcVisibleWhilePaused == true
					if neighbour.distanceToPlayer < 5 and sit ~= nil and (visibilityOk or fieldworkOnFoot)
						and neighbour.npcInstance ~= nil and neighbour.npcInstance.isActive then
						if bestDistance == nil or neighbour.distanceToPlayer < bestDistance then
							bestDistance = neighbour.distanceToPlayer
							neighbourInRange = true
							nearbySituation = sit
						end
						if IANeighbours.debug then
							--IAprintDebug("IANeighbours:updateNeighbours", neighbour.name.." is in range: "..tostring(neighbour.distanceToPlayer))
						end
					end
				end
			end
		end
	end
	
	-- Enable or disable conversation keybind based on whether any neighbour is in range
	--IAprintDebug("IANeighbours:updateNeighbours", "neighbourInRange: "..tostring(neighbourInRange)..", g_localPlayer:getIsInVehicle(): "..tostring(g_localPlayer:getIsInVehicle()))
	local playerIsInVehicle = g_localPlayer ~= nil and g_localPlayer.getIsInVehicle ~= nil and g_localPlayer:getIsInVehicle()
	local conversationAvailable = neighbourInRange and not playerIsInVehicle and not IANeighbours.isIncomingPhoneSessionActive()
	if conversationAvailable then
		IANeighbours:enableConversationKeybind(nearbySituation)
	else
		IANeighbours:disableConversationKeybind()
	end
	IANeighbours.refreshConversationActionEvents(conversationAvailable)
	if _timer ~= nil then
		IAHelper_frameTimerEnd(_timer, IANeighbours.frameTimeLogThresholdMs, "updateNeighbours")
	end
end



function IANeighbours:loadVehicleIdMapping()
	if g_currentMission.missionInfo.savegameDirectory == nil then
		return
	end
	local filePath = g_currentMission.missionInfo.savegameDirectory.."/IANeighbours_outbound.xml"
	
	if not fileExists(filePath) then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours:loadVehicleIdMapping", "Outbound file does not exist: "..filePath)
		end
		IANeighbours.vehicleIdMapping = {}
		return
	end
	
	local xmlFile = loadXMLFile("IANeighboursOutbound", filePath)
	
	if xmlFile == nil then
		if IANeighbours.debug then
			IAprintConsole("IANeighbours:loadVehicleIdMapping", "Failed to load outbound XML file: "..filePath)
		end
		IANeighbours.vehicleIdMapping = {}
		return
	end
	
	-- Clear existing mapping
	IANeighbours.vehicleIdMapping = {}
	
	-- Read vehicle mappings
	local rootKey = "IANeighboursOutbound"
	local vehicleIndex = 0
	while true do
		local vehicleKey = rootKey..".vehicles.vehicle("..vehicleIndex..")"
		local externalId = getXMLString(xmlFile, vehicleKey.."#externalId", nil)
		
		if externalId == nil then
			break
		end
		
		local uniqueId = getXMLString(xmlFile, vehicleKey.."#uniqueId", nil)
		if uniqueId ~= nil then
			IANeighbours.vehicleIdMapping[externalId] = uniqueId
			if IANeighbours.debug then
				--IAprintDebug("IANeighbours:loadVehicleIdMapping", "Loaded mapping: "..externalId.." -> "..uniqueId)
			end
		end
		
		vehicleIndex = vehicleIndex + 1
	end
	
	delete(xmlFile)
	
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:loadVehicleIdMapping", "Loaded "..tostring(vehicleIndex).." vehicle mappings")
	end
end

--- Load placeable ID mappings from outbound XML (mirrors loadVehicleIdMapping).
function IANeighbours:loadPlaceableIdMapping()
	if g_currentMission.missionInfo.savegameDirectory == nil then
		return
	end
	local filePath = g_currentMission.missionInfo.savegameDirectory.."/IANeighbours_outbound.xml"
	
	if not fileExists(filePath) then
		IANeighbours.placeableIdMapping = {}
		return
	end
	
	local xmlFile = loadXMLFile("IANeighboursOutbound", filePath)
	if xmlFile == nil then
		IANeighbours.placeableIdMapping = {}
		return
	end
	
	IANeighbours.placeableIdMapping = {}
	
	local rootKey = "IANeighboursOutbound"
	local placeableIndex = 0
	while true do
		local placeableKey = rootKey..".placeables.placeable("..placeableIndex..")"
		local externalId = getXMLString(xmlFile, placeableKey.."#externalId", nil)
		if externalId == nil then
			break
		end
		local uniqueId = getXMLString(xmlFile, placeableKey.."#uniqueId", nil)
		if uniqueId ~= nil then
			IANeighbours.placeableIdMapping[externalId] = uniqueId
		end
		placeableIndex = placeableIndex + 1
	end
	
	delete(xmlFile)
end
-- Get IANeighbourVehicle and its neighbour by game vehicle uniqueId
-- @param number|string uniqueId - Game vehicle uniqueId
-- @return IANeighbourVehicle|nil, IANeighbour|nil
function IANeighbours:getIANeighbourVehicleByUniqueId(uniqueId)
	if uniqueId == nil or self.neighbours == nil then
		return nil, nil
	end
	local uid = tostring(uniqueId)
	for _, neighbour in pairs(self.neighbours) do
		if neighbour ~= nil and neighbour.vehicles ~= nil then
			for _, ia_vehicle in pairs(neighbour.vehicles) do
				if ia_vehicle ~= nil and ia_vehicle.uniqueId ~= nil and tostring(ia_vehicle.uniqueId) == uid then
					return ia_vehicle, neighbour
				end
			end
		end
	end
	return nil, nil
end

-- Get uniqueId from externalId mapping
-- @param string externalId - External ID
-- @return string|nil - Unique ID if found, nil otherwise
function IANeighbours:getVehicleUniqueIdByExternalId(externalId)
	if externalId == nil or IANeighbours.vehicleIdMapping == nil then
		return nil
	end
	return IANeighbours.vehicleIdMapping[externalId]
end

-- Set vehicle ID mapping (externalId -> uniqueId)
-- @param string externalId - External ID
-- @param string uniqueId - Unique ID
function IANeighbours:setVehicleIdMapping(externalId, uniqueId)
	if externalId == nil or uniqueId == nil then
		return
	end
	if IANeighbours.vehicleIdMapping == nil then
		IANeighbours.vehicleIdMapping = {}
	end
	IANeighbours.vehicleIdMapping[externalId] = uniqueId
end

-- Get all active situations from all neighbours
-- @return table - Array of all active IASituation objects
function IANeighbours:getAllActiveSituations()
	local activeSituations = {}
	
	if IANeighbours.neighbours == nil then
		return activeSituations
	end
	
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and neighbour.activeSituation ~= nil then
			table.insert(activeSituations, neighbour.activeSituation)
		end
	end
	
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:getAllActiveSituations", "Found "..tostring(#activeSituations).." active situations")
	end
	
	return activeSituations
end

--[=====[
-- Reset farmlands to default when there is no active situation on the farmland
-- Rules:
-- - If isOwned=true and farmId is 1, do nothing (player's farmland)
-- - If isOwned=true and farmId is 99, reset it to farmId 0
function IANeighbours:resetFarmlandsToDefault()
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:resetFarmlandsToDefault", "Starting farmland reset check")
	end
	
	-- Get all active situations
	local activeSituations = self:getAllActiveSituations()
	
	-- Create a set of farmland IDs that have active situations
	local farmlandsWithActiveSituations = {}
	for _, situation in ipairs(activeSituations) do
		if situation ~= nil and situation.farmlandId ~= nil then
			farmlandsWithActiveSituations[situation.farmlandId] = true
		end
	end
	
	-- Get all farmlands
	local farmlands = g_farmlandManager:getFarmlands()
	local resetCount = 0
	
	for _, farmland in pairs(farmlands) do
		if farmland ~= nil then
			-- Check if this farmland has an active situation
			local hasActiveSituation = farmlandsWithActiveSituations[farmland.id] == true
			
			-- Only process if there's no active situation on this farmland
			if not hasActiveSituation then
				-- If isOwned=true and farmId is 1, do nothing (player's farmland)
				if farmland.isOwned == true and farmland.farmId == 1 then
					-- Do nothing, this is the player's farmland
					if IANeighbours.debug then
						--IAprintDebug("IANeighbours:resetFarmlandsToDefault", "Skipping player farmland: "..tostring(farmland.id))
					end
				-- If isOwned=true and farmId is 99, reset it to farmId 0
				elseif farmland.isOwned == true and (farmland.farmId == 99 or farmland.farmId == 2) then
					if IANeighbours.debug then
						print("--- IANeighbours:resetFarmlandsToDefault() - Resetting farmland "..tostring(farmland.id).." from farmId 99 to 0")
					end
					
					-- Reset farmland to default (farmId 0)
					g_farmlandManager:setLandOwnership(farmland.id, 0)
					farmland:setOwnerFarmId(0)
					-- NPC index is managed by IANeighbours:updateFarmlands() on the 5-second cycle.
					farmland.showOnFarmlandsScreen = true
					if farmland.field ~= nil and farmland.field.fieldState ~= nil then
						farmland.field.fieldState.ownerFarmId = 0
					end
					
					resetCount = resetCount + 1
				end
			end
		end
	end
	
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:resetFarmlandsToDefault", "Reset "..tostring(resetCount).." farmlands to default")
	end
	
	return resetCount
end

--- Count how many AI neighbours currently have an active drive situation
--- This is used to enforce the max parallel AutoDrive drives limit.
--- @return integer number of active drive situations
function IANeighbours.countActiveDriveSituations()
    local count = 0
    if IANeighbours.neighbours == nil then
        return 0
    end
    for _, neighbour in pairs(IANeighbours.neighbours) do
        local s = neighbour.activeSituation
        if s ~= nil and s.config ~= nil and s.config.type == "ia_drive" then
            count = count + 1
        end
    end
    return count
end

]=====]
--- Count active AutoDrive situations for compatibility limits.
function IANeighbours.countActiveDriveSituations()
	local count = 0
	for _, neighbour in pairs(IANeighbours.neighbours or {}) do
		local situation = neighbour.activeSituation
		if situation ~= nil and situation.config ~= nil and situation.config.type == "ia_drive" then
			count = count + 1
		end
	end
	return count
end


-- Insert a custom tab into the in-game menu paging bar (page name must match the GUI root name).
function IANeighbours.fixInGameMenu(frame,pageName,uvs,position,predicateFunc)
	local inGameMenu = g_gui.screenControllers[InGameMenu]
	local abovePrices = 0;

	if IANeighbours.debug then
		IAprintDebug("IANeighbours.fixInGameMenu", "")
		DebugUtil.printTableRecursively(inGameMenu.pagingElement)
	end

	-- remove all to avoid warnings
	for k, v in pairs({pageName}) do
		inGameMenu.controlIDs[v] = nil
	end

	for i = 1, #inGameMenu.pagingElement.elements do
		local child = inGameMenu.pagingElement.elements[i]
		if child == inGameMenu["pageStatistics"] then
			abovePrices = i;
			if IANeighbours.debug then
				IAprintDebug("IANeighbours.fixInGameMenu", "found Statistics position - "..tostring(abovePrices))
			end
		end
	end

	if abovePrices == 0 then
		abovePrices = position
	end
	
	inGameMenu[pageName] = frame
	inGameMenu.pagingElement:addElement(inGameMenu[pageName])

	inGameMenu:exposeControlsAsFields(pageName)

	for i = 1, #inGameMenu.pagingElement.elements do
		local child = inGameMenu.pagingElement.elements[i]
		if child == inGameMenu[pageName] then
			table.remove(inGameMenu.pagingElement.elements, i)
			table.insert(inGameMenu.pagingElement.elements, abovePrices, child)
			break
		end
	end

	for i = 1, #inGameMenu.pagingElement.pages do
		local child = inGameMenu.pagingElement.pages[i]
		if child.element == inGameMenu[pageName] then
			table.remove(inGameMenu.pagingElement.pages, i)
			table.insert(inGameMenu.pagingElement.pages, abovePrices, child)
			break
		end
	end

	inGameMenu.pagingElement:updateAbsolutePosition()
	inGameMenu.pagingElement:updatePageMapping()
	
	inGameMenu:registerPage(inGameMenu[pageName], position, predicateFunc)
	local iconFileName = Utils.getFilename('images/menuIcon.dds', IANeighbours.dir)
	inGameMenu:addPageTab(inGameMenu[pageName],iconFileName, GuiUtils.getUVs(uvs))
--	inGameMenu[pageName]:applyScreenAlignment()
--	inGameMenu[pageName]:updateAbsolutePosition()

	for i = 1, #inGameMenu.pageFrames do
		local child = inGameMenu.pageFrames[i]
		if child == inGameMenu[pageName] then
			table.remove(inGameMenu.pageFrames, i)
			table.insert(inGameMenu.pageFrames, abovePrices, child)
			break
		end
	end

	inGameMenu:rebuildTabList()

end




if IANeighbours.debugPerformance then
	IANeighbours:installPerformanceInstrumentation()
end

addModEventListener(IANeighbours)
