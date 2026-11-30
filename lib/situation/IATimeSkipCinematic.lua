--
-- FS25 - InteractiveNeighbours - Time-skip cinematic
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 24.10.2026
-- @Version: 1.0.0.0
--
-- R17: reusable "look at the sky while time passes" cinematic.
--
-- Used by the `check` step of `brian_data_stick` (verify the data on the stick) and reusable for
-- any other step that should skip time while the player waits:
--   * a dedicated camera is created ~50 m above the player, pitched slightly down so the horizon
--     stays visible (facing the same direction the player was looking at), then slowly orbits
--     across `opts.orbitDegrees` (default 90°) for the duration of the skip,
--   * the game's time scale is overridden to ~360x for the configured real duration
--     (`g_currentMission:setTimeScale`, the same API the base game / EasyDevControls use), and the
--     previously selected time scale is restored when the skip ends,
--   * a small screen-space overlay shows rotating, localized lines
--     ("checking the data on the stick…"), switching every few seconds,
--   * a short start cue (inventory zipper) plays when the skip becomes active and a finish cue
--     (success sound) plays when it completes — both are reused shipped samples, no new assets,
--   * an open phone shell / conversation subtitle dialog (leftover HUD from a previous step or a
--     resumed call) is hidden for the duration of the skip and restored afterwards, so it cannot
--     cover the overlay (nothing is stopped or closed — the phone flow stays intact),
--   * the whole thing is nil-safe: without a camera manager / player / overlay it falls back to
--     the plain timed check; on quest end, step change, cancel or reload everything is restored.
--
-- The overlay is drawn through the existing IAHud GameInfoDisplay hook (IAHud:draw calls
-- IATimeSkipCinematic.drawOverlay) — no second HUD system.
--
-- Determinism for tests: `IATimeSkipCinematic.active` (plus getState()) is the probe the harness
-- reads; it does not require a real, visible camera to be truthful (cameraActive reports whether
-- the engine camera was actually taken over). getState() additionally exposes `orbitDegrees` and
-- `cameraYawRad` so the harness can assert the orbit moved the camera.
--

IATimeSkipCinematic = {}

IATimeSkipCinematic.MODULE = "IATimeSkipCinematic"

