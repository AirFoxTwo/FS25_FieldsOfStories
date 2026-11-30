--
-- IADialogLoader.lua — dialog loading / registration helpers for Fields of Stories.
--
-- Extracted verbatim from IANeighbours.lua (entry-point split); every symbol stays an
-- IANeighbours member so all existing IANeighbours:foo(...) call sites keep working.
--
--- Open the Map Init dialog if conditions are met (map init run or mod loaded with config; dialog loaded). Can be opened on foot or in a vehicle.
-- @return boolean true if the dialog was opened
function IANeighbours.openMapInitDialog()	-- Allow opening on foot or in a vehicle. We only block when the mod is explicitly blocked.
	-- (The dialog itself can still guide the user even before outbound XML finished loading.)
	local canOpen = (not IANeighbours.BlockMod) and IANeighbours.ensureMapInitDialogLoaded()
	if not canOpen then
		return false
	end
	-- Places are already loaded from fields_of_stories_<mapId>.xml in loadData/loadMapConfiguration
	local dialog = g_gui:showDialog("IAMapInitDialogGUI")
	if dialog and dialog.target and dialog.target.setDialog then
		dialog.target:setDialog(dialog)
	end
	return dialog ~= nil
end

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
	local path = baseDir .. "lib/gui/IAMapInitDialogGUI.xml"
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
	local path = baseDir .. "lib/gui/IAMapPlacesGenDialogGUI.xml"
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
	local path = baseDir .. "lib/gui/IAMapFirstLoadTutorialDialogGUI.xml"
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

--- Register the R19 phone art: the iOS-like bezel (gui/IAPhoneTextureV2.xml -> "iaPhoneV2", slice
--- `bezel`) and the icon atlas (gui/IAPhoneIcons.xml -> "iaPhoneIcons"). Bitmap GUI elements do not get
--- modEnvironment, so the slices have to go through g_overlayManager.
--- Defensive on purpose: a failure leaves `_phoneGuiArtV2Registered` false and the phone shell keeps the
--- legacy iphone.dds art (gui/IAPhoneTexture.xml / slice iaPhone.bezel) - it never blocks the dialog.
--- @return boolean registered
function IANeighbours.ensurePhoneArtV2Registered()
	if IANeighbours._phoneGuiArtV2Registered then
		return true
	end
	if g_overlayManager == nil or g_overlayManager.addTextureConfigFile == nil or IANeighbours.dir == nil then
		return false
	end

	local function registerConfig(configFile, prefix)
		local ok, err = IAsafeCall("IADialogLoader.registerConfig", function()
			local path = Utils.getFilename(configFile, IANeighbours.dir)
			if path == nil or path == "" or not fileExists(path) then
				error("missing " .. tostring(configFile), 0)
			end
			g_overlayManager:addTextureConfigFile(path, prefix)
		end)
		if not ok then
			IAprintDebug("IANeighbours.ensurePhoneArtV2Registered",
				("texture config %s (%s) failed: %s"):format(tostring(configFile), tostring(prefix), tostring(err)),
				nil, nil, nil)
		end
		return ok == true
	end

	local bezelOk = registerConfig("lib/gui/IAPhoneTextureV2.xml", "iaPhoneV2")
	local iconsOk = registerConfig("lib/gui/IAPhoneIcons.xml", "iaPhoneIcons")
	IANeighbours._phoneGuiArtV2Registered = bezelOk and iconsOk
	IAprintDebug("IANeighbours.ensurePhoneArtV2Registered",
		("phone art v2 %s (bezel=%s icons=%s)"):format(
			IANeighbours._phoneGuiArtV2Registered and "registered" or "unavailable",
			tostring(bezelOk), tostring(iconsOk)),
		nil, nil, nil)
	return IANeighbours._phoneGuiArtV2Registered
end

--- Register shared phone dialog (tutorial-style shell; reuse for any phone-related UI).
function IANeighbours.ensurePhoneDialogLoaded()
	if g_gui == nil then
		return false
	end
	-- R19: register the v2 shell art first so the loaded XML can resolve iaPhoneV2.* / iaPhoneIcons.*
	-- slices on its first draw (falls back to the iaPhone.* slices of the legacy shell).
	IANeighbours.ensurePhoneArtV2Registered()
	if g_gui.guis ~= nil and g_gui.guis["IAPhoneDialogGUI"] ~= nil then
		return true
	end
	local baseDir = IANeighbours.dir
	if baseDir == nil then
		return false
	end

	local path = baseDir .. "lib/gui/IAPhoneDialogGUI.xml"
	local controller = IAPhoneDialogGUI.new(g_gui)
	g_gui:loadGui(path, "IAPhoneDialogGUI", controller, false)
	return g_gui.guis ~= nil and g_gui.guis["IAPhoneDialogGUI"] ~= nil
end
