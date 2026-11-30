--
-- Phone shell UI (IAPhoneDialogGUI.xml). Incoming calls store payload + ring audio until IAStartConversation opens this GUI.
-- Unanswered offers end via `IANeighbours.clearPendingIncomingPhoneOffer` (ring clip finished or `PENDING_INCOMING_PHONE_MAX_SEC`); screen refreshes if this GUI is open.
--
-- R19 / M5 (iteration 1): iOS-like shell (gui/phone_bezel_v2.dds + gui/phone_icons_v2.dds). Only the
-- look and the element layout changed - every call path (incoming ring, answer/decline, outgoing quest
-- completion call, <playerDial> quest contact button) keeps its previous behaviour.
-- R19 / M5 (iteration 3): polish pass. The contact block sits right under the status line (group
-- header left-aligned on the avatar column) and moves down while the R17 quest contact row is shown;
-- the outgoing run time moved into the upper block under the status message; both call button rows
-- are 60 px higher; "Incoming call" uses a secondary label profile (grey like the role line).
-- R19 / M5 (iteration 4): wallpaper + scrim + "materials" panels (readability on any background),
-- bigger type, no idle sentence, clickable contact rows that dial, missed-call markers, and the two
-- defect fixes: "open" is the engine dialog list instead of the stale `g_gui.currentDialog` name, and
-- ESC/back (`InputAction.MENU_BACK`) closes the shell.
-- R19 / M6: the shell became a phone with a Home screen and three apps - Phone (the unchanged contact
-- list), Social (all neighbours + one detail page with the data of the old SHIFT+F3 "story" tab) and
-- Settings (IASettings options, maintenance actions and the legacy fallback). App navigation uses a
-- back chevron top-left and ESC one level up; on Home ESC closes the shell as before, and an active
-- call layout always wins over the app screen.
-- R19 iteration 6 (last UI polish): the Home tiles stand on the bare wallpaper in a 4-column grid
-- (no header card), the Settings tile uses the gear of the atlas cell (3,1) = slice "reserved", and
-- the Social detail page is laid out from its content (layoutSocialDetail) instead of a fixed 600 px
-- card - the role wraps to 2 lines and the debug header of the fieldwork formatter is dropped.
-- R19 iteration 7: the app lists grew from 5 to 6 rows and the content panels now run down to ~32 px
-- above the idle footer (safe-area y 705 instead of 508). The contact list shows
-- "<role> · <relationship>" instead of the relationship level (the Social detail page keeps it).
-- R19 iteration 8: the fourth Home tile is "Setup" and opens the construction menu, where map places
-- are placed and removed (ConstructionFoSGUI + IAPlaceablePlacementDetector).
--
IAPhoneDialogGUI = {}
IAPhoneDialogGUI.dialog = nil

--- Single switch for the shell art. true = iOS-like v2 bezel + icon atlas (gui/phone_bezel_v2.dds,
--- gui/phone_icons_v2.dds), false = the old iphone.dds shell. When the v2 textures cannot be
--- registered (IANeighbours._phoneGuiArtV2Registered == false) the shell falls back to the old
--- 420x780 / iaPhone.bezel / old screen box automatically, whatever this switch says.
IAPhoneDialogGUI.USE_V2_ART = true

--- Shell states of the screen (layout only, no call logic).
IAPhoneDialogGUI.CALL_STATE_IDLE = "idle"
IAPhoneDialogGUI.CALL_STATE_INCOMING = "incoming"
IAPhoneDialogGUI.CALL_STATE_OUTGOING = "outgoing"

--- Contact placeholder rows defined in gui/IAPhoneDialogGUI.xml (contactRow1..N).
IAPhoneDialogGUI.CONTACT_ROWS = 6
IAPhoneDialogGUI._contactPage = 1

--- R19 / M6: the shell is a tiny iOS-like phone with a Home screen and four apps. The call layouts
--- (incoming / outgoing) still override whatever app screen is active, so every existing call path is
--- untouched; only the idle screen content is switched by the app navigation.
IAPhoneDialogGUI.SCREEN_HOME = "home"
IAPhoneDialogGUI.SCREEN_PHONE = "phone"
IAPhoneDialogGUI.SCREEN_SOCIAL = "social"
IAPhoneDialogGUI.SCREEN_SOCIAL_DETAIL = "socialDetail"
IAPhoneDialogGUI.SCREEN_SETTINGS = "settings"

--- Every screen the shell knows (used to validate showScreen and to walk ESC back one level).
IAPhoneDialogGUI.SCREENS = {
	IAPhoneDialogGUI.SCREEN_HOME,
	IAPhoneDialogGUI.SCREEN_PHONE,
	IAPhoneDialogGUI.SCREEN_SOCIAL,
	IAPhoneDialogGUI.SCREEN_SOCIAL_DETAIL,
	IAPhoneDialogGUI.SCREEN_SETTINGS,
}

--- Rows of the Social list (same 6-row pagination as the contact list) and of the Settings app.
IAPhoneDialogGUI.SOCIAL_ROWS = 6
IAPhoneDialogGUI._socialPage = 1
IAPhoneDialogGUI._socialDetailNeighbourId = nil

--- Current app screen of the shell (module state, same pattern as _contactPage: the shell has exactly
--- one controller, so the screen survives a close/reopen and is reset to Home in onOpen).
IAPhoneDialogGUI._screen = IAPhoneDialogGUI.SCREEN_HOME

---- The seven IASettings options shown by the Settings app, in menu order. `labelsField` / `indexField`
--- point into IASettings, `setter` is the very setter the old menu used (it stores the index and writes
--- settings.xml), so the phone app and the old menu cannot drift apart.
IAPhoneDialogGUI.SETTINGS_ROWS = {
	{
		id = "fieldworkCallsPerDay",
		titleKey = "ia_settings_fieldworkCallsPerDay_title",
		labelsField = "INBOUND_CALLS_PER_DAY_LABELS",
		indexField = "fieldworkCallsPerDayIndex",
		setter = "onFieldworkCallsPerDayChanged",
	},
	{
		id = "questCallsPerDay",
		titleKey = "ia_settings_questCallsPerDay_title",
		labelsField = "INBOUND_CALLS_PER_DAY_LABELS",
		indexField = "questCallsPerDayIndex",
		setter = "onQuestCallsPerDayChanged",
	},
	{
		id = "maxParallelAutoDriveDrives",
		titleKey = "ia_settings_maxParallelAutoDriveDrives_title",
		labelsField = "MAX_PARALLEL_AUTODRIVE_DRIVES_LABELS",
		indexField = "maxParallelAutoDriveDrivesIndex",
		setter = "onMaxParallelAutoDriveDrivesChanged",
	},
	{
		id = "contractMaxFieldsPerNeighbour",
		titleKey = "ia_settings_contractMaxFieldsPerNeighbour_title",
		labelsField = "CONTRACT_MAX_FIELDS_PER_NEIGHBOUR_LABELS",
		indexField = "contractMaxFieldsPerNeighbourIndex",
		setter = "onContractMaxFieldsPerNeighbourChanged",
	},
	{
		id = "voiceVolume",
		titleKey = "ia_settings_voiceVolume_title",
		labelsField = "VOICE_VOLUME_LABELS",
		indexField = "voiceVolumeIndex",
		setter = "onVoiceVolumeChanged",
	},
	{
		id = "missionOfferMode",
		titleKey = "ia_settings_missionOfferMode_title",
		labelsField = "MISSION_OFFER_MODE_LABELS",
		indexField = "missionOfferModeIndex",
		setter = "onMissionOfferModeChanged",
	},
	{
		id = "fieldworkCompletionThreshold",
		titleKey = "ia_settings_fieldworkCompletionThreshold_title",
		labelsField = "FIELDWORK_COMPLETION_THRESHOLD_LABELS",
		indexField = "fieldworkCompletionThresholdIndex",
		setter = "onFieldworkCompletionThresholdChanged",
	},
}

--- Wallpaper (R19 iteration 4): the screen background image plus a dark scrim so white text stays
--- readable on any picture. Resolution order: player override in the modSettings folder
--- (`<g_modSettingsDirectory>FS25_FIELDS_OF_STORIES/phone_wallpaper.dds`, same folder as the
--- IASettings file), then the shipped default, then a flat dark colour (no image at all).
IAPhoneDialogGUI.WALLPAPER_DEFAULT_FILE = "lib/gui/phone_wallpaper.dds"
IAPhoneDialogGUI.WALLPAPER_OVERRIDE_FILE = "FS25_FIELDS_OF_STORIES/phone_wallpaper.dds"
--- R19 fix 2: screen mask that crops the wallpaper to the bezel's real rounded opening. The file is
--- the bezel art with a transparent hole at the bezel's own baked screen (see
--- gui/phone_screen_mask_build.py), so the mask repaints the frame - inner rim included - over the
--- screen content. Missing file / flag off = the wallpaper is inset by WALLPAPER_INSET instead.
IAPhoneDialogGUI.SCREEN_MASK_FILE = "lib/gui/phone_screen_mask.dds"
IAPhoneDialogGUI.USE_SCREEN_MASK = true
--- Inset (design px, screen-relative) used when no screen mask is applied. A square inset by `d` keeps
--- its corners inside a screen corner of radius `r` while d >= r * (1 - 1/sqrt(2)); with r = 46.7 dp
--- that is 13.7 dp, so 16 dp is safe. Screen 420 x 880 -> picture (16,16) 388 x 848.
IAPhoneDialogGUI.WALLPAPER_INSET = 16
--- Absolute path forced by the test harness (readability evidence on a bright wallpaper). Never set
--- in normal play; `IATestRunner` sets it for one scenario and clears it again.
IAPhoneDialogGUI.WALLPAPER_PATH_OVERRIDE = nil
--- Contact greetings for an outgoing call from the list: conversations/<id>/hello/<n>/conversation.xml.
IAPhoneDialogGUI.CONTACT_HELLO_DIR = "conversations/%s/hello"
IAPhoneDialogGUI.CONTACT_HELLO_MAX_VARIANTS = 32

--- Refresh interval for clock + call run time (real milliseconds, see Gui:update(dt)).
IAPhoneDialogGUI.UI_REFRESH_MS = 200

local IAPhoneDialogGUI_mt = Class(IAPhoneDialogGUI, DialogElement)

function IAPhoneDialogGUI.new(target)
	local self = DialogElement.new(target, IAPhoneDialogGUI_mt)
	return self
end

function IAPhoneDialogGUI:setDialog(dialog)
	self.dialog = dialog
end

--------------------------------------------------------------------------------
-- small local helpers
--------------------------------------------------------------------------------

--- Element by XML id with the same fallback the existing code used.
-- @param table self
-- @param string id
-- @return table|nil
local function getElement(self, id)
	local element = self[id]
	if element == nil and type(self.getDescendantById) == "function" then
		element = self:getDescendantById(id)
	end
	return element
end

--- Localized text with a hard fallback (the engine returns the key when it is missing).
-- @param string key
-- @param string fallback
-- @return string
local function l10nText(key, fallback)
	if g_i18n ~= nil and type(g_i18n.getText) == "function" then
		local text = g_i18n:getText(key)
		if text ~= nil and text ~= "" and text ~= key then
			return text
		end
	end
	return fallback
end

local function setVisibleIfPresent(element, visible)
	if element ~= nil and type(element.setVisible) == "function" then
		element:setVisible(visible == true)
	end
end

local function setTextIfPresent(element, text)
	if element == nil or type(element.setText) ~= "function" then
		return
	end
	element:setText(text ~= nil and tostring(text) or "")
end

local function applyProfileIfPresent(self, id, profileName)
	local element = getElement(self, id)
	if element ~= nil and type(element.applyProfile) == "function" then
		element:applyProfile(profileName)
	end
end

--------------------------------------------------------------------------------
-- R19 iteration 2: layout probe (diagnostic aid, off by default)
--------------------------------------------------------------------------------

--- Logs the measured rectangles of the shell elements whenever a screen state is applied.
--- Absolute values are only valid after `updateAbsolutePosition()` (FS runs it in the draw pass),
--- so the probe calls it explicitly. Numbers are reference pixels of the 1920x1080 GUI design
--- space (= the `px` values of gui/IAPhoneDialogGUI.xml) and, additionally, relative to the
--- bezel element with a top-down y axis - the axis gui/phone_bezel_v2_spec.md uses.
IAPhoneDialogGUI.DEBUG_LAYOUT = false

--- Additionally dumps the whole element tree with its measured boxes (diagnostic only).
IAPhoneDialogGUI.DEBUG_LAYOUT_TREE = false