--- Real seconds the skip runs when the step does not author <cinematicSeconds>.
IATimeSkipCinematic.DEFAULT_SECONDS = 8
--- Target game time scale during the skip (base-game slider values top out at 360x).
IATimeSkipCinematic.DEFAULT_TARGET_TIME_SCALE = 360
--- Camera height above the player's current position (metres).
IATimeSkipCinematic.DEFAULT_CAMERA_HEIGHT = 50
--- Seconds each overlay line stays visible before the next one rotates in.
IATimeSkipCinematic.DEFAULT_LINE_SECONDS = 2.5
--- Camera pitch (positive = looking down in FS' rotation convention) so the horizon stays in frame.
IATimeSkipCinematic.CAMERA_PITCH_RAD = math.rad(6)
--- Camera field of view (radians).
IATimeSkipCinematic.CAMERA_FOV_RAD = math.rad(60)
--- Degrees the cinematic camera slowly orbits across the duration of the skip.
IATimeSkipCinematic.DEFAULT_ORBIT_DEGREES = 90
--- Start / finish cue files (reused shipped samples) and the cue volume.
IATimeSkipCinematic.CUE_START_SOUND = "sound/inventory_zipper.ogg"
IATimeSkipCinematic.CUE_FINISH_SOUND = "sound/success_sound.ogg"
IATimeSkipCinematic.CUE_VOLUME = 0.6

--- Test/debug probe: true while a cinematic time skip is running.
IATimeSkipCinematic.active = false
--- Optional per-line i18n key fallback when g_i18n is unavailable in a headless run.
IATimeSkipCinematic.lastLineText = nil
--- Camera / time-scale bookkeeping (nil while inactive).
IATimeSkipCinematic.camera = nil
IATimeSkipCinematic.cameraBaseNode = nil
IATimeSkipCinematic.previousCamera = nil
IATimeSkipCinematic.previousTimeScale = nil
IATimeSkipCinematic.appliedTimeScale = nil
--- Runtime identity of the skip (so it can be aborted when the quest/step ends).
IATimeSkipCinematic.questId = nil
IATimeSkipCinematic.stepId = nil
--- Timing / overlay state.
IATimeSkipCinematic.elapsedSec = 0
IATimeSkipCinematic.durationSec = 0
IATimeSkipCinematic.lineSeconds = IATimeSkipCinematic.DEFAULT_LINE_SECONDS
IATimeSkipCinematic.lines = nil
IATimeSkipCinematic.lineIndex = 1
--- Number of dialogue HUD elements hidden for the overlay duration (test/debug probe).
IATimeSkipCinematic.hiddenHudCount = nil
--- Camera orbit state (slow orbit while the skip runs; nil while inactive).
IATimeSkipCinematic.baseYaw = nil
IATimeSkipCinematic.orbitDegrees = nil
IATimeSkipCinematic.orbitRad = nil
IATimeSkipCinematic.cameraYawRad = nil
--- Currently playing cue sample (nil while none).
IATimeSkipCinematic.cueSample = nil

local function debugMsg(message)
	if IAprintDebug ~= nil then
		IAprintDebug("IATimeSkipCinematic", message, nil, nil, nil)
	end
end

--- Play a short 2D cue from the mod folder (best-effort, nil-safe).
-- Modelled on IAConversation:playUiSound: resolve the file, delete any previous cue sample, then
-- create/load/play the new one and keep its handle in IATimeSkipCinematic.cueSample.
local function playCue(relativePath, volume)
	if IANeighbours == nil or IANeighbours.dir == nil or relativePath == nil or relativePath == "" then
		debugMsg("playCue() - abort (missing baseDir/relativePath)")
		return
	end
	local fileName = nil
	if Utils ~= nil and type(Utils.getFilename) == "function" then
		fileName = Utils.getFilename(relativePath, IANeighbours.dir)
	end
	if fileName == nil or fileName == "" or type(fileExists) ~= "function" or not fileExists(fileName) then
		debugMsg("playCue() - file missing: " .. tostring(fileName) .. " (rel=" .. tostring(relativePath) .. ")")
		return
	end
	local previous = IATimeSkipCinematic.cueSample
	if previous ~= nil and type(delete) == "function" then
		IAsafeCall("IATimeSkipCinematic.playCue.deletePrevious", delete, previous)
		IATimeSkipCinematic.cueSample = nil
	end
	if type(createSample) ~= "function" or type(loadSample) ~= "function" or type(playSample) ~= "function" then
		return
	end
	local sample = createSample("IATimeSkipCinematic_cue")
	if sample == nil or sample == 0 then
		debugMsg("playCue() - createSample failed")
		return
	end
	if not loadSample(sample, fileName, false) then
		debugMsg("playCue() - loadSample failed: " .. tostring(fileName))
		if type(delete) == "function" then
			IAsafeCall("IATimeSkipCinematic.playCue.deleteFailedSample", delete, sample)
		end
		return
	end
	playSample(sample, 1, volume or 1, 0, 0, 0)
	IATimeSkipCinematic.cueSample = sample
	debugMsg("playCue() - playing: sample=" .. tostring(sample) .. " file=" .. tostring(fileName) .. " vol=" .. tostring(volume or 1))
end

--- Resolve an authored overlay line: a languages/l10n_*.xml key or literal fallback text.
-- @param string text
-- @return string
local function localize(text)
	if type(text) ~= "string" or text == "" then
		return text
	end
	if g_i18n ~= nil and type(g_i18n.getText) == "function" then
		local ok, translated = IAsafeCall("IATimeSkipCinematic.localize", g_i18n.getText, g_i18n, text)
		if ok and type(translated) == "string" and translated ~= "" and translated ~= text then
			return translated
		end
	end
	return text
end

--- @return table normalized list of overlay lines (l10n keys resolved lazily in getCurrentLine)
local function normalizeLines(lines)
	local out = {}
	if type(lines) == "table" then
		for _, line in ipairs(lines) do
			if type(line) == "string" and line ~= "" then
				out[#out + 1] = line
			end
		end
	end
	if #out == 0 then
		out[1] = "ia_cinematic_checking"
	end
	return out
end

--- Player world position (x, y, z) or nil when there is no local player yet.
local function getPlayerPosition()
	if g_localPlayer ~= nil and type(g_localPlayer.getPosition) == "function" then
		local ok, x, y, z = IAsafeCall("IATimeSkipCinematic.getPlayerPosition",
			g_localPlayer.getPosition, g_localPlayer)
		if ok and tonumber(x) ~= nil then
			return x, y, z
		end
	end
	if g_cameraManager ~= nil and type(g_cameraManager.getActiveCamera) == "function" then
		local ok, cam = IAsafeCall("IATimeSkipCinematic.getPlayerPosition",
			g_cameraManager.getActiveCamera, g_cameraManager)
		if ok and cam ~= nil and cam ~= 0 and getWorldTranslation ~= nil then
			local x, y, z = getWorldTranslation(cam)
			if x ~= nil then
				return x, y, z
			end
		end
	end
	return nil
end

--- Yaw the player currently looks at (movement yaw on foot, active camera yaw otherwise).
local function getViewYaw()
	if g_localPlayer ~= nil and type(g_localPlayer.getMovementYaw) == "function" then
		local ok, yaw = IAsafeCall("IATimeSkipCinematic.getViewYaw",
			g_localPlayer.getMovementYaw, g_localPlayer)
		if ok and tonumber(yaw) ~= nil then
			return yaw
		end
	end
	if g_cameraManager ~= nil and type(g_cameraManager.getActiveCamera) == "function" and getWorldRotation ~= nil then
		local ok, cam = IAsafeCall("IATimeSkipCinematic.getViewYaw",
			g_cameraManager.getActiveCamera, g_cameraManager)
		if ok and cam ~= nil and cam ~= 0 then
			local _, rotY = getWorldRotation(cam)
			if tonumber(rotY) ~= nil then
				return rotY
			end
		end
	end
	return 0
end

--- Terrain height at (x, z) or the given fallback.
local function getGroundY(x, z, fallback)
	if g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
		local ok, y = IAsafeCall("IATimeSkipCinematic.getGroundY",
			getTerrainHeightAtWorldPos, g_terrainNode, x, 0, z)
		if ok and tonumber(y) ~= nil then
			return y
		end
	end
	return fallback or 0
end

--- Open IA dialogue HUD roots hidden while the cinematic runs (restored on stop).
-- R17 follow-up: a leftover dialogue box (stale phone call / in-world subtitle) sits in g_gui, which
-- renders above the HUD overlay, so it covered the cinematic overlay screenshot
-- (test_logs/quest_brian_data_stick_playthrough_screenshot_3.png).
IATimeSkipCinematic.hiddenDialogueHud = nil

--- Collect the open IA dialogue HUD roots (phone shell + conversation subtitle dialogs).
-- @return table list of { element = GuiElement, label = string }
local function collectDialogueHud()
	local out = {}
	local function add(element, label)
		if element == nil then
			return
		end
		-- GuiElement:setVisible is the normal API; fall back to the plain `visible` field so the
		-- helper also works for stub dialogs without a method.
		if type(element.setVisible) ~= "function" and element.visible == nil then
			return
		end
		for _, entry in ipairs(out) do
			if entry.element == element then
				return
			end
		end
		out[#out + 1] = { element = element, label = label }
	end
	local function addConversation(conv, label)
		if conv == nil or type(conv.hasSubtitleDialogOpen) ~= "function" then
			return
		end
		local ok, open = IAsafeCall("IATimeSkipCinematic.collectDialogueHud",
			conv.hasSubtitleDialogOpen, conv)
		if ok and open == true then
			add(conv.dialog, label)
		end
	end
	-- Phone shell (incoming ring layout, calling layout or the idle phone the player opened).
	if g_gui ~= nil and g_gui.currentDialog == "IAPhoneDialogGUI" and g_gui.guis ~= nil then
		local gui = g_gui.guis["IAPhoneDialogGUI"]
		local dialog = gui ~= nil and gui.target ~= nil and gui.target.dialog or nil
		add(dialog, "IAPhoneDialogGUI")
	end
	if IANeighbours == nil then
		return out
	end
	-- Live standalone phone conversation (stale call resumed from the savegame).
	addConversation(IANeighbours.activeStandalonePhoneConversation, "activeStandalonePhoneConversation")
	-- In-world subtitle dialogs of the neighbours' situations.
	for _, neighbour in pairs(IANeighbours.neighbours or {}) do
		local situation = neighbour ~= nil and neighbour.activeSituation or nil
		addConversation(situation ~= nil and situation.conversation or nil, "IAConversationDialog")
	end
	return out
end

--- Hide open dialogue HUD so it cannot cover the cinematic overlay. Nothing is stopped or closed:
--- the phone ring / dialling / conversation state is untouched and stop() restores visibility, so
--- the phone flow keeps working (R17 follow-up, cosmetic overlay defect).
--- @return number of hidden HUD elements
local function hideDialogueHud()
	if IATimeSkipCinematic.hiddenDialogueHud ~= nil then
		return #IATimeSkipCinematic.hiddenDialogueHud
	end
	local hidden = collectDialogueHud()
	for _, entry in ipairs(hidden) do
		local element = entry.element
		if type(element.setVisible) == "function" then
			IAsafeCall("IATimeSkipCinematic.hideDialogueHud", element.setVisible, element, false)
		else
			element.visible = false
		end
	end
	IATimeSkipCinematic.hiddenDialogueHud = #hidden > 0 and hidden or nil
	if #hidden > 0 then
		debugMsg("hid " .. tostring(#hidden) .. " dialogue HUD element(s) for the overlay")
	end
	return #hidden
end

--- Restore the dialogue HUD hidden by hideDialogueHud().
local function restoreDialogueHud()
	local hidden = IATimeSkipCinematic.hiddenDialogueHud
	IATimeSkipCinematic.hiddenDialogueHud = nil
	if hidden == nil then
		return
	end
	for _, entry in ipairs(hidden) do
		local element = entry.element
		if type(element.setVisible) == "function" then
			IAsafeCall("IATimeSkipCinematic.restoreDialogueHud", element.setVisible, element, true)
		else
			element.visible = true
		end
	end
end

--- Override the game's time scale, remembering the player's selected one.
local function applyTimeScale(target)
	IATimeSkipCinematic.previousTimeScale = nil
	IATimeSkipCinematic.appliedTimeScale = nil
	if g_currentMission == nil or g_currentMission.missionInfo == nil then
		return false
	end
	local missionInfo = g_currentMission.missionInfo
	IATimeSkipCinematic.previousTimeScale = tonumber(missionInfo.timeScale)
	if type(g_currentMission.setTimeScale) == "function" then
		IAsafeCall("IATimeSkipCinematic.applyTimeScale",
			g_currentMission.setTimeScale, g_currentMission, target)
	end
	-- Some hosts only apply the scale through the settings value; make sure the mission really runs
	-- at the target speed before we report the skip as active.
	if tonumber(missionInfo.timeScale) ~= target then
		missionInfo.timeScale = target
	end
	IATimeSkipCinematic.appliedTimeScale = tonumber(missionInfo.timeScale)
	return IATimeSkipCinematic.appliedTimeScale ~= nil and IATimeSkipCinematic.appliedTimeScale > 0
end

--- Restore the time scale the player selected before the skip.
local function restoreTimeScale()
	local previous = tonumber(IATimeSkipCinematic.previousTimeScale)
	if previous == nil or g_currentMission == nil or g_currentMission.missionInfo == nil then
		return
	end
	if type(g_currentMission.setTimeScale) == "function" then
		IAsafeCall("IATimeSkipCinematic.restoreTimeScale",
			g_currentMission.setTimeScale, g_currentMission, previous)
	end
	if tonumber(g_currentMission.missionInfo.timeScale) ~= previous then
		g_currentMission.missionInfo.timeScale = previous
	end
end

--- Create + activate the look-over-the-horizon camera. Best effort: returns false when the
--- engine camera API is unavailable (the time skip then still runs, just without a camera move).
function IATimeSkipCinematic:createCamera(x, y, z, yaw)
	if createCamera == nil or createTransformGroup == nil or g_cameraManager == nil then
		return false
	end
	if type(g_cameraManager.addCamera) ~= "function" or type(g_cameraManager.setActiveCamera) ~= "function" then
		return false
	end
	local okCam, camera = IAsafeCall("IATimeSkipCinematic.createCamera",
		createCamera, "IATimeSkipCamera", IATimeSkipCinematic.CAMERA_FOV_RAD, 1, 10000)
	if not okCam or camera == nil or camera == 0 then
		return false
	end
	local okBase, base = IAsafeCall("IATimeSkipCinematic.createCamera",
		createTransformGroup, "IATimeSkipCameraBase")
	if not okBase or base == nil or base == 0 then
		IAsafeCall("IATimeSkipCinematic.createCamera.deleteCamera", delete, camera)
		return false
	end
	-- Same construction as the base-game GuiTopDownCamera: a base node carries position + pitch/yaw,
	-- the camera itself is rotated 180° so it looks along the base's +Z (player's view direction).
	IAsafeCall("IATimeSkipCinematic.createCamera.setRotation", setRotation, camera, 0, math.pi, 0)
	IAsafeCall("IATimeSkipCinematic.createCamera.link", link, base, camera)
	IAsafeCall("IATimeSkipCinematic.createCamera.setBaseRotation",
		setRotation, base, IATimeSkipCinematic.CAMERA_PITCH_RAD, yaw or 0, 0)
	IAsafeCall("IATimeSkipCinematic.createCamera.setPosition", setWorldTranslation, base, x, y, z)
	if setFastShadowUpdate ~= nil then
		IAsafeCall("IATimeSkipCinematic.createCamera.setFastShadowUpdate",
			setFastShadowUpdate, camera, true)
	end
	local okAdd = IAsafeCall("IATimeSkipCinematic.createCamera.addCamera",
		g_cameraManager.addCamera, g_cameraManager, camera, nil, false)
	if not okAdd then
		IAsafeCall("IATimeSkipCinematic.createCamera.deleteBase", delete, base)
		return false
	end
	local okPrev, previous = IAsafeCall("IATimeSkipCinematic.createCamera.getActiveCamera",
		g_cameraManager.getActiveCamera, g_cameraManager)
	if okPrev then
		self.previousCamera = previous
	end
	IAsafeCall("IATimeSkipCinematic.createCamera.setActiveCamera",
		g_cameraManager.setActiveCamera, g_cameraManager, camera)
	self.camera = camera
	self.cameraBaseNode = base
	return true
end

--- Release the cinematic camera and give the view back to the player.
function IATimeSkipCinematic:destroyCamera()
	local camera = self.camera
	local base = self.cameraBaseNode
	local previous = self.previousCamera
	self.camera = nil
	self.cameraBaseNode = nil
	self.previousCamera = nil
	if camera == nil and base == nil then
		return
	end
	if g_cameraManager ~= nil then
		if previous ~= nil and type(g_cameraManager.setActiveCamera) == "function" then
			IAsafeCall("IATimeSkipCinematic.destroyCamera.restoreActiveCamera",
				g_cameraManager.setActiveCamera, g_cameraManager, previous)
		end
		if camera ~= nil and type(g_cameraManager.removeCamera) == "function" then
			IAsafeCall("IATimeSkipCinematic.destroyCamera.removeCamera",
				g_cameraManager.removeCamera, g_cameraManager, camera)
		end
	end
	if base ~= nil and delete ~= nil then
		-- The base node owns the camera as a child, so one delete removes both nodes.
		IAsafeCall("IATimeSkipCinematic.destroyCamera.deleteBase", delete, base)
	end
end

--- Start the cinematic time skip.
-- Sets the time scale, creates the orbiting look-over-the-horizon camera, hides any open dialogue
-- HUD and plays the start cue once the skip is actually active.
-- @param table opts { questId, stepId, seconds, lines, lineSeconds, targetTimeScale, cameraHeight, orbitDegrees }
-- @return boolean true when the skip took over time (camera/overlay/sound are best effort)
function IATimeSkipCinematic.start(opts)
	if IATimeSkipCinematic.active then
		return false
	end
	if g_currentMission == nil or g_currentMission.missionInfo == nil then
		return false
	end
	opts = opts or {}
	local x, y, z = getPlayerPosition()
	if x == nil then
		-- No player/camera position: the check step keeps its plain timed hold.
		debugMsg("not started (no player position)")
		return false
	end
	local seconds = tonumber(opts.seconds) or IATimeSkipCinematic.DEFAULT_SECONDS
	if seconds <= 0 then
		seconds = IATimeSkipCinematic.DEFAULT_SECONDS
	end
	local targetScale = tonumber(opts.targetTimeScale) or IATimeSkipCinematic.DEFAULT_TARGET_TIME_SCALE
	if targetScale <= 0 then
		targetScale = IATimeSkipCinematic.DEFAULT_TARGET_TIME_SCALE
	end
	local cameraHeight = tonumber(opts.cameraHeight) or IATimeSkipCinematic.DEFAULT_CAMERA_HEIGHT
	if cameraHeight <= 0 then
		cameraHeight = IATimeSkipCinematic.DEFAULT_CAMERA_HEIGHT
	end

	if not applyTimeScale(targetScale) then
		debugMsg("not started (time scale unavailable)")
		return false
	end

	IATimeSkipCinematic.questId = opts.questId
	IATimeSkipCinematic.stepId = opts.stepId
	IATimeSkipCinematic.elapsedSec = 0
	IATimeSkipCinematic.durationSec = seconds
	IATimeSkipCinematic.lineSeconds = tonumber(opts.lineSeconds) or IATimeSkipCinematic.DEFAULT_LINE_SECONDS
	if IATimeSkipCinematic.lineSeconds <= 0 then
		IATimeSkipCinematic.lineSeconds = IATimeSkipCinematic.DEFAULT_LINE_SECONDS
	end
	IATimeSkipCinematic.lines = normalizeLines(opts.lines)
	IATimeSkipCinematic.lineIndex = 1
	IATimeSkipCinematic.lastLineText = localize(IATimeSkipCinematic.lines[1])

	local groundY = getGroundY(x, z, y)
	local cameraY = (groundY or 0) + cameraHeight
	local viewYaw = getViewYaw()
	IATimeSkipCinematic.baseYaw = viewYaw
	local orbitDegrees = tonumber(opts.orbitDegrees)
	if orbitDegrees == nil then
		orbitDegrees = IATimeSkipCinematic.DEFAULT_ORBIT_DEGREES
	end
	IATimeSkipCinematic.orbitDegrees = orbitDegrees
	IATimeSkipCinematic.orbitRad = math.rad(orbitDegrees)
	IATimeSkipCinematic.cameraYawRad = viewYaw
	IATimeSkipCinematic:createCamera(x, cameraY, z, viewYaw)

	-- R17 follow-up: an open phone shell / subtitle dialogue box renders above the HUD overlay and
	-- covered the "checking the data" lines in the screenshot. Hide it for the duration of the skip
	-- (state untouched, restored in stop()).
	IATimeSkipCinematic.hiddenHudCount = hideDialogueHud()

	IATimeSkipCinematic.active = true
	-- Play the start cue only once the skip has really taken over (time scale + camera attempt).
	playCue(IATimeSkipCinematic.CUE_START_SOUND, IATimeSkipCinematic.CUE_VOLUME)
	debugMsg(string.format("started quest=%s step=%s seconds=%.1f timeScale=%s camera=%s orbitDegrees=%s",
		tostring(opts.questId), tostring(opts.stepId), seconds,
		tostring(IATimeSkipCinematic.appliedTimeScale), tostring(IATimeSkipCinematic.camera ~= nil),
		tostring(IATimeSkipCinematic.orbitDegrees)))
	return true
end

--- Stop / abort the skip: camera back to the player, previous time scale restored, overlay hidden.
-- A finish cue is played only when `reason == "finished"` (never on cancel/step_changed/quest_ended/
-- test_cleanup). The finish cue handle is kept in `cueSample` and released when the next cinematic
-- starts (playCue() deletes the previous sample) or when update() sees it stop while the skip is
-- still active; it is never deleted in the same call that starts it. Safe to call at any time
-- (also when nothing is running).
function IATimeSkipCinematic.stop(reason)
	local wasActive = IATimeSkipCinematic.active
	IATimeSkipCinematic:destroyCamera()
	restoreTimeScale()
	restoreDialogueHud()
	IATimeSkipCinematic.hiddenHudCount = nil
	IATimeSkipCinematic.active = false
	IATimeSkipCinematic.questId = nil
	IATimeSkipCinematic.stepId = nil
	IATimeSkipCinematic.elapsedSec = 0
	IATimeSkipCinematic.durationSec = 0
	IATimeSkipCinematic.lines = nil
	IATimeSkipCinematic.lineIndex = 1
	IATimeSkipCinematic.previousTimeScale = nil
	IATimeSkipCinematic.appliedTimeScale = nil
	IATimeSkipCinematic.baseYaw = nil
	IATimeSkipCinematic.orbitDegrees = nil
	IATimeSkipCinematic.orbitRad = nil
	IATimeSkipCinematic.cameraYawRad = nil
	if reason == "finished" then
		-- Start the finish cue and KEEP its handle: playSample is asynchronous, so deleting the
		-- sample here would truncate the sound. The start cue was already released by update()
		-- when it stopped playing (or is replaced here by playCue's delete-previous logic); the
		-- finish cue is released when the next cinematic starts or when update() sees it end.
		playCue(IATimeSkipCinematic.CUE_FINISH_SOUND, IATimeSkipCinematic.CUE_VOLUME)
		debugMsg("stopped (finished) - finish cue started: file="
			.. tostring(IATimeSkipCinematic.CUE_FINISH_SOUND)
			.. " sample=" .. tostring(IATimeSkipCinematic.cueSample))
	end
	if wasActive then
		debugMsg("stopped (" .. tostring(reason or "finished") .. ")")
	end
	return wasActive
end

--- True when the skip belongs to the given quest/step (nil args match anything).
function IATimeSkipCinematic.isActiveFor(questId, stepId)
	if not IATimeSkipCinematic.active then
		return false
	end
	if questId ~= nil and tostring(IATimeSkipCinematic.questId) ~= tostring(questId) then
		return false
	end
	if stepId ~= nil and tostring(IATimeSkipCinematic.stepId) ~= tostring(stepId) then
		return false
	end
	return true
end

--- The overlay line currently shown (localized).
function IATimeSkipCinematic.getCurrentLine()
	local lines = IATimeSkipCinematic.lines
	if lines == nil or #lines == 0 then
		return nil
	end
	local index = tonumber(IATimeSkipCinematic.lineIndex) or 1
	if index < 1 or index > #lines then
		index = 1
	end
	return localize(lines[index])
end

--- Remaining real seconds of the skip (0 while inactive).
function IATimeSkipCinematic.getRemainingSeconds()
	if not IATimeSkipCinematic.active then
		return 0
	end
	return math.max(0, (IATimeSkipCinematic.durationSec or 0) - (IATimeSkipCinematic.elapsedSec or 0))
end

--- 0..1 progress of the skip (0 while inactive).
function IATimeSkipCinematic.getProgress()
	local duration = tonumber(IATimeSkipCinematic.durationSec) or 0
	if not IATimeSkipCinematic.active or duration <= 0 then
		return 0
	end
	return math.max(0, math.min(1, (IATimeSkipCinematic.elapsedSec or 0) / duration))
end

--- Deterministic state snapshot for the test harness (no camera required).
function IATimeSkipCinematic.getState()
	return {
		active = IATimeSkipCinematic.active == true,
		questId = IATimeSkipCinematic.questId,
		stepId = IATimeSkipCinematic.stepId,
		elapsedSec = IATimeSkipCinematic.elapsedSec or 0,
		durationSec = IATimeSkipCinematic.durationSec or 0,
		progress = IATimeSkipCinematic.getProgress(),
		lineIndex = IATimeSkipCinematic.lineIndex,
		line = IATimeSkipCinematic.getCurrentLine(),
		previousTimeScale = IATimeSkipCinematic.previousTimeScale,
		appliedTimeScale = IATimeSkipCinematic.appliedTimeScale,
		cameraActive = IATimeSkipCinematic.camera ~= nil,
		hiddenHudCount = IATimeSkipCinematic.hiddenHudCount or 0,
		orbitDegrees = tonumber(IATimeSkipCinematic.orbitDegrees) or 0,
		cameraYawRad = tonumber(IATimeSkipCinematic.cameraYawRad) or 0,
	}
end

--- Per-frame update; `dt` is milliseconds (the same dt IANeighbours:update receives).
-- Advances the elapsed time, rotates the overlay lines, orbits the camera across the configured
-- span, releases the cue sample once it finished playing, and stops the skip when it is complete.
function IATimeSkipCinematic.update(dt)
	if not IATimeSkipCinematic.active then
		return
	end
	local dtSec = (tonumber(dt) or 0) / 1000
	IATimeSkipCinematic.elapsedSec = (IATimeSkipCinematic.elapsedSec or 0) + dtSec

	local lines = IATimeSkipCinematic.lines
	if lines ~= nil and #lines > 1 and IATimeSkipCinematic.lineSeconds > 0 then
		local index = math.floor(IATimeSkipCinematic.elapsedSec / IATimeSkipCinematic.lineSeconds) + 1
		index = ((index - 1) % #lines) + 1
		if index ~= IATimeSkipCinematic.lineIndex then
			IATimeSkipCinematic.lineIndex = index
			IATimeSkipCinematic.lastLineText = localize(lines[index])
		end
	end

	-- Slow orbit: rotate the camera base node by a progress-based yaw offset. Nil-safe: without a
	-- camera/base node the skip stays a plain timed hold (no errors, no hard dependency).
	local duration = IATimeSkipCinematic.durationSec or 0
	if duration > 0 and IATimeSkipCinematic.baseYaw ~= nil and IATimeSkipCinematic.orbitRad ~= nil then
		local progress = math.max(0, math.min(1, (IATimeSkipCinematic.elapsedSec or 0) / duration))
		local yaw = IATimeSkipCinematic.baseYaw + IATimeSkipCinematic.orbitRad * progress
		IATimeSkipCinematic.cameraYawRad = yaw
		local base = IATimeSkipCinematic.cameraBaseNode
		if base ~= nil and type(setRotation) == "function" then
			IAsafeCall("IATimeSkipCinematic.updateCameraOrbit",
				setRotation, base, IATimeSkipCinematic.CAMERA_PITCH_RAD, yaw, 0)
		end
	end

	-- Release the cue sample once it stopped playing (the start cue finishes long before the skip).
	local cue = IATimeSkipCinematic.cueSample
	if cue ~= nil and type(isSamplePlaying) == "function" then
		local okPlaying, playing = IAsafeCall("IATimeSkipCinematic.updateCue",
			isSamplePlaying, cue)
		if okPlaying and playing == false then
			if type(delete) == "function" then
				IAsafeCall("IATimeSkipCinematic.updateCue.deleteSample", delete, cue)
			end
			IATimeSkipCinematic.cueSample = nil
		end
	end

	if IATimeSkipCinematic.elapsedSec >= (IATimeSkipCinematic.durationSec or 0) then
		IATimeSkipCinematic.stop("finished")
	end
end

--- Safety net: stop the skip when its quest/step is no longer the active one (cancel, fail, reset,
--- reload, or a step advanced by another path). Called from IAQuestManager:update.
-- @param table runtimes quest manager runtimes
-- @return boolean true when the skip is (still) valid / inactive
function IATimeSkipCinematic.validateActive(runtimes)
	if not IATimeSkipCinematic.active then
		return true
	end
	local runtime = nil
	for _, candidate in ipairs(runtimes or {}) do
		if candidate ~= nil and tostring(candidate.id) == tostring(IATimeSkipCinematic.questId) then
			runtime = candidate
			break
		end
	end
	if runtime == nil or runtime.status ~= "active" then
		IATimeSkipCinematic.stop("quest_ended")
		return false
	end
	local current = nil
	if type(runtime.getCurrentStep) == "function" then
		current = runtime:getCurrentStep()
	end
	if current == nil or tostring(current.id) ~= tostring(IATimeSkipCinematic.stepId) then
		IATimeSkipCinematic.stop("step_changed")
		return false
	end
	return true
end

--- Screen-space overlay (called from IAHud:draw after the vanilla HUD).
-- @param table hud GameInfoDisplay instance (provides the pixel->screen scale helpers)
function IATimeSkipCinematic.drawOverlay(hud)
	if not IATimeSkipCinematic.active then
		return
	end
	if hud == nil or type(hud.scalePixelToScreenHeight) ~= "function" or renderText == nil then
		return
	end
	local line = IATimeSkipCinematic.getCurrentLine()
	if line == nil then
		return
	end
	local function pxToScreenH(px)
		local ok, value = IAsafeCall("IATimeSkipCinematic.drawOverlay.scaleHeight",
			hud.scalePixelToScreenHeight, hud, px)
		return ok and value or (px / 1080)
	end
	local function pxToScreenW(px)
		local ok, value = IAsafeCall("IATimeSkipCinematic.drawOverlay.scaleWidth",
			hud.scalePixelToScreenWidth, hud, px)
		return ok and value or (px / 1920)
	end

	local centerX = 0.5
	-- FS' screen-space draw origin is bottom-left: this places the caption in the lower centre
	-- (like a loading label) so it never covers the horizon the camera is looking at.
	local originY = 0.11
	local boxW = pxToScreenW(760)
	local boxH = pxToScreenH(92)
	local padY = pxToScreenH(14)
	if drawFilledRect ~= nil then
		drawFilledRect(centerX - boxW * 0.5, originY, boxW, boxH, 0.02, 0.03, 0.05, 0.55)
	end

	setTextAlignment(RenderText.ALIGN_CENTER)
	setTextColor(0.94, 0.97, 1, 1)
	setTextBold(true)
	renderText(centerX, originY + padY, pxToScreenH(26), line)
	setTextBold(false)

	local progress = IATimeSkipCinematic.getProgress()
	local remaining = math.max(0, math.ceil(IATimeSkipCinematic.getRemainingSeconds()))
	local info = string.format("%d%%  ·  %ds", math.floor(progress * 100 + 0.5), remaining)
	setTextColor(0.78, 0.84, 0.94, 1)
	renderText(centerX, originY + padY + pxToScreenH(34), pxToScreenH(16), info)

	-- Thin progress bar along the top edge of the caption box.
	if drawFilledRect ~= nil then
		local barH = pxToScreenH(4)
		local barY = originY + boxH - pxToScreenH(6)
		drawFilledRect(centerX - boxW * 0.5, barY, boxW, barH, 1, 1, 1, 0.12)
		drawFilledRect(centerX - boxW * 0.5, barY, boxW * progress, barH, 0.35, 0.75, 1, 0.9)
	end

	setTextAlignment(RenderText.ALIGN_LEFT)
	setTextColor(1, 1, 1, 1)
end

return IATimeSkipCinematic