local LAYOUT_PROBE_IDS = {
	"dialogElement", "phoneFrameElement", "phoneScreenElement", "statusBarElement",
	"statusBandElement",
	"statusTimeElement", "statusSignalElement", "statusBatteryElement", "safeAreaElement",
	"wallpaperFallbackElement", "wallpaperElement", "wallpaperScrimElement", "screenMaskElement",
	"titleElement", "subtitleElement", "messageElement", "contactsBlockElement",
	"contactsHeaderElement", "contactRow1", "contactAvatar1", "contactName1", "contactMeta1",
	"contactMissed1", "contactIcon1", "contactChevron1", "contactSeparator1", "contactRow5",
	"contactRow6", "contactSeparator5", "contactsPagingRow", "contactsPrevButton", "closeButton",
	"appBackButton", "homeScreenElement", "homeTile1", "homeTile2", "homeTile3", "homeTile4",
	"socialScreenElement", "socialListPanel", "socialRow1", "socialRow5", "socialRow6",
	"socialDetailScreenElement", "socialDetailPanel", "socialDetailProgressBg", "socialDetailProgressFill",
	"settingsScreenElement", "settingsPanel", "settingsRow1", "settingsRow5", "settingsAdvancedButton",
	"footerPanelElement", "callRuntimeElement", "callDockElement", "callButtonRow", "declineButton",
	"answerButton", "declineCaptionElement", "hangupRow", "hangupButton",
}

--- Design-space size of the GUI: the height is always 1080 reference px, the width follows the
--- screen aspect (3440x1440 => 2580). absPosition/absSize are normalised per screen axis, so both
--- factors are needed to turn them back into the `px` values of the XML.
--- @return number designW, number designH
local function guiDesignSize()
	local width = tonumber(g_screenWidth) or 0
	local height = tonumber(g_screenHeight) or 0
	if width > 0 and height > 0 then
		return 1080 * (width / height), 1080
	end
	return 1920, 1080
end

--- @param table|nil element
--- @return number|nil x, y (bottom-left origin), w, h in GUI design px
local function probeRect(element)
	if element == nil or element.absPosition == nil or element.absSize == nil then
		return nil
	end
	if type(element.updateAbsolutePosition) == "function" then
		IAsafeCall("IAPhoneDialogGUI.updateElementPosition", element.updateAbsolutePosition, element)
	end
	local designW, designH = guiDesignSize()
	local ap, as = element.absPosition, element.absSize
	return ap[1] * designW, ap[2] * designH, as[1] * designW, as[2] * designH
end

--- <margin> is left, top, right, bottom (FS order) and stored normalised per axis.
local function formatMargin(margin)
	if type(margin) ~= "table" then
		return "nil"
	end
	local designW, designH = guiDesignSize()
	local scale = { designW, designH, designW, designH }
	local parts = {}
	for i = 1, #margin do
		parts[#parts + 1] = string.format("%.1f", (tonumber(margin[i]) or 0) * (scale[i] or designW))
	end
	return table.concat(parts, "/")
end

--- @param string tag
function IAPhoneDialogGUI:logLayoutProbe(tag)
	if IAPhoneDialogGUI.DEBUG_LAYOUT ~= true then
		return
	end
	local bx, by, _, bh = probeRect(getElement(self, "dialogElement"))
	for _, id in ipairs(LAYOUT_PROBE_IDS) do
		local element = getElement(self, id)
		local x, y, w, h = probeRect(element)
		if x ~= nil then
			IAprintDebug("IAPhoneDialogGUI:logLayoutProbe", string.format(
				"[PHONE_LAYOUT] %s %s | dp x=%.1f y=%.1f w=%.1f h=%.1f | bezel x=%.1f topDownY=%.1f w=%.1f h=%.1f | margin=%s",
				tostring(tag), id, x, y, w, h,
				x - (bx or 0), ((by or 0) + (bh or 0)) - (y + h), w, h,
				formatMargin(element.margin)))
			-- Same numbers as a structured event: the harness log keeps phone/* events even though it
			-- filters plain debug-log lines.
			if IATestRunner ~= nil and type(IATestRunner.emit) == "function" then
				IATestRunner.emit("phone", "layout", {
					tag = tostring(tag), element = id,
					dpX = string.format("%.1f", x), dpY = string.format("%.1f", y),
					dpW = string.format("%.1f", w), dpH = string.format("%.1f", h),
					bezelX = string.format("%.1f", x - (bx or 0)),
					bezelTopDownY = string.format("%.1f", ((by or 0) + (bh or 0)) - (y + h)),
					bezelW = string.format("%.1f", w), bezelH = string.format("%.1f", h),
				})
			end
		else
			IAprintDebug("IAPhoneDialogGUI:logLayoutProbe", string.format("[PHONE_LAYOUT] %s %s | element missing", tostring(tag), id))
		end
	end
	if IAPhoneDialogGUI.DEBUG_LAYOUT_TREE == true then
		self:logLayoutTree(tag)
	end
end

--- Recursive dump of the loaded element tree (diagnostic only, needs DEBUG_LAYOUT_TREE).
--- The child container is called `elements` in the FS25 GUI (older builds: `children`), so both are
--- tried and the used key is logged once.
--- @param string tag
function IAPhoneDialogGUI:logLayoutTree(tag)
	if IAPhoneDialogGUI._layoutTreeDumped == true then
		return
	end
	IAPhoneDialogGUI._layoutTreeDumped = true
	local bx, by, _, bh = probeRect(getElement(self, "dialogElement"))
	local function walk(element, depth)
		if element == nil or depth > 4 then
			return
		end
		local x, y, w, h = probeRect(element)
		if x ~= nil then
			IAprintDebug("walk", string.format("[PHONE_TREE] %s %s%s | bezel x=%.1f topDownY=%.1f w=%.1f h=%.1f visible=%s",
				tostring(tag), string.rep("  ", depth), tostring(element.id or "?"),
				x - (bx or 0), ((by or 0) + (bh or 0)) - (y + h), w, h,
				tostring(element.visible)))
		end
		local list = nil
		for _, key in ipairs({ "elements", "children", "childElements" }) do
			if type(element[key]) == "table" and #element[key] > 0 then
				list = element[key]
				if depth == 0 then
					IAprintDebug("walk", string.format("[PHONE_TREE] %s child container = %s (%d)", tostring(tag), key, #list))
				end
				break
			end
		end
		if list == nil then
			if depth == 0 then
				IAprintDebug("walk", "[PHONE_TREE] " .. tostring(tag) .. " no child container found")
			end
			return
		end
		for i = 1, #list do
			walk(list[i], depth + 1)
		end
	end
	walk(getElement(self, "dialogElement"), 0)
end

--- Neighbour (IANeighbour) behind an id, same lookup `IANeighbours.answerIncomingPhoneFromPayload` uses.
-- @param number|string|nil id
-- @return table|nil
local function findNeighbourById(id)
	if id == nil or IANeighbours == nil or type(IANeighbours.neighbours) ~= "table" then
		return nil
	end
	local neighbour = IANeighbours.neighbours[id]
	if neighbour ~= nil and tonumber(neighbour.id) == tonumber(id) then
		return neighbour
	end
	for _, n in pairs(IANeighbours.neighbours) do
		if type(n) == "table" and tonumber(n.id) == tonumber(id) then
			return n
		end
	end
	return nil
end

--------------------------------------------------------------------------------
-- R19: shell art variant (v2 bezel + icon atlas, legacy iphone.dds as fallback)
--------------------------------------------------------------------------------

--- True when the v2 art is switched on AND its textures are registered with g_overlayManager.
-- Retries the registration once (e.g. when the phone opens before the first map-load registration).
-- @return boolean
function IAPhoneDialogGUI.isV2ArtActive()
	if IAPhoneDialogGUI.USE_V2_ART ~= true or IANeighbours == nil then
		return false
	end
	if IANeighbours._phoneGuiArtV2Registered ~= true
		and type(IANeighbours.ensurePhoneArtV2Registered) == "function" then
		IANeighbours.ensurePhoneArtV2Registered()
	end
	return IANeighbours._phoneGuiArtV2Registered == true
end

--- Swap the shell profiles: v2 (460x920, slice iaPhoneV2.bezel, screen box 20/20 420x880, safe area
--- 14/54 392x797) or the old (420x780, slice iaPhone.bezel, old screen box). Also toggles atlas icons
--- vs. RoundCorner circles.
-- Idempotent (applyProfile only re-reads the profile), so it is safe to call on every open.
-- @return boolean v2Active
function IAPhoneDialogGUI:applyArtVariant()
	local v2Active = IAPhoneDialogGUI.isV2ArtActive()
	local changed = self._artVariantApplied ~= true or self._artVariantIsV2 ~= v2Active
	self._artVariantApplied = true
	self._artVariantIsV2 = v2Active

	applyProfileIfPresent(self, "dialogElement", v2Active and "ia_phone_dialogBg" or "ia_phone_dialogBgLegacy")
	applyProfileIfPresent(self, "phoneFrameElement", v2Active and "ia_phone_frameInner" or "ia_phone_frameInnerLegacy")
	applyProfileIfPresent(self, "phoneScreenElement", v2Active and "ia_phone_screenArea" or "ia_phone_screenAreaLegacy")
	applyProfileIfPresent(self, "safeAreaElement", v2Active and "ia_phone_safeArea" or "ia_phone_safeAreaLegacy")

	-- The legacy bezel has a transparent notch area, the status band would sit on the frame there.
	setVisibleIfPresent(getElement(self, "statusBarElement"), v2Active)
	-- Header "materials" panel belongs to the translucent v2 look (legacy keeps its flat screen).
	setVisibleIfPresent(getElement(self, "headerPanelElement"), v2Active)
	self:refreshContactIcons(v2Active)

	if changed then
		IAprintDebug("IAPhoneDialogGUI:applyArtVariant",
			string.format("phone shell art = %s", v2Active and "v2 (460x920, iaPhoneV2.bezel)" or "legacy (420x780, iaPhone.bezel)"),
			nil, nil, nil)
	end
	return v2Active
end

--- Contact glyphs / call icons / chevrons / app tile glyphs only exist in the v2 icon atlas.
-- @param boolean v2Active
function IAPhoneDialogGUI:refreshContactIcons(v2Active)
	for i = 1, IAPhoneDialogGUI.CONTACT_ROWS do
		setVisibleIfPresent(getElement(self, "contactIcon" .. i), v2Active)
		setVisibleIfPresent(getElement(self, "contactChevron" .. i), v2Active)
		setVisibleIfPresent(getElement(self, "socialChevron" .. i), v2Active)
	end
	for i = 1, 4 do
		-- Home app tile glyphs are atlas slices as well (no new asset, see the XML header comment).
		setVisibleIfPresent(getElement(self, "homeTileGlyph" .. i), v2Active)
	end
	setVisibleIfPresent(getElement(self, "appBackChevron"), v2Active)
	setVisibleIfPresent(getElement(self, "settingsAdvancedChevron"), v2Active)
	setVisibleIfPresent(getElement(self, "acceptIconElement"), v2Active)
	setVisibleIfPresent(getElement(self, "declineIconElement"), v2Active)
	setVisibleIfPresent(getElement(self, "hangupIconElement"), v2Active)
	-- Without the atlas the round look comes from the RoundCorner circles (see gui/IAPhoneDialogGUI.xml).
	setVisibleIfPresent(getElement(self, "acceptCircleElement"), not v2Active)
	setVisibleIfPresent(getElement(self, "declineCircleElement"), not v2Active)
	setVisibleIfPresent(getElement(self, "hangupCircleElement"), not v2Active)
end

--------------------------------------------------------------------------------
-- R19 iteration 4: wallpaper + scrim (readability on any background)
--------------------------------------------------------------------------------

--- Resolve the wallpaper image: modSettings override first, then the shipped default.
--- Both paths are probed with `fileExists`; a missing/broken file is not an error (flat colour).
--- @return string|nil path, string source (for the debug log)
function IAPhoneDialogGUI.resolveWallpaperPath()
	if IAPhoneDialogGUI.WALLPAPER_PATH_OVERRIDE ~= nil and IAPhoneDialogGUI.WALLPAPER_PATH_OVERRIDE ~= "" then
		local forced = IAPhoneDialogGUI.WALLPAPER_PATH_OVERRIDE
		local ok, exists = IAsafeCall("IAPhoneDialogGUI.checkForcedWallpaper", fileExists, forced)
		if ok and exists == true then
			return forced, "test override"
		end
	end
	if g_modSettingsDirectory ~= nil and g_modSettingsDirectory ~= "" then
		local override = g_modSettingsDirectory .. IAPhoneDialogGUI.WALLPAPER_OVERRIDE_FILE
		local ok, exists = IAsafeCall("IAPhoneDialogGUI.checkWallpaperOverride", fileExists, override)
		if ok and exists == true then
			return override, "modSettings override"
		end
	end
	if IANeighbours ~= nil and IANeighbours.dir ~= nil and type(Utils.getFilename) == "function" then
		local defaultPath = Utils.getFilename(IAPhoneDialogGUI.WALLPAPER_DEFAULT_FILE, IANeighbours.dir)
		if defaultPath ~= nil and defaultPath ~= "" then
			local ok, exists = IAsafeCall("IAPhoneDialogGUI.checkDefaultWallpaper", fileExists, defaultPath)
			if ok and exists == true then
				return defaultPath, "mod default"
			end
		end
	end
	return nil, "flat colour (no wallpaper file)"
end

--- Resolve the screen mask image (`gui/phone_screen_mask.dds`, R19 fix 2): the bezel art with a
--- transparent hole at the bezel's own opening. Optional - when the file is missing the wallpaper is
--- inset instead.
--- @return string|nil path
function IAPhoneDialogGUI.resolveScreenMaskPath()
	if IANeighbours == nil or IANeighbours.dir == nil or type(Utils.getFilename) ~= "function" then
		return nil
	end
	local path = Utils.getFilename(IAPhoneDialogGUI.SCREEN_MASK_FILE, IANeighbours.dir)
	if path == nil or path == "" then
		return nil
	end
	local ok, exists = IAsafeCall("IAPhoneDialogGUI.checkWallpaperFile", fileExists, path)
	if ok and exists == true then
		return path
	end
	return nil
end

--- Paint `wallpaperElement` (the image overlay behind every other screen element). The dark scrim
--- above it is a static XML element, so readability never depends on the picture.
--- Result is logged once per path change; a broken file leaves the flat colour in place.
--- R19 fix 2: the picture must not show over the frame. With `gui/phone_screen_mask.dds` the wallpaper
--- stays full-size and the mask repaints the frame (inner rim included) on top of it, cropping the
--- picture exactly on the bezel's own inner arc; without the mask the wallpaper profile is inset by
--- IAPhoneDialogGUI.WALLPAPER_INSET px on every side.
--- @return boolean imageApplied
function IAPhoneDialogGUI:applyWallpaper()
	local element = getElement(self, "wallpaperElement")
	if element == nil or type(element.overlay) ~= "table" then
		return false
	end
	-- The legacy shell (USE_V2_ART off / v2 textures missing) has a smaller screen box (348 x 568):
	-- the 420 x 880 wallpaper would spill outside it, so the old baked-screen look is kept there.
	if self._artVariantIsV2 ~= true then
		setVisibleIfPresent(getElement(self, "wallpaperFallbackElement"), false)
		setVisibleIfPresent(getElement(self, "wallpaperScrimElement"), false)
		setVisibleIfPresent(getElement(self, "screenMaskElement"), false)
		setVisibleIfPresent(element, false)
		return false
	end
	setVisibleIfPresent(getElement(self, "wallpaperFallbackElement"), true)
	setVisibleIfPresent(getElement(self, "wallpaperScrimElement"), true)

	-- Screen mask first: it decides whether the picture may use the full screen size.
	local maskPath = IAPhoneDialogGUI.USE_SCREEN_MASK and IAPhoneDialogGUI.resolveScreenMaskPath() or nil
	local maskElement = getElement(self, "screenMaskElement")
	local maskApplied = false
	if maskPath ~= nil and maskElement ~= nil and type(maskElement.overlay) == "table" then
		local maskOverlay = maskElement.overlay
		if maskOverlay.uvs == nil then
			maskOverlay.uvs = { 0, 0, 1, 1 }
		end
		if maskOverlay.color == nil then
			maskOverlay.color = { 1, 1, 1, 1 }
		end
		if self._screenMaskPath ~= maskPath or maskOverlay.overlay == nil then
			local ok = IAsafeCall("IAPhoneDialogGUI.createScreenMaskOverlay",
				GuiOverlay.createOverlay, maskOverlay, maskPath)
			if not ok then
				maskOverlay.overlay = nil
			end
			self._screenMaskPath = maskPath
		end
		maskApplied = maskOverlay.overlay ~= nil
	end
	setVisibleIfPresent(maskElement, maskApplied)
	local wantedProfile = maskApplied and "ia_phone_wallpaper" or "ia_phone_wallpaperInset"
	if self._wallpaperProfileName ~= wantedProfile then
		-- Switch the geometry BEFORE the picture overlay is (re)created: applyProfile resets the
		-- element state, so the overlay has to be built afterwards. The scrim follows the same rect,
		-- otherwise a full-size picture would keep an unscrimmed ring around an inset scrim.
		applyProfileIfPresent(self, "wallpaperElement", wantedProfile)
		applyProfileIfPresent(self, "wallpaperScrimElement",
			maskApplied and "ia_phone_wallpaperScrim" or "ia_phone_wallpaperScrimInset")
		self._wallpaperProfileName = wantedProfile
		self._wallpaperPath = nil
		self._wallpaperLogPath = nil
	end

	local path, source = IAPhoneDialogGUI.resolveWallpaperPath()
	local overlay = element.overlay
	if overlay.uvs == nil then
		overlay.uvs = { 0, 0, 1, 1 }
	end
	if overlay.color == nil then
		overlay.color = { 1, 1, 1, 1 }
	end
	if path ~= nil and (self._wallpaperPath ~= path or overlay.overlay == nil) then
		local ok = IAsafeCall("IAPhoneDialogGUI.createWallpaperOverlay",
			GuiOverlay.createOverlay, overlay, path)
		if not ok then
			overlay.overlay = nil
		end
	end
	if path == nil then
		overlay.overlay = nil
	end
	local applied = overlay.overlay ~= nil
	-- No image: the flat dark fill of the profile stays visible (never a white screen).
	setVisibleIfPresent(element, applied)
	local fit = maskApplied and "mask" or ("inset d=%d"):format(IAPhoneDialogGUI.WALLPAPER_INSET)
	local logKey = tostring(path or "<none>") .. "|" .. fit
	if IAPhoneDialogGUI._wallpaperLogPath ~= logKey then
		IAPhoneDialogGUI._wallpaperLogPath = logKey
		self._wallpaperPath = path
		local message = string.format("phone wallpaper = %s (%s) fit=%s%s", tostring(path or "none"), source,
			fit, applied and "" or " - flat colour fallback")
		if IANeighbours ~= nil and type(IANeighbours.logPhoneShell) == "function" then
			IANeighbours.logPhoneShell("IAPhoneDialogGUI:applyWallpaper", message)
		else
			IAprintDebug("IAPhoneDialogGUI:applyWallpaper", message, nil, nil, nil)
		end
	end
	return applied
end

--------------------------------------------------------------------------------
-- R19: status band, call run time, contact placeholder list
--------------------------------------------------------------------------------

--- In-game clock "HH:MM" (empty while no mission environment exists).
-- @return string
function IAPhoneDialogGUI.formatIngameClock()
	local environment = g_currentMission ~= nil and g_currentMission.environment or nil
	if environment == nil then
		return ""
	end
	local hour = tonumber(environment.currentHour)
	local minute = tonumber(environment.currentMinute)
	if hour == nil or minute == nil then
		return ""
	end
	return string.format("%02d:%02d", math.floor(hour), math.floor(minute))
end

--- Status band clock (signal + battery are static decorations in the XML).
function IAPhoneDialogGUI:refreshStatusBar()
	local element = getElement(self, "statusTimeElement")
	if element == nil then
		return
	end
	local text = IAPhoneDialogGUI.formatIngameClock()
	if self._statusClockText ~= text then
		self._statusClockText = text
		element:setText(text)
	end
end

--- "mm:ss" since the outgoing call started dialling (`IANeighbours._wallClockSec`).
function IAPhoneDialogGUI:refreshCallRuntime()
	local element = getElement(self, "callRuntimeElement")
	if element == nil then
		return
	end
	local text = ""
	local payload = IANeighbours ~= nil and IANeighbours._outgoingCallPayload or nil
	if payload ~= nil and payload.startedWallClockSec ~= nil then
		local elapsed = (IANeighbours._wallClockSec or 0) - (tonumber(payload.startedWallClockSec) or 0)
		if elapsed < 0 then
			elapsed = 0
		end
		text = string.format("%02d:%02d", math.floor(elapsed / 60), math.floor(elapsed % 60))
	end
	if self._callRuntimeText ~= text then
		self._callRuntimeText = text
		element:setText(text)
	end
end

--- Neighbours for the contact list: neighbours with an unanswered call first (newest first), then
--- the previously used order (alphabetical by name), de-duplicated (the table is keyed by id AND
--- iterated with pairs in IANeighbours).
--- @return table array of IANeighbour
function IAPhoneDialogGUI.collectPhoneContacts()
	local contacts = {}
	if IANeighbours == nil or type(IANeighbours.neighbours) ~= "table" then
		return contacts
	end
	local seen = {}
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if type(neighbour) == "table" and neighbour.name ~= nil and tostring(neighbour.name) ~= "" then
			local key = neighbour.id ~= nil and tostring(neighbour.id) or tostring(neighbour.name)
			if seen[key] ~= true then
				seen[key] = true
				contacts[#contacts + 1] = neighbour
			end
		end
	end
	table.sort(contacts, function(a, b)
		local aMissed = IANeighbours.hasMissedCall ~= nil and IANeighbours.hasMissedCall(a) or false
		local bMissed = IANeighbours.hasMissedCall ~= nil and IANeighbours.hasMissedCall(b) or false
		if aMissed ~= bMissed then
			return aMissed
		end
		if aMissed and bMissed then
			local aAt = tonumber(a.missedCallAtWallClock) or 0
			local bAt = tonumber(b.missedCallAtWallClock) or 0
			if aAt ~= bAt then
				return aAt > bAt
			end
		end
		return string.lower(tostring(a.name)) < string.lower(tostring(b.name))
	end)
	return contacts
end

--- "<Role> · <Relationship type>" line of one contact row.
--- R19 iteration 7: the relationship type (Known, Friend, Family Member, ...) replaces the former
--- "Level N" - the Social detail page keeps the level and the points bar. The label is resolved with
--- IAMapInitDialogGUI.getRelationshipDisplayText (the localized `gui_relationship_*` text of the old
--- story tab); the raw neighbour.relationship is the fallback when that module is unavailable.
-- @param table contact IANeighbour
-- @return string
local function formatContactMeta(contact)
	local parts = {}
	if contact.role ~= nil and tostring(contact.role) ~= "" then
		parts[#parts + 1] = tostring(contact.role)
	end
	local relationship = nil
	if IAMapInitDialogGUI ~= nil and type(IAMapInitDialogGUI.getRelationshipDisplayText) == "function" then
		local ok, text = IAsafeCall("IAPhoneDialogGUI.getRelationshipDisplayText",
			IAMapInitDialogGUI.getRelationshipDisplayText, contact)
		if ok and text ~= nil then
			local s = tostring(text):gsub("^%s+", ""):gsub("%s+$", "")
			if s ~= "" and s ~= "-" then
				relationship = s
			end
		end
	end
	if relationship == nil and contact.relationship ~= nil then
		local raw = tostring(contact.relationship):gsub("^%s+", ""):gsub("%s+$", "")
		if raw ~= "" then
			relationship = raw
		end
	end
	if relationship ~= nil then
		parts[#parts + 1] = relationship
	end
	return table.concat(parts, " · ")
end

--- Paint the paginated contact list. Rows are clickable (Button in the XML) and start a call:
--- a missed call shows the red "missed call" line instead of the role/level line and puts the
--- contact on top of the list (see collectPhoneContacts).
function IAPhoneDialogGUI:refreshContactsList()
	local block = getElement(self, "contactsBlockElement")
	if block == nil or block.visible == false then
		return
	end
	local contacts = IAPhoneDialogGUI.collectPhoneContacts()
	local rows = IAPhoneDialogGUI.CONTACT_ROWS
	local pages = math.max(1, math.ceil(#contacts / rows))
	local page = math.min(math.max(IAPhoneDialogGUI._contactPage or 1, 1), pages)
	IAPhoneDialogGUI._contactPage = page
	local first = (page - 1) * rows
	-- Row index -> neighbour, so a click handler only knows "row i" from the XML.
	self._contactRows = {}

	for i = 1, rows do
		local row = getElement(self, "contactRow" .. i)
		local contact = contacts[first + i]
		if contact ~= nil then
			self._contactRows[i] = contact
		end
		if row ~= nil then
			row:setVisible(contact ~= nil)
			if contact ~= nil then
				setTextIfPresent(getElement(self, "contactName" .. i), tostring(contact.name))
				local missed = IANeighbours ~= nil and IANeighbours.hasMissedCall ~= nil
					and IANeighbours.hasMissedCall(contact) or false
				setTextIfPresent(getElement(self, "contactMeta" .. i), formatContactMeta(contact))
				setVisibleIfPresent(getElement(self, "contactMeta" .. i), not missed)
				-- Red "missed call" line replaces the meta line while the marker is set.
				setVisibleIfPresent(getElement(self, "contactMissed" .. i), missed)
				setTextIfPresent(getElement(self, "contactMissed" .. i),
					l10nText("gui_phone_missed_call", "Missed call"))
			end
		end
	end

	setVisibleIfPresent(getElement(self, "contactsEmptyElement"), #contacts == 0)
	setVisibleIfPresent(getElement(self, "contactsPagingRow"), pages > 1)
	setTextIfPresent(getElement(self, "contactsPageLabel"),
		string.format(l10nText("gui_phone_page_indicator", "%s / %s"), tostring(page), tostring(pages)))
end

--------------------------------------------------------------------------------
-- R19 / M6: app screens (Home / Phone / Social / Settings)
--------------------------------------------------------------------------------

--- Text helper: first `maxLines` lines of a multi-line string, with an ellipsis line when it had to cut.
-- @param string|nil text
-- @param number maxLines
-- @return string
local function limitedLines(text, maxLines)
	if text == nil then
		return ""
	end
	local lines = {}
	for line in string.gmatch(tostring(text), "[^\n]+") do
		if #lines >= maxLines then
			lines[#lines + 1] = "..."
			break
		end
		lines[#lines + 1] = line
	end
	return table.concat(lines, "\n")
end

--- Drop the debug header of IAMapInitDialogGUI.formatFieldworkSchedule.
--- The old SHIFT+F3 "story" tab prints "Day -  |  Call time -  |  Rings: 0 / 3  |  Not answered yet
--- |  AI fallback: no" above the plan rows. The Social detail page shows the plan only, so that line
--- (the one carrying the ring counter) is removed here instead of changing the shared formatter.
-- @param string|nil text
-- @return string
local function stripFieldworkDebugHeader(text)
	if type(text) ~= "string" or text == "" then
		return ""
	end
	local lines = {}
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		lines[#lines + 1] = line
	end
	local first = lines[1]
	if first ~= nil
		and (string.find(first, "Rings:", 1, true) ~= nil or string.find(first, "AI fallback:", 1, true) ~= nil)
	then
		table.remove(lines, 1)
	end
	return table.concat(lines, "\n")
end

--- Rough number of wrapped lines of one text block. The engine wraps the text itself (textMaxWidth) and
--- clamps it to textMaxNumLines; the detail page only needs a close-enough height to place the next
--- block below it. 0.46 em per character is a deliberately conservative average advance of the UI font
--- (measured on the old fixed layout: a 69-character line filled the 360 px body column at 12 px).
-- @param string|nil text
-- @param number width available width in safe-area px
-- @param number textSize px
-- @param number|nil maxLines same clamp the profile uses (textMaxNumLines)
-- @return number lines
local function estimateTextLines(text, width, textSize, maxLines)
	if type(text) ~= "string" or text == "" then
		return 0
	end
	local perLine = math.max(1, math.floor(width / (textSize * 0.46)))
	local count = 0
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		count = count + math.max(1, math.ceil(#line / perLine))
	end
	if maxLines ~= nil then
		count = math.min(count, maxLines)
	end
	return count
end

--- Move (and optionally resize) one block of the Social detail page. Every block profile is anchored
--- top-left, so y counts down from the panel top and has to be applied negated. GuiElement:setPosition /
--- setSize take normalised values (0..1 per screen axis, see probeRect), the arguments here are design px.
-- @param table self
-- @param string id
-- @param number x
-- @param number y distance below the panel top
-- @param number|nil width
-- @param number|nil height
-- @return table|nil element
local function placeBlock(self, id, x, y, width, height)
	local element = getElement(self, id)
	if element == nil or type(element.setPosition) ~= "function" then
		return nil
	end
	local designW, designH = guiDesignSize()
	element:setPosition((x or 0) / designW, -(y or 0) / designH)
	if width ~= nil and height ~= nil and type(element.setSize) == "function" then
		element:setSize(width / designW, height / designH)
	end
	return element
end

--- Character portrait of a neighbour. Reuses the portrait registration of the old SHIFT+F3 story tab
--- (`IAMapInitDialogGUI.setStoryCharacterPortrait`, unchanged: it resolves the per-character overlay atlas
--- of images/<id>.dds and falls back to the direct DDS path).
-- @param table|nil bitmap Bitmap element
-- @param table|nil neighbour IANeighbour
function IAPhoneDialogGUI.applyCharacterPortrait(bitmap, neighbour)
	if bitmap == nil then
		return
	end
	if IAMapInitDialogGUI ~= nil and type(IAMapInitDialogGUI.setStoryCharacterPortrait) == "function" then
		local ok = IAsafeCall("IAPhoneDialogGUI.setStoryCharacterPortrait",
			IAMapInitDialogGUI.setStoryCharacterPortrait, bitmap, neighbour)
		if ok then
			return
		end
	end
	if neighbour ~= nil and type(neighbour._characterPortraitImagePathForMap) == "function"
		and type(bitmap.setImageFilename) == "function" then
		local ok, path = IAsafeCall("IAPhoneDialogGUI.getCharacterPortraitImagePath",
			function() return neighbour:_characterPortraitImagePathForMap() end)
		if ok and path ~= nil and tostring(path) ~= "" then
			bitmap:setImageFilename(path)
		end
	end
end

--- Story-tab formatters of IAMapInitDialogGUI, called as-is (no copy, no change to the old dialog).
--- Missing module / thrown error => "-" so the phone never breaks on a data problem.
-- @param string functionName e.g. "formatVehiclesList"
-- @param table neighbour
-- @return string
function IAPhoneDialogGUI.callStoryFormatter(functionName, neighbour)
	if IAMapInitDialogGUI ~= nil and type(IAMapInitDialogGUI[functionName]) == "function" then
		local ok, text = IAsafeCall("IAPhoneDialogGUI.getNeighbourDialogText",
			IAMapInitDialogGUI[functionName], neighbour)
		if ok and text ~= nil and tostring(text) ~= "" then
			return tostring(text)
		end
	end
	return "-"
end

--- Return the shared current fieldwork schedule in the Social detail-page format.
--- Keep this small transformation shared by production rendering and focused tests.
function IAPhoneDialogGUI.formatFieldworkScheduleForSocialDetail(neighbour)
	local schedule = stripFieldworkDebugHeader(
		IAPhoneDialogGUI.callStoryFormatter("formatFieldworkSchedule", neighbour))
	if schedule == "" or schedule == "-" then
		return ""
	end
	return limitedLines(schedule, 11)
end

--- Current app screen of the shell (never nil).
-- @return string IAPhoneDialogGUI.SCREEN_*
function IAPhoneDialogGUI:currentScreen()
	local screen = IAPhoneDialogGUI._screen
	if screen == nil then
		screen = IAPhoneDialogGUI.SCREEN_HOME
		IAPhoneDialogGUI._screen = screen
	end
	return screen
end

--- True while a call payload owns the screen (incoming ring or dialling outgoing call). The app
--- navigation never overrides those layouts.
-- @return boolean
function IAPhoneDialogGUI.isCallLayoutActive()
	if IANeighbours == nil then
		return false
	end
	return IANeighbours._incomingPhonePayload ~= nil or IANeighbours._outgoingCallPayload ~= nil
end

--- Navigate to an app screen (or Home). Static so IANeighbours / the test harness can drive exactly the
--- same production entry the tiles and the back chevron use.
-- @param string screen IAPhoneDialogGUI.SCREEN_*
-- @param table|nil neighbour detail neighbour of the Social detail page
-- @return boolean shown
function IAPhoneDialogGUI.showScreenFromShell(screen, neighbour)
	local gui = g_gui ~= nil and g_gui.guis ~= nil and g_gui.guis["IAPhoneDialogGUI"] or nil
	local controller = gui ~= nil and gui.target or nil
	if controller == nil or type(controller.showScreen) ~= "function" then
		return false
	end
	return controller:showScreen(screen, neighbour) == true
end

--- Switch the visible app screen and repaint it. A call layout stays on screen: opening an app never
--- hides a running ring/dial.
-- @param string screen
-- @param table|nil neighbour Social detail neighbour
-- @return boolean
function IAPhoneDialogGUI:showScreen(screen, neighbour)
	local known = false
	for _, candidate in ipairs(IAPhoneDialogGUI.SCREENS) do
		if candidate == screen then
			known = true
			break
		end
	end
	if not known then
		return false
	end
	if screen == IAPhoneDialogGUI.SCREEN_SOCIAL_DETAIL then
		if neighbour ~= nil then
			IAPhoneDialogGUI._socialDetailNeighbourId = neighbour.id
		elseif IAPhoneDialogGUI._socialDetailNeighbourId == nil then
			return false
		end
	elseif screen == IAPhoneDialogGUI.SCREEN_SOCIAL then
		IAPhoneDialogGUI._socialPage = 1
	end
	IAPhoneDialogGUI._screen = screen
	self:refreshAppScreens()
	return true
end

--- One level back: Social detail -> Social list, every other app -> Home. Returns false on Home (there
--- ESC closes the shell, see handleBackOrClose).
-- @return boolean navigated
function IAPhoneDialogGUI:onClickAppBack()
	local screen = self:currentScreen()
	if screen == IAPhoneDialogGUI.SCREEN_SOCIAL_DETAIL then
		return self:showScreen(IAPhoneDialogGUI.SCREEN_SOCIAL)
	end
	if screen == IAPhoneDialogGUI.SCREEN_HOME then
		return false
	end
	return self:showScreen(IAPhoneDialogGUI.SCREEN_HOME)
end

--- ESC / back: one level up inside an app, close the shell on Home or while a call layout is on screen.
-- @param string reason debug tag
-- @return string "back" or "close"
function IAPhoneDialogGUI:handleBackOrClose(reason)
	if not IAPhoneDialogGUI.isCallLayoutActive()
		and self:currentScreen() ~= IAPhoneDialogGUI.SCREEN_HOME then
		local navigated = self:onClickAppBack()
		IAprintDebug("IAPhoneDialogGUI:handleBackOrClose",
			("screen back (%s) -> %s"):format(tostring(reason), tostring(self:currentScreen())), nil, nil, nil)
		return "back"
	end
	self:onClickDecline()
	return "close"
end

--- Title line of the current screen (the header panel is shared by all screens).
-- @param string screen
-- @return string
function IAPhoneDialogGUI.getScreenTitle(screen)
	if screen == IAPhoneDialogGUI.SCREEN_PHONE then
		return l10nText("gui_phone_title_default", "Phone")
	end
	if screen == IAPhoneDialogGUI.SCREEN_SOCIAL then
		return l10nText("gui_phone_social_heading", "Neighbours")
	end
	if screen == IAPhoneDialogGUI.SCREEN_SOCIAL_DETAIL then
		local neighbour = findNeighbourById(IAPhoneDialogGUI._socialDetailNeighbourId)
		return neighbour ~= nil and tostring(neighbour.name) or ""
	end
	if screen == IAPhoneDialogGUI.SCREEN_SETTINGS then
		return l10nText("gui_phone_app_settings", "Settings")
	end
	-- Home: iOS has no title on the start screen, the app names are the labels.
	return ""
end

--- Show exactly the containers of the current screen (app screens only while the shell is idle) and paint
--- their content. Called after every screen change and after every payload repaint.
function IAPhoneDialogGUI:refreshAppScreens()
	local screen = self:currentScreen()
	local idle = self._callState == nil or self._callState == IAPhoneDialogGUI.CALL_STATE_IDLE
	local showApps = idle and not IAPhoneDialogGUI.isCallLayoutActive()

	setVisibleIfPresent(getElement(self, "homeScreenElement"), showApps and screen == IAPhoneDialogGUI.SCREEN_HOME)
	-- The contact list *is* the Phone app (unchanged in function and look).
	setVisibleIfPresent(getElement(self, "contactsBlockElement"), showApps and screen == IAPhoneDialogGUI.SCREEN_PHONE)
	setVisibleIfPresent(getElement(self, "socialScreenElement"), showApps and screen == IAPhoneDialogGUI.SCREEN_SOCIAL)
	setVisibleIfPresent(getElement(self, "socialDetailScreenElement"),
		showApps and screen == IAPhoneDialogGUI.SCREEN_SOCIAL_DETAIL)
	setVisibleIfPresent(getElement(self, "settingsScreenElement"),
		showApps and screen == IAPhoneDialogGUI.SCREEN_SETTINGS)
	setVisibleIfPresent(getElement(self, "appBackButton"), showApps and screen ~= IAPhoneDialogGUI.SCREEN_HOME)
	-- R19 iteration 6: Home is an iPhone home screen - the app tiles stand on the bare wallpaper, so
	-- the header "materials" panel (title / caller lines of the other screens) is hidden there.
	setVisibleIfPresent(getElement(self, "headerPanelElement"),
		self._artVariantIsV2 == true and (not showApps or screen ~= IAPhoneDialogGUI.SCREEN_HOME))

	if not showApps then
		return
	end
	setTextIfPresent(getElement(self, "titleElement"), IAPhoneDialogGUI.getScreenTitle(screen))
	if screen == IAPhoneDialogGUI.SCREEN_PHONE then
		self:refreshContactsList()
	elseif screen == IAPhoneDialogGUI.SCREEN_SOCIAL then
		self:refreshSocialList()
	elseif screen == IAPhoneDialogGUI.SCREEN_SOCIAL_DETAIL then
		self:refreshSocialDetail()
	elseif screen == IAPhoneDialogGUI.SCREEN_SETTINGS then
		self:refreshSettingsList()
	end
end

--- Physical click on the Home tiles (onClickAppPhone / Social / Settings / Setup in the XML).
function IAPhoneDialogGUI:onClickAppPhone() self:showScreen(IAPhoneDialogGUI.SCREEN_PHONE) end
function IAPhoneDialogGUI:onClickAppSocial() self:showScreen(IAPhoneDialogGUI.SCREEN_SOCIAL) end
function IAPhoneDialogGUI:onClickAppSettings() self:showScreen(IAPhoneDialogGUI.SCREEN_SETTINGS) end

--- True while the base-game ConstructionScreen is the active screen - i.e. `g_gui:showGui
--- ("ConstructionScreen")` did what the Setup tile asked for. Resolved through the same tables the
--- engine uses (`nameScreenTypes` -> class, `screens` -> instance), so no screen name string is guessed.
-- @return boolean
function IAPhoneDialogGUI.isConstructionScreenActive()
	if g_gui == nil or type(g_gui.nameScreenTypes) ~= "table" or type(g_gui.screens) ~= "table" then
		return false
	end
	local screenClass = g_gui.nameScreenTypes["ConstructionScreen"]
	if screenClass == nil or g_gui.currentGui == nil then
		return false
	end
	return g_gui.currentGui == g_gui.screens[screenClass]
end

--- Home tile "Setup": open the construction menu through `IAMapInitDialogGUI:onClickOpenConstructionFoSMenu`.
--- That function owns the semantics - it sets `ConstructionFoSGUI._pendingAutoSelect`, closes the
--- map-init dialog and calls `g_gui:showGui("ConstructionScreen")` - so the tile calls it instead of
--- repeating the calls. The phone shell is closed first through the ordinary close path
--- (`closeShellOnPlayerRequest` -> dialog close -> onClose), so phoneShellOpen / ring / payload flags are
--- reset before another screen takes over.
function IAPhoneDialogGUI:onClickAppSetup()
	self:closeShellOnPlayerRequest("setup app")
	local opener = IAMapInitDialogGUI ~= nil and IAMapInitDialogGUI.onClickOpenConstructionFoSMenu or nil
	local ok, err = false, nil
	if type(opener) == "function" then
		ok, err = IAsafeCall("IAPhoneDialogGUI.openMapInitDialog", opener, IAMapInitDialogGUI)
	else
		err = "IAMapInitDialogGUI.onClickOpenConstructionFoSMenu missing"
	end
	if ok ~= true then
		IAprintDebug("IAPhoneDialogGUI:onClickAppSetup",
			("construction menu open failed: %s"):format(tostring(err)), nil, nil, nil)
	end
	IAprintDebug("IAPhoneDialogGUI:onClickAppSetup",
		("phone/setup_open ok=%s constructionScreen=%s%s"):format(
			tostring(ok),
			tostring(IAPhoneDialogGUI.isConstructionScreenActive()),
			err ~= nil and (" error=" .. tostring(err)) or ""), nil, nil, nil)
	if IATestRunner ~= nil and type(IATestRunner.emit) == "function" then
		IATestRunner.emit("phone", "setup_open", {
			ok = tostring(ok),
			pendingAutoSelect = tostring(ConstructionFoSGUI ~= nil and ConstructionFoSGUI._pendingAutoSelect == true),
			constructionScreen = tostring(IAPhoneDialogGUI.isConstructionScreenActive()),
			error = err ~= nil and tostring(err) or nil,
		})
	end
end

--------------------------------------------------------------------------------
-- Social app: neighbour list + detail page
--------------------------------------------------------------------------------

--- Paint the paginated neighbour list (same order as the Phone app: `collectPhoneContacts`).
function IAPhoneDialogGUI:refreshSocialList()
	local contacts = IAPhoneDialogGUI.collectPhoneContacts()
	local rows = IAPhoneDialogGUI.SOCIAL_ROWS
	local pages = math.max(1, math.ceil(#contacts / rows))
	local page = math.min(math.max(IAPhoneDialogGUI._socialPage or 1, 1), pages)
	IAPhoneDialogGUI._socialPage = page
	local first = (page - 1) * rows
	self._socialRows = {}

	for i = 1, rows do
		local contact = contacts[first + i]
		local row = getElement(self, "socialRow" .. i)
		if contact ~= nil then
			self._socialRows[i] = contact
		end
		if row ~= nil then
			row:setVisible(contact ~= nil)
			if contact ~= nil then
				setTextIfPresent(getElement(self, "socialName" .. i), tostring(contact.name))
				setTextIfPresent(getElement(self, "socialMeta" .. i), formatContactMeta(contact))
				IAPhoneDialogGUI.applyCharacterPortrait(getElement(self, "socialPortrait" .. i), contact)
			end
		end
	end

	setVisibleIfPresent(getElement(self, "socialEmptyElement"), #contacts == 0)
	setVisibleIfPresent(getElement(self, "socialPagingRow"), pages > 1)
	setTextIfPresent(getElement(self, "socialPageLabel"),
		string.format(l10nText("gui_phone_page_indicator", "%s / %s"), tostring(page), tostring(pages)))
end

--- Neighbour of the open Social detail page (nil when the marked neighbour disappeared).
-- @return table|nil
function IAPhoneDialogGUI.getSocialDetailNeighbour()
	return findNeighbourById(IAPhoneDialogGUI._socialDetailNeighbourId)
end

--- Open the detail page of one Social list row (onClickSocialRow1..5 in the XML).
-- @param number index row index 1..IAPhoneDialogGUI.SOCIAL_ROWS
function IAPhoneDialogGUI:onClickSocialRow(index)
	local contact = self._socialRows ~= nil and self._socialRows[index] or nil
	if contact == nil then
		IAprintDebug("IAPhoneDialogGUI:onClickSocialRow",
			("row %s has no neighbour"):format(tostring(index)), nil, nil, nil)
		return
	end
	self:showScreen(IAPhoneDialogGUI.SCREEN_SOCIAL_DETAIL, contact)
end

function IAPhoneDialogGUI:onClickSocialRow1() self:onClickSocialRow(1) end
function IAPhoneDialogGUI:onClickSocialRow2() self:onClickSocialRow(2) end
function IAPhoneDialogGUI:onClickSocialRow3() self:onClickSocialRow(3) end
function IAPhoneDialogGUI:onClickSocialRow4() self:onClickSocialRow(4) end
function IAPhoneDialogGUI:onClickSocialRow5() self:onClickSocialRow(5) end
function IAPhoneDialogGUI:onClickSocialRow6() self:onClickSocialRow(6) end

function IAPhoneDialogGUI:onClickSocialPrev()
	IAPhoneDialogGUI._socialPage = math.max(1, (IAPhoneDialogGUI._socialPage or 1) - 1)
	self:refreshSocialList()
end

function IAPhoneDialogGUI:onClickSocialNext()
	IAPhoneDialogGUI._socialPage = math.max(1, (IAPhoneDialogGUI._socialPage or 1) + 1)
	self:refreshSocialList()
end

--- Paint the detail page: portrait, name, job/role, relationship type, level, points/threshold progress
--- bar, vehicles, current situation and the fieldwork plan of the neighbour.
function IAPhoneDialogGUI:refreshSocialDetail()
	local neighbour = IAPhoneDialogGUI.getSocialDetailNeighbour()
	local function set(id, text)
		setTextIfPresent(getElement(self, id), text)
	end

	local display = {
		name = "-",
		role = "",
		relationship = "",
		level = "",
		points = "",
		vehicles = "-",
		situation = "-",
		schedule = "",
		hasSchedule = false,
	}

	if neighbour == nil then
		set("socialDetailName", display.name)
		set("socialDetailRole", display.role)
		set("socialDetailRelationship", display.relationship)
		set("socialDetailLevel", display.level)
		set("socialDetailPoints", display.points)
		set("socialDetailVehicles", display.vehicles)
		set("socialDetailSituation", display.situation)
		set("socialDetailSchedule", display.schedule)
		setVisibleIfPresent(getElement(self, "socialDetailScheduleLabel"), false)
		self:layoutSocialDetail(display)
		self:setSocialDetailProgress(0)
		return
	end

	display.name = tostring(neighbour.name)
	set("socialDetailName", display.name)
	local job = neighbour.job ~= nil and tostring(neighbour.job) or ""
	local role = neighbour.role ~= nil and tostring(neighbour.role) or ""
	local roleParts = {}
	if job ~= "" then
		roleParts[#roleParts + 1] = job
	end
	if role ~= "" then
		roleParts[#roleParts + 1] = role
	end
	display.role = table.concat(roleParts, " - ")
	set("socialDetailRole", display.role)
	IAPhoneDialogGUI.applyCharacterPortrait(getElement(self, "socialDetailPortrait"), neighbour)

	local relationship = IAPhoneDialogGUI.callStoryFormatter("getRelationshipDisplayText", neighbour)
	display.relationship =
		string.format("%s: %s", l10nText("gui_phone_social_relationship", "Relationship"), relationship)
	set("socialDetailRelationship", display.relationship)

	local level = tonumber(neighbour.relationshipLevel) or 1
	display.level = string.format(l10nText("gui_phone_contact_level", "Level %s"), tostring(math.floor(level)))
	set("socialDetailLevel", display.level)

	local score = tonumber(neighbour.relationshipScore) or 0
	local threshold = 0
	if IAMapInitDialogGUI ~= nil and type(IAMapInitDialogGUI.getRelationshipThreshold) == "function" then
		local ok, value = IAsafeCall("IAPhoneDialogGUI.getRelationshipThreshold",
			IAMapInitDialogGUI.getRelationshipThreshold, level)
		if ok and tonumber(value) ~= nil then
			threshold = tonumber(value)
		end
	end
	if threshold <= 0 then
		threshold = 500 * math.max(1, math.floor(level))
	end
	local fraction = math.min(1, math.max(0, score / threshold))
	display.points = string.format(l10nText("gui_phone_social_points_fmt", "%s / %s"),
		tostring(math.floor(score)), tostring(threshold))
	set("socialDetailPoints", display.points)

	display.vehicles = limitedLines(IAPhoneDialogGUI.callStoryFormatter("formatVehiclesList", neighbour), 4)
	set("socialDetailVehicles", display.vehicles)
	display.situation = limitedLines(IAPhoneDialogGUI.callStoryFormatter("formatCurrentSituation", neighbour), 3)
	set("socialDetailSituation", display.situation)
	-- The shared formatter prints its debug header (day / call window / ring counter) as the first
	-- line; the phone shows the plan rows only.
	display.schedule = IAPhoneDialogGUI.formatFieldworkScheduleForSocialDetail(neighbour)
	display.hasSchedule = display.schedule ~= ""
	setVisibleIfPresent(getElement(self, "socialDetailScheduleLabel"), display.hasSchedule)
	setTextIfPresent(getElement(self, "socialDetailSchedule"), display.schedule)

	self:layoutSocialDetail(display)
	self:setSocialDetailProgress(fraction)
end

--- Place every block of the detail page from the content above it and size the panel to the result,
--- so a short page is a short card (iOS sheet) instead of a fixed 600 px one with a big empty area.
--- Geometry is safe-area px: 16 px side padding, 60 x 60 header block portrait, 124 px text column.
-- @param table display painted texts of refreshSocialDetail (role / vehicles / situation / schedule)
function IAPhoneDialogGUI:layoutSocialDetail(display)
	local panel = getElement(self, "socialDetailPanel")
	if panel == nil or type(panel.setSize) ~= "function" then
		return
	end
	local texts = display or {}
	local designW, designH = guiDesignSize()
	local safeArea = getElement(self, "safeAreaElement")
	-- GuiElement.size is normalised per screen axis (see probeRect), so a value in 0..1 is converted
	-- back to design px; anything else (or a missing element) falls back to the v2 safe area.
	local safeWidth, safeHeight = 392, 797
	if safeArea ~= nil and safeArea.size ~= nil then
		local w = tonumber(safeArea.size[1]) or 0
		local h = tonumber(safeArea.size[2]) or 0
		if w > 0 and w <= 1 then
			safeWidth = w * designW
		end
		if h > 0 and h <= 1 then
			safeHeight = h * designH
		end
	end
	safeWidth = math.floor(safeWidth + 0.5)
	safeHeight = math.floor(safeHeight + 0.5)

	local padX = 16
	local padBottom = 16
	local bodyWidth = safeWidth - 2 * padX
	local textX = 124
	local textWidth = math.max(120, safeWidth - textX - 18)
	local portraitTop = 14
	local portraitSize = 96
	local roleTop = 46
	local roleSize = 15
	local roleLineHeight = 18
	local lineHeight = 20
	local barHeight = 8
	-- Air between the portrait block (name / job / role / level) and the relationship bar. R19 fix:
	-- 26 px instead of 10 px - the bar sat directly under the level line and read as part of it.
	local progressBarGap = 26
	-- Points caption under the bar and the air before the first section below it.
	local pointsTextTop = 12
	local pointsTextHeight = 22
	-- Air between the points caption and the first section label. R19 fix: the vehicles label used to be
	-- placed under the wrong id ("socialDetailSectionLabel" is only a PROFILE name), so it kept its XML
	-- default y -156 and overlapped the points caption once the bar moved down.
	local pointsBottomGap = 10
	local labelHeight = 20
	local bodyLineHeight = 17
	local sectionGap = 8

	placeBlock(self, "socialDetailPortraitBg", padX, portraitTop, portraitSize, portraitSize)
	placeBlock(self, "socialDetailPortrait", padX + 2, portraitTop + 2, portraitSize - 4, portraitSize - 4)
	placeBlock(self, "socialDetailName", textX, 14, textWidth, 30)

	local roleLines = math.max(1, estimateTextLines(texts.role, textWidth, roleSize, 2))
	local roleHeight = roleLines * roleLineHeight
	placeBlock(self, "socialDetailRole", textX, roleTop, textWidth, roleHeight)
	local lineY = roleTop + roleHeight + 2
	placeBlock(self, "socialDetailRelationship", textX, lineY, textWidth, lineHeight)
	placeBlock(self, "socialDetailLevel", textX, lineY + lineHeight, textWidth, lineHeight)

	-- Points bar below the taller of the two header columns, identical for a one and a two line role.
	local y = math.max(portraitTop + portraitSize, lineY + 2 * lineHeight) + progressBarGap
	placeBlock(self, "socialDetailProgressBg", padX, y, bodyWidth, barHeight)
	placeBlock(self, "socialDetailProgressFill", padX, y)
	placeBlock(self, "socialDetailProgressText", padX, y + pointsTextTop, bodyWidth, pointsTextHeight)
	-- The points caption keeps its place directly under the bar; the first section starts below it with
	-- `sectionGap` air (the text elements report their bounds including the font's line box, hence the
	-- explicit points height instead of a nominal 16 px).
	y = y + pointsTextTop + pointsTextHeight + pointsBottomGap

	placeBlock(self, "socialDetailVehiclesLabel", padX, y, bodyWidth, labelHeight)
	y = y + labelHeight + 2
	local vehicleLines = math.max(1, estimateTextLines(texts.vehicles, bodyWidth, 14, 4))
	placeBlock(self, "socialDetailVehicles", padX, y, bodyWidth, vehicleLines * bodyLineHeight)
	y = y + vehicleLines * bodyLineHeight + sectionGap

	placeBlock(self, "socialDetailSituationLabel", padX, y, bodyWidth, labelHeight)
	y = y + labelHeight + 2
	local situationLines = math.max(1, estimateTextLines(texts.situation, bodyWidth, 14, 3))
	placeBlock(self, "socialDetailSituation", padX, y, bodyWidth, situationLines * bodyLineHeight)
	y = y + situationLines * bodyLineHeight + sectionGap

	if texts.hasSchedule == true then
		placeBlock(self, "socialDetailScheduleLabel", padX, y, bodyWidth, labelHeight)
		y = y + labelHeight + 2
		local scheduleLines = math.max(1, estimateTextLines(texts.schedule, bodyWidth, 14, 11))
		placeBlock(self, "socialDetailSchedule", padX, y, bodyWidth, scheduleLines * bodyLineHeight)
		y = y + scheduleLines * bodyLineHeight
	else
		y = y - sectionGap
	end

	-- The panel starts at safe-area y 128 (below the header panel) and never leaves the safe area.
	local panelHeight = math.max(160, math.floor(y + padBottom))
	local maxHeight = math.floor(safeHeight) - 128
	if maxHeight > 0 then
		panelHeight = math.min(panelHeight, maxHeight)
	end
	panel:setSize(safeWidth / designW, panelHeight / designH)
end

--- Width of the points progress bar fill (fraction 0..1 of the background width).
-- @param number fraction
function IAPhoneDialogGUI:setSocialDetailProgress(fraction)
	local background = getElement(self, "socialDetailProgressBg")
	local fill = getElement(self, "socialDetailProgressFill")
	if fill == nil or type(fill.setSize) ~= "function" then
		return
	end
	local totalWidth = background ~= nil and background.size ~= nil and background.size[1] or 0
	local totalHeight = fill.size ~= nil and fill.size[2] or 0
	local value = tonumber(fraction) or 0
	local width = 0
	if totalWidth > 0 and value > 0 then
		width = math.max(totalWidth * 0.02, totalWidth * math.min(1, value))
	end
	fill:setSize(width, totalHeight)
end

--------------------------------------------------------------------------------
-- Settings app: the seven IASettings options + the fallback entry to the old menu
--------------------------------------------------------------------------------

--- Current state of one Settings row (label keys, current 1-based index, display text).
-- @param number rowIndex 1..#IAPhoneDialogGUI.SETTINGS_ROWS
-- @return table|nil { row, labels, index, text }
function IAPhoneDialogGUI.getSettingRowState(rowIndex)
	local row = IAPhoneDialogGUI.SETTINGS_ROWS[tonumber(rowIndex) or 0]
	if row == nil or IASettings == nil then
		return nil
	end
	local labels = IASettings[row.labelsField]
	local index = tonumber(IASettings[row.indexField]) or 1
	if type(labels) ~= "table" or #labels == 0 then
		return nil
	end
	if index < 1 or index > #labels then
		index = 1
	end
	return {
		row = row,
		labels = labels,
		index = index,
		text = l10nText(labels[index], tostring(index)),
	}
end

--- Paint label + current value of every Settings row.
function IAPhoneDialogGUI:refreshSettingsList()
	for i = 1, #IAPhoneDialogGUI.SETTINGS_ROWS do
		local row = IAPhoneDialogGUI.SETTINGS_ROWS[i]
		local state = IAPhoneDialogGUI.getSettingRowState(i)
		setTextIfPresent(getElement(self, "settingsLabel" .. i), l10nText(row.titleKey, tostring(row.id)))
		setTextIfPresent(getElement(self, "settingsValue" .. i), state ~= nil and state.text or "-")
	end
end

--- Step one Settings value. Values are saved through the IASettings setter the old menu uses
--- (`IASettings.on<Option>Changed(IASettings, newIndex)` -> index + settings.xml), so the phone app has
--- exactly the same effect. Wraps around at both ends.
-- @param number rowIndex
-- @param number delta -1 or +1
-- @return boolean changed
function IAPhoneDialogGUI:changeSetting(rowIndex, delta)
	local state = IAPhoneDialogGUI.getSettingRowState(rowIndex)
	if state == nil then
		return false
	end
	local count = #state.labels
	local newIndex = state.index + (tonumber(delta) or 0)
	newIndex = ((newIndex - 1) % count) + 1
	local setter = IASettings[state.row.setter]
	if type(setter) ~= "function" then
		return false
	end
	local ok, err = IAsafeCall("IAPhoneDialogGUI.setWallpaperSetting", setter, IASettings, newIndex)
	if not ok then
		IAprintDebug("IAPhoneDialogGUI:changeSetting",
			("setter %s failed: %s"):format(tostring(state.row.setter), tostring(err)), nil, nil, nil)
		return false
	end
	self:refreshSettingsList()
	local newState = IAPhoneDialogGUI.getSettingRowState(rowIndex)
	IAprintDebug("IAPhoneDialogGUI:changeSetting",
		("%s: %s -> index %d (%s)"):format(tostring(state.row.id), tostring(state.index),
			newIndex, tostring(newState ~= nil and newState.text or "-")), nil, nil, nil)
	return true
end

--- Physical ‹ / › press (onClickSettingsPrev1../Next1.. in the XML).
-- @param number rowIndex
-- @param number delta
function IAPhoneDialogGUI:onClickSettingStep(rowIndex, delta)
	self:changeSetting(rowIndex, delta)
end

function IAPhoneDialogGUI:onClickSettingsRow(index) self:onClickSettingStep(index, 1) end
function IAPhoneDialogGUI:onClickSettingsRow1() self:onClickSettingsRow(1) end
function IAPhoneDialogGUI:onClickSettingsRow2() self:onClickSettingsRow(2) end
function IAPhoneDialogGUI:onClickSettingsRow3() self:onClickSettingsRow(3) end
function IAPhoneDialogGUI:onClickSettingsRow4() self:onClickSettingsRow(4) end
function IAPhoneDialogGUI:onClickSettingsRow5() self:onClickSettingsRow(5) end
function IAPhoneDialogGUI:onClickSettingsRow6() self:onClickSettingsRow(6) end
function IAPhoneDialogGUI:onClickSettingsRow7() self:onClickSettingsRow(7) end

function IAPhoneDialogGUI:onClickSettingsPrev1() self:onClickSettingStep(1, -1) end
function IAPhoneDialogGUI:onClickSettingsPrev2() self:onClickSettingStep(2, -1) end
function IAPhoneDialogGUI:onClickSettingsPrev3() self:onClickSettingStep(3, -1) end
function IAPhoneDialogGUI:onClickSettingsPrev4() self:onClickSettingStep(4, -1) end
function IAPhoneDialogGUI:onClickSettingsPrev5() self:onClickSettingStep(5, -1) end
function IAPhoneDialogGUI:onClickSettingsPrev6() self:onClickSettingStep(6, -1) end
function IAPhoneDialogGUI:onClickSettingsPrev7() self:onClickSettingStep(7, -1) end
function IAPhoneDialogGUI:onClickSettingsNext1() self:onClickSettingStep(1, 1) end
function IAPhoneDialogGUI:onClickSettingsNext2() self:onClickSettingStep(2, 1) end
function IAPhoneDialogGUI:onClickSettingsNext3() self:onClickSettingStep(3, 1) end
function IAPhoneDialogGUI:onClickSettingsNext4() self:onClickSettingStep(4, 1) end
function IAPhoneDialogGUI:onClickSettingsNext5() self:onClickSettingStep(5, 1) end
function IAPhoneDialogGUI:onClickSettingsNext6() self:onClickSettingStep(6, 1) end
function IAPhoneDialogGUI:onClickSettingsNext7() self:onClickSettingStep(7, 1) end

--- Legacy-menu fallback entry to IAMapInitDialogGUI. The shell closes first so
--- the two dialogs never stack; IANeighbours owns the dialog lifecycle.
function IAPhoneDialogGUI:onClickSettingsAdvanced()
	self:closeShellOnPlayerRequest("advanced menu")
	if IANeighbours ~= nil and type(IANeighbours.openMapInitDialog) == "function" then
		IANeighbours.openMapInitDialog()
	end
end

function IAPhoneDialogGUI:onClickSettingsRemoveNearestGate()
	self:closeShellOnPlayerRequest("remove nearest gate")
	if IAMapInitDialogGUI ~= nil and type(IAMapInitDialogGUI.performHideNearestGate) == "function" then
		IAMapInitDialogGUI.performHideNearestGate()
	end
end

function IAPhoneDialogGUI:onClickSettingsRemoveModData()
	self:closeShellOnPlayerRequest("remove mod data")
	if IAMapInitDialogGUI ~= nil and type(IAMapInitDialogGUI.performRemoveMod) == "function" then
		IAMapInitDialogGUI.performRemoveMod()
	end
end

--------------------------------------------------------------------------------
-- R19: contact row click -> outgoing call
--------------------------------------------------------------------------------

--- Load a contact greeting conversation: conversations/<id>/hello/<n>/conversation.xml.
--- `n` is picked at random among the variants that really exist (fileExists on every candidate),
--- so a missing `hello` folder is a normal, non-fatal case (debug log, caller keeps the shell open).
--- @param table|nil contact IANeighbour
--- @return table|nil IAConversation, string|nil debug reason
function IAPhoneDialogGUI.loadContactHelloConversation(contact)
	if contact == nil or contact.id == nil or IANeighbours == nil or IANeighbours.dir == nil then
		return nil, "no contact / mod directory"
	end
	if IAConversation == nil or type(IAConversation.new) ~= "function" then
		return nil, "IAConversation unavailable"
	end
	local relDir = string.format(IAPhoneDialogGUI.CONTACT_HELLO_DIR, tostring(contact.id))
	local variants = {}
	for n = 1, IAPhoneDialogGUI.CONTACT_HELLO_MAX_VARIANTS do
		local relFile = relDir .. "/" .. n .. "/conversation.xml"
		local fileName = Utils.getFilename(relFile, IANeighbours.dir)
		if fileName ~= nil and fileName ~= "" then
			local ok, exists = IAsafeCall("IAPhoneDialogGUI.checkCharacterPortraitFile",
				fileExists, fileName)
			if ok and exists == true then
				variants[#variants + 1] = { dir = relDir .. "/" .. n, file = fileName }
			end
		end
	end
	if #variants == 0 then
		return nil, "no hello conversation for " .. tostring(relDir)
	end
	local picked = variants[math.random(#variants)]
	local conv = IAConversation.new()
	if type(conv.loadFromDirectory) ~= "function" or conv:loadFromDirectory(picked.dir, false, nil) ~= true then
		return nil, "hello conversation failed to load: " .. tostring(picked.dir)
	end
	return conv, picked.dir
end

--- Dial one contact from the list (R19). Loads its greeting conversation and starts the existing
--- outgoing-call flow (`IANeighbours.startOutgoingQuestCall`): the shell switches to the dialling
--- layout, the waiting tone plays and the call connects after the production delay.
--- A contact with a missed call goes through `IANeighbours.startMissedCallBack`: missed-call greeting
--- ("Hi, you tried to call me?") and then the original concern (quest offer / contract offer) instead
--- of the normal greeting + menu. Its marker is cleared as soon as the callback is dialling.
--- Missing content or a refused dial keeps the shell open on the idle screen — nothing crashes.
--- @param table|nil contact IANeighbour
--- @return boolean started
function IAPhoneDialogGUI.dialContact(contact)
	if contact == nil then
		return false
	end
	-- A sleeping character does not pick up (situations XML `<intent>sleep</intent>`): the shell shows
	-- the outgoing layout with "No answer" for a moment and then returns to the contact list. Nothing
	-- else happens - no conversation, no relationship change and no missed-call marker; the mixed-call
	-- marker of the contact is left untouched as well (this is an outgoing call).
	if type(contact.isAsleep) == "function" and contact:isAsleep() then
		local started = IANeighbours ~= nil and type(IANeighbours.startNoAnswerOutgoingCall) == "function"
			and IANeighbours.startNoAnswerOutgoingCall(contact, IANeighbours.OUTGOING_CALL_NO_ANSWER_SLEEP) == true
		IAprintDebug("IAPhoneDialogGUI.dialContact",
			("contact %s is asleep -> no answer (%s)"):format(tostring(contact.name), tostring(started)),
			nil, nil, nil)
		if type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
			IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
		end
		return false
	end
	-- A quest-specific player-dial step takes precedence over an older missed-call callback for
	-- the same contact. Otherwise the first press only replays the missed call and the player has
	-- to press again to make the quest call.
	local pendingQuestCall = IAPhoneDialogGUI.getPendingQuestCall()
	if pendingQuestCall ~= nil and pendingQuestCall.neighbour ~= nil
		and tostring(pendingQuestCall.neighbour.id) == tostring(contact.id) then
		local started = IAPhoneDialogGUI.dialPendingQuestContact() == true
		if type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
			IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
		end
		return started
	end
	-- R19 missed-call callback: replay the missed greeting and the concern behind the missed ring.
	if IANeighbours ~= nil and type(IANeighbours.hasMissedCall) == "function"
		and IANeighbours.hasMissedCall(contact)
		and type(IANeighbours.startMissedCallBack) == "function" then
		local started = IANeighbours.startMissedCallBack(contact) == true
		IAprintDebug("IAPhoneDialogGUI.dialContact",
			("missed-call callback %s -> dial %s"):format(tostring(contact.name), tostring(started)), nil, nil, nil)
		if type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
			IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
		end
		if started then
			return true
		end
		-- Callback refused (dial blocked): keep the marker so the contact stays marked as called back.
	end
	-- Opening/calling the contact acknowledges a missed call (marker cleared, list re-sorted).
	if IANeighbours ~= nil and type(IANeighbours.clearMissedCall) == "function" then
		IANeighbours.clearMissedCall(contact)
	end
	if IANeighbours == nil or type(IANeighbours.startOutgoingQuestCall) ~= "function" then
		IAprintDebug("IAPhoneDialogGUI.dialContact", "outgoing call flow unavailable", nil, nil, nil)
		return false
	end
	local conv, reason = IAPhoneDialogGUI.loadContactHelloConversation(contact)
	if conv == nil then
		IAprintDebug("IAPhoneDialogGUI.dialContact",
			("no greeting conversation for %s - shell stays open (%s)")
				:format(tostring(contact.name), tostring(reason)), nil, nil, nil)
		if type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
			IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
		end
		return false
	end
	local started = IANeighbours.startOutgoingQuestCall(contact, conv) == true
	IAprintDebug("IAPhoneDialogGUI.dialContact",
		("contact row click %s -> dial %s (conversation %s)")
			:format(tostring(contact.name), tostring(started), tostring(reason)), nil, nil, nil)
	if type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
		IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
	end
	return started
end

--- Physical click on one contact row (onClickContact1..5 in the XML -> row index 1..5).
--- @param number index
function IAPhoneDialogGUI:onClickContactRow(index)
	local contact = self._contactRows ~= nil and self._contactRows[index] or nil
	if contact == nil then
		IAprintDebug("IAPhoneDialogGUI:onClickContactRow",
			("row %s has no contact"):format(tostring(index)), nil, nil, nil)
		return
	end
	IAPhoneDialogGUI.dialContact(contact)
end

function IAPhoneDialogGUI:onClickContact1() self:onClickContactRow(1) end
function IAPhoneDialogGUI:onClickContact2() self:onClickContactRow(2) end
function IAPhoneDialogGUI:onClickContact3() self:onClickContactRow(3) end
function IAPhoneDialogGUI:onClickContact4() self:onClickContactRow(4) end
function IAPhoneDialogGUI:onClickContact5() self:onClickContactRow(5) end
function IAPhoneDialogGUI:onClickContact6() self:onClickContactRow(6) end

function IAPhoneDialogGUI:onClickContactsPrev()
	IAPhoneDialogGUI._contactPage = math.max(1, (IAPhoneDialogGUI._contactPage or 1) - 1)
	self:refreshContactsList()
end

function IAPhoneDialogGUI:onClickContactsNext()
	IAPhoneDialogGUI._contactPage = math.max(1, (IAPhoneDialogGUI._contactPage or 1) + 1)
	self:refreshContactsList()
end

--- Show exactly one of the three screen layouts (idle/contacts, incoming, outgoing).
-- @param string state IAPhoneDialogGUI.CALL_STATE_*
function IAPhoneDialogGUI:setCallState(state)
	self._callState = state
	local idle = state == IAPhoneDialogGUI.CALL_STATE_IDLE
	local incoming = state == IAPhoneDialogGUI.CALL_STATE_INCOMING
	local outgoing = state == IAPhoneDialogGUI.CALL_STATE_OUTGOING

	setVisibleIfPresent(getElement(self, "callButtonRow"), incoming)
	setVisibleIfPresent(getElement(self, "hangupRow"), outgoing)
	setVisibleIfPresent(getElement(self, "closeButton"), idle)
	local translucentShell = self._artVariantIsV2 == true
	setVisibleIfPresent(getElement(self, "footerPanelElement"), idle and translucentShell)
	setVisibleIfPresent(getElement(self, "callDockElement"), (incoming or outgoing) and translucentShell)
	setVisibleIfPresent(getElement(self, "callRuntimeElement"), outgoing)
	setVisibleIfPresent(getElement(self, "contactsBlockElement"), idle)
	-- R19 / M6: the idle screen shows the container of the current app (Home / Phone / Social /
	-- Settings) instead of always showing the contact list.
	self:refreshAppScreens()

	-- "Incoming call" is a secondary label under the caller name (grey like the role line); the idle
	-- status text keeps the brighter ia_phone_message profile.
	local messageProfile = incoming and "ia_phone_callStatus" or "ia_phone_message"
	if self._messageProfileName ~= messageProfile then
		self._messageProfileName = messageProfile
		applyProfileIfPresent(self, "messageElement", messageProfile)
	end

	setVisibleIfPresent(getElement(self, "answerButton"), incoming)
	setVisibleIfPresent(getElement(self, "declineButton"), incoming)
	setVisibleIfPresent(getElement(self, "answerCaptionElement"), incoming)
	setVisibleIfPresent(getElement(self, "declineCaptionElement"), incoming)

	setTextIfPresent(getElement(self, "answerCaptionElement"), l10nText("gui_phone_answer", "Answer"))
	setTextIfPresent(getElement(self, "declineCaptionElement"), l10nText("gui_phone_decline", "Decline"))
	setTextIfPresent(getElement(self, "hangupCaptionElement"), l10nText("gui_phone_hangup", "Hang up"))

	self:refreshContactIcons(self._artVariantIsV2 == true)
	self:logLayoutProbe("state:" .. tostring(state))
end

--------------------------------------------------------------------------------
-- R17: quest survey call contact button
--------------------------------------------------------------------------------

--- The quest phone step that is waiting for the player to press the contact button.
-- Delegates to IAQuestMeeting.getPendingPlayerDial (the runtime owner of <playerDial> steps).
-- @return table|nil { runtime, step, neighbour, conversation, questId, stepId, phone }
function IAPhoneDialogGUI.getPendingQuestCall()
	if IAQuestMeeting == nil or type(IAQuestMeeting.getPendingPlayerDial) ~= "function" then
		return nil
	end
	return IAQuestMeeting.getPendingPlayerDial()
end

--- Localized "Call <name>" label for a pending quest contact.
-- @param table|nil pending
-- @return string
function IAPhoneDialogGUI.formatQuestCallLabel(pending)
	local name = pending ~= nil and pending.neighbour ~= nil and tostring(pending.neighbour.name or "") or ""
	local template = g_i18n ~= nil and g_i18n.getText ~= nil and g_i18n:getText("gui_phone_call_contact") or nil
	if template == nil or template == "" or template == "gui_phone_call_contact" then
		template = "Call %s"
	end
	return string.format(template, name)
end

--- Static entry point the button uses (also called by the playthrough harness so the test proves
--- exactly the code path of the physical button press).
-- @return boolean started
-- @return string|nil contact name
function IAPhoneDialogGUI.dialPendingQuestContact()
	local pending = IAPhoneDialogGUI.getPendingQuestCall()
	if pending == nil then
		return false, nil
	end
	local name = pending.neighbour ~= nil and tostring(pending.neighbour.name or "") or nil
	if IAQuestMeeting == nil or type(IAQuestMeeting.dialPendingPlayerCall) ~= "function" then
		return false, name
	end
	local started = IAQuestMeeting.dialPendingPlayerCall() == true
	if started and pending.neighbour ~= nil
		and IANeighbours ~= nil and type(IANeighbours.clearMissedCall) == "function" then
		IANeighbours.clearMissedCall(pending.neighbour)
		if type(IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen) == "function" then
			IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
		end
	end
	return started, name
end

--- Sync the quest call row with the current pending <playerDial> step.
-- @return table|nil pending
function IAPhoneDialogGUI:refreshQuestCallButton()
	local pending = IAPhoneDialogGUI.getPendingQuestCall()
	local button = getElement(self, "callQuestButton")
	local row = getElement(self, "questCallRow")
	-- The pending call button sits between the status line and the contact list, so the block moves
	-- down to keep both readable (profiles ia_phone_contactsBlock[WithQuest] in the XML).
	-- R19 / M6: the row belongs to the Phone app - the Social/Settings panels do not shift for it.
	local showQuestCall = pending ~= nil and self:currentScreen() == IAPhoneDialogGUI.SCREEN_PHONE
	if button ~= nil then
		if showQuestCall and type(button.setText) == "function" then
			button:setText(IAPhoneDialogGUI.formatQuestCallLabel(pending))
		end
		if type(button.setVisible) == "function" then
			button:setVisible(showQuestCall)
		end
	end
	if row ~= nil and type(row.setVisible) == "function" then
		row:setVisible(showQuestCall)
	end
	local blockProfile = showQuestCall and "ia_phone_contactsBlockWithQuest" or "ia_phone_contactsBlock"
	if self._contactsBlockProfile ~= blockProfile then
		self._contactsBlockProfile = blockProfile
		applyProfileIfPresent(self, "contactsBlockElement", blockProfile)
		-- R19 iteration 7: the quest variant is 102 px shorter, so the six contact rows need the
		-- 69 px row profiles (the geometry is in the XML, see ia_phone_contactRowQuest1..6).
		for i = 1, IAPhoneDialogGUI.CONTACT_ROWS do
			applyProfileIfPresent(self, "contactRow" .. i,
				(showQuestCall and "ia_phone_contactRowQuest" or "ia_phone_contactRow") .. i)
			applyProfileIfPresent(self, "contactSeparator" .. i,
				(showQuestCall and "ia_phone_contactSeparatorQuest" or "ia_phone_contactSeparator") .. i)
		end
	end
	return pending
end

--- Physical button press: dial the pending survey contact through the existing outgoing-call flow.
function IAPhoneDialogGUI:onClickCallQuestContact()
	local started = IAPhoneDialogGUI.dialPendingQuestContact()
	self:refreshPhoneScreenFromNeighboursState()
	if not started then
		IAprintDebug("IAPhoneDialogGUI:onClickCallQuestContact", "no pending quest call", nil, nil, nil)
	end
end

--- Repaint title / subtitle / message / action row from `IANeighbours._incomingPhonePayload` (also after
--- missed-call expiry while dialog stays open). When no incoming payload exists but an OUTGOING
--- (player-initiated) call is dialling, shows the "connecting" layout from
--- `IANeighbours._outgoingCallPayload` instead (red hang-up button + run time, no Answer button).
function IAPhoneDialogGUI:refreshPhoneScreenFromNeighboursState()
	if self._artVariantApplied ~= true then
		self:applyArtVariant()
	end
	-- R17: sync the quest survey call contact button first (nil while a call is in progress).
	local pendingQuestCall = self:refreshQuestCallButton()
	local payload = IANeighbours ~= nil and IANeighbours._incomingPhonePayload or nil
	local outgoing = nil
	if payload == nil and IANeighbours ~= nil then
		outgoing = IANeighbours._outgoingCallPayload
	end

	local title = getElement(self, "titleElement")
	local subtitle = getElement(self, "subtitleElement")
	local message = getElement(self, "messageElement")

	if payload ~= nil then
		self:setCallState(IAPhoneDialogGUI.CALL_STATE_INCOMING)
		local caller = payload.neighbourName ~= nil and tostring(payload.neighbourName) or l10nText("gui_phone_caller_unknown", "Someone")
		if title ~= nil then
			local template = g_i18n ~= nil and g_i18n:getText("gui_phone_title") or nil
			if template ~= nil and template ~= "" and template ~= "gui_phone_title" then
				title:setText(string.format(template, caller))
			else
				title:setText(caller)
			end
		end
		if subtitle ~= nil then
			local neighbour = findNeighbourById(payload.neighbourId)
			-- Role / farm line only when the neighbour is known; nothing is invented.
			subtitle:setText(neighbour ~= nil and tostring(neighbour.role or "") or "")
		end
		setTextIfPresent(message, l10nText("gui_phone_message", "Incoming call"))
	elseif outgoing ~= nil then
		self:setCallState(IAPhoneDialogGUI.CALL_STATE_OUTGOING)
		local caller = outgoing.neighbourName ~= nil and tostring(outgoing.neighbourName) or l10nText("gui_phone_caller_unknown", "Someone")
		setTextIfPresent(title, caller)
		setTextIfPresent(subtitle, "")
		if outgoing.noAnswer == true then
			-- Sleeping character (IANeighbours.startNoAnswerOutgoingCall): the dial never connects and
			-- the state ends by itself after OUTGOING_CALL_NO_ANSWER_SEC.
			setTextIfPresent(message, l10nText("gui_phone_no_answer", "No answer"))
			self:refreshCallRuntime()
		else
			local connecting = l10nText("gui_phone_connecting", "Calling %s...")
			if string.find(connecting, "%%s", 1, true) ~= nil then
				setTextIfPresent(message, string.format(connecting, caller))
			else
				setTextIfPresent(message, connecting)
			end
			self:refreshCallRuntime()
		end
	else
		self:setCallState(IAPhoneDialogGUI.CALL_STATE_IDLE)
		-- iPhone-like idle screen: the current app screen (Home grid / contact list / neighbour list /
		-- settings list) with the screen title in the header panel (refreshAppScreens). The former
		-- "no calls right now" sentence stays gone (R19).
		setTextIfPresent(subtitle, "")
		if message ~= nil then
			if pendingQuestCall ~= nil then
				-- R17: a survey call is waiting for the player's press; point at the contact button.
				local hint = l10nText("gui_phone_quest_call_hint", nil)
				local contactName = pendingQuestCall.neighbour ~= nil
					and tostring(pendingQuestCall.neighbour.name or "") or ""
				if hint ~= nil and string.find(hint, "%%s", 1, true) ~= nil then
					message:setText(string.format(hint, contactName))
				else
					message:setText(string.format("You can call %s now.", contactName))
				end
			else
				message:setText("")
			end
		end
		IAPhoneDialogGUI._contactPage = 1
	end

	self:refreshStatusBar()
	-- Paint the content of the active app screen (the contacts list for the Phone app).
	self:refreshAppScreens()
end

--- If the phone GUI is open, repaint it (used by IANeighbours on payload changes).
function IAPhoneDialogGUI.refreshPhoneScreenFromNeighboursStateIfOpen()
	if g_gui == nil or g_gui.guis == nil then
		return
	end
	-- R19: membership in the engine dialog list, not the stale `g_gui.currentDialog` name (see
	-- IANeighbours.isPhoneDialogInGuiStack).
	if IANeighbours ~= nil and type(IANeighbours.isPhoneDialogInGuiStack) == "function"
		and not IANeighbours.isPhoneDialogInGuiStack() then
		return
	end
	local gui = g_gui.guis["IAPhoneDialogGUI"]
	if gui ~= nil and gui.target ~= nil and gui.target.refreshPhoneScreenFromNeighboursState ~= nil then
		gui.target:refreshPhoneScreenFromNeighboursState()
	end
end

--- Gui:update(dt) calls this on every loaded dialog (dataS/scripts/gui/base/Gui.lua).
--- Keeps the status-band clock and the outgoing call run time ticking.
-- @param number dt milliseconds
function IAPhoneDialogGUI:update(dt)
	local superUpdate = IAPhoneDialogGUI:superClass().update
	if superUpdate ~= nil then
		superUpdate(self, dt)
	end
	-- The dialog element tree is kept loaded while the phone is closed; only tick while it is on screen.
	if IANeighbours == nil or type(IANeighbours.isPhoneDialogInGuiStack) ~= "function"
		or not IANeighbours.isPhoneDialogInGuiStack() then
		return
	end
	self._uiRefreshAccumMs = (self._uiRefreshAccumMs or 0) + (dt or 0)
	if self._uiRefreshAccumMs < IAPhoneDialogGUI.UI_REFRESH_MS then
		return
	end
	self._uiRefreshAccumMs = 0
	self:refreshStatusBar()
	if self._callState == IAPhoneDialogGUI.CALL_STATE_OUTGOING then
		self:refreshCallRuntime()
	end
end

function IAPhoneDialogGUI:onOpen()
	IAPhoneDialogGUI:superClass().onOpen(self)
	if IANeighbours ~= nil then
		-- R17 follow-up: the open shell is a HUD state, not a conversation. `incomingPhoneRingDialogOpen`
		-- is reserved for an actual incoming ring: when the player merely opens the phone to press the
		-- <playerDial> contact button, that flag used to make refreshActiveConversationState() report
		-- "phone_ring" and `startOutgoingQuestCompletionCall()` bailed on isPlayerInAnyConversation()
		-- — the contact button was dead while the phone was open
		-- (test_logs/quest_martin_survey_phone_open_defect.log).
		IANeighbours.phoneShellOpen = true
		if IANeighbours.hasPendingIncomingPhoneRing() then
			IANeighbours.incomingPhoneRingDialogOpen = true
		end
		-- Ring plays while the phone is closed; opening the phone stops it (incoming was audio-only until now).
		IANeighbours.stopIncomingCallRingSound()
	end
	-- R19 / M6: the shell always opens on its Home screen (app grid); the call layout still wins when a
	-- ring/dial is pending.
	IAPhoneDialogGUI._screen = IAPhoneDialogGUI.SCREEN_HOME
	IAPhoneDialogGUI._socialPage = 1
	IAPhoneDialogGUI._socialDetailNeighbourId = nil
	self:applyArtVariant()
	self:applyWallpaper()
	self:refreshPhoneScreenFromNeighboursState()
	if IANeighbours ~= nil and type(IANeighbours.logPhoneShell) == "function" then
		IANeighbours.logPhoneShell("IAPhoneDialogGUI:onOpen",
			"shell opened " .. IANeighbours.describePhoneShellState())
	end
end

--- Close the shell the way the player expects: remove it from the engine dialog list and reset the
--- HUD flags (also used by ESC / back, see inputEvent).
function IAPhoneDialogGUI:closeShellOnPlayerRequest(reason)
	local stateBefore = IANeighbours ~= nil and type(IANeighbours.describePhoneShellState) == "function"
		and IANeighbours.describePhoneShellState() or "n/a"
	if g_gui ~= nil and self.dialog ~= nil then
		local ok, err = IAsafeCall("IAPhoneDialogGUI.closeDialog",
			function() g_gui:closeDialog(self.dialog) end)
		if not ok then
			IAprintDebug("IAPhoneDialogGUI:closeShellOnPlayerRequest",
				("closeDialog failed: %s"):format(tostring(err)), nil, nil, nil)
		end
	end
	if IANeighbours ~= nil and type(IANeighbours.logPhoneShell) == "function" then
		IANeighbours.logPhoneShell("IAPhoneDialogGUI:closeShellOnPlayerRequest",
			("reason=%s before{%s} after{%s}"):format(tostring(reason), stateBefore,
				IANeighbours.describePhoneShellState()))
	end
end

function IAPhoneDialogGUI:onClose()
	if IANeighbours ~= nil then
		if IANeighbours._incomingPhonePayload ~= nil then
			-- Closing the shell without answering counts as a missed call (IncomingCallEndReason.
			-- PHONE_DIALOG_CLOSED, see IANeighbours.isMissedCallReason).
			IANeighbours.clearPendingIncomingPhoneOffer(IANeighbours.IncomingCallEndReason.PHONE_DIALOG_CLOSED)
		end
		-- Player closed the phone while an outgoing call was still dialling: cancel it (waiting tone stops).
		if IANeighbours._outgoingCallPayload ~= nil
			and type(IANeighbours.cancelOutgoingQuestCompletionCall) == "function" then
			IANeighbours.cancelOutgoingQuestCompletionCall(IANeighbours.OutgoingCallEndReason.PHONE_DIALOG_CLOSED)
		end
		IANeighbours.incomingPhoneRingDialogOpen = false
		IANeighbours.phoneShellOpen = false
		IANeighbours.stopIncomingCallRingSound()
	end
	if IANeighbours ~= nil and type(IANeighbours.logPhoneShell) == "function" then
		IANeighbours.logPhoneShell("IAPhoneDialogGUI:onClose",
			"shell closed " .. IANeighbours.describePhoneShellState())
	end
	local superOnClose = IAPhoneDialogGUI:superClass().onClose
	if superOnClose ~= nil then
		superOnClose(self)
	end
end

function IAPhoneDialogGUI:onClickAnswer()
	if IANeighbours == nil then
		return
	end
	-- Outgoing call still dialling: connect immediately (button is hidden in the calling layout;
	-- kept here so tests / keyboard paths can answer without waiting for the connect delay).
	if IANeighbours._outgoingCallPayload ~= nil
		and type(IANeighbours.answerOutgoingCallFromPayload) == "function" then
		IANeighbours.answerOutgoingCallFromPayload()
		return
	end
	local p = IANeighbours._incomingPhonePayload
	IANeighbours.clearPendingIncomingPhoneOffer(IANeighbours.IncomingCallEndReason.ANSWERED)
	self:closeShellOnPlayerRequest("answered")
	if p ~= nil then
		IANeighbours.answerIncomingPhoneFromPayload(p)
	end
end

--- Decline / Close / Hang up / ESC: one exit. Answering is not involved, so a pending incoming ring
--- is recorded as DECLINED (not missed) and a dialling outgoing call is cancelled.
function IAPhoneDialogGUI:onClickDecline()
	if IANeighbours ~= nil then
		if IANeighbours._outgoingCallPayload ~= nil
			and type(IANeighbours.cancelOutgoingQuestCompletionCall) == "function" then
			IANeighbours.cancelOutgoingQuestCompletionCall(IANeighbours.OutgoingCallEndReason.CANCELLED_BY_PLAYER)
		end
		IANeighbours.clearPendingIncomingPhoneOffer(IANeighbours.IncomingCallEndReason.DECLINED)
	end
	self:closeShellOnPlayerRequest("decline/close")
end

--- True while the incoming-ring layout is the visible phone state (B4: Enter accepts the call there).
--- `setCallState(CALL_STATE_INCOMING)` shows the call button row and the answer button, and that
--- layout is painted from the pending incoming payload; all three are checked, so the accept key can
--- never fire from a hidden view, another app screen or a running call.
-- @return boolean
function IAPhoneDialogGUI:isIncomingCallViewActive()
	if self._callState ~= IAPhoneDialogGUI.CALL_STATE_INCOMING then
		return false
	end
	if IANeighbours == nil or IANeighbours._incomingPhonePayload == nil then
		return false
	end
	local row = getElement(self, "callButtonRow")
	local answerButton = getElement(self, "answerButton")
	if row == nil or answerButton == nil
		or type(row.getIsVisible) ~= "function" or type(answerButton.getIsVisible) ~= "function" then
		return false
	end
	return row:getIsVisible() == true and answerButton:getIsVisible() == true
end

--- ESC / gamepad back reaches a dialog as InputAction.MENU_BACK through
--- `Gui:notifyControls` -> `currentListener.target:inputEvent` (external_docs/baseGameScripts/gui/base/Gui.lua:865).
--- `onEscPressed` of the old code was never called: in FS25 that name only exists as the
--- TextInputElement callback (`#onEscPressed`), and no base profile button carried
--- `inputAction="MENU_BACK"` any more after the R19 restyle — so ESC fell through to the game menu
--- and left the shell open. Handling MENU_BACK here closes the shell exactly like the Close button.
--- R19 / M6: inside an app ESC goes one level back (Social detail -> Social -> Home) and only closes the
--- shell on Home (or while a call layout is on screen) - see handleBackOrClose.
-- @param string action
-- @param number value
-- @param boolean|nil eventUsed
-- @return boolean eventUsed
function IAPhoneDialogGUI:inputEvent(action, value, eventUsed)
	eventUsed = IAPhoneDialogGUI:superClass().inputEvent(self, action, value, eventUsed)
	if eventUsed then
		return true
	end
	if InputAction ~= nil and InputAction.MENU_BACK ~= nil and action == InputAction.MENU_BACK then
		if self.inputDisableTime ~= nil and self.inputDisableTime > 0 then
			return false
		end
		IAPhoneDialogGUI.requestCloseFromEngineInput("menu_back")
		return true
	end
	-- B4: Enter / Return (InputAction.MENU_ACCEPT, the same navigation action the base game uses for
	-- menu accept) accepts a ringing call. Only while the incoming view is the visible state, and the
	-- existing accept handler runs - no duplicated answer logic and no extra keybind registration.
	if InputAction ~= nil and InputAction.MENU_ACCEPT ~= nil and action == InputAction.MENU_ACCEPT
		and self:isIncomingCallViewActive() then
		IAprintDebug("IAPhoneDialogGUI:inputEvent",
			"menu accept on the incoming-call view -> answer the call", nil, nil, nil)
		self:onClickAnswer()
		return true
	end
	return false
end

--- Shared ESC/back entry point (also used by the test harness so the proof drives production code).
--- One level up inside an app, close the shell on Home / during a call.
-- @param string reason
function IAPhoneDialogGUI.requestCloseFromEngineInput(reason)
	local gui = g_gui ~= nil and g_gui.guis ~= nil and g_gui.guis["IAPhoneDialogGUI"] or nil
	local controller = gui ~= nil and gui.target or nil
	if controller == nil then
		return false
	end
	if type(controller.handleBackOrClose) == "function" then
		controller:handleBackOrClose(reason)
		return true
	end
	controller:onClickDecline()
	return true
end

--- Kept for callers that still use the old name (tests / older console commands). In FS25 the
--- engine does not call it; `inputEvent` above is the hook that actually runs on ESC.
function IAPhoneDialogGUI:onEscPressed()
	self:handleBackOrClose("onEscPressed")
end
