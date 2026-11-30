--
-- IAConsoleCommands.lua — developer console commands for Fields of Stories.
--
-- Extracted verbatim from IANeighbours.lua (entry-point split); every symbol stays an
-- IANeighbours member so all existing IANeighbours:foo(...) call sites keep working.
--
function IANeighbours.registerConsoleCommands()
	if addConsoleCommand ~= nil then
		addConsoleCommand("iaForceFieldwork", "Fields of Stories: force a neighbour into a fieldwork situation", "consoleCommandIaForceFieldwork", IANeighbours, "[index|id|name]")
		addConsoleCommand("iaRebuildSchedule", "Fields of Stories: rebuild a neighbour's daily fieldwork schedule (regenerates contract offers)", "consoleCommandIaRebuildSchedule",
			IANeighbours, "[index|id|name]")
		addConsoleCommand("iaForceSituation", "Fields of Stories: force a neighbour into a specific situation (if eligible)", "consoleCommandIaForceSituation", IANeighbours,
			"[index|id|name]; [situationId]")
		addConsoleCommand("iaTriggerNextCall", "Fields of Stories: trigger the next incoming phone call now (bypasses cooldowns)", "consoleCommandIaTriggerNextCall", IANeighbours,
			"[neighbour index|id|name]")
		addConsoleCommand("iaToggleVehiclePresenceDebug", "Fields of Stories: toggle map-wide vehicle/attachment presence debug markers", "consoleCommandIaToggleVehiclePresenceDebug", IANeighbours)
		addConsoleCommand("iaToggleFieldworkBorderDebug", "Fields of Stories: toggle fieldwork border/alignment debug markers (all active fieldworks)",
			"consoleCommandIaToggleFieldworkBorderDebug", IANeighbours)
		addConsoleCommand("iaToggleFieldMissionProbeDebug", "Fields of Stories: toggle field-outcome mission probe debug markers (active phone contracts)",
			"consoleCommandIaToggleFieldMissionProbeDebug", IANeighbours)
		addConsoleCommand("iaToggleGrassFoliageDebug", "Fields of Stories: toggle 0.5m-grid grass foliage fill level debug markers (GRASS_MOWING missions)",
			"consoleCommandIaToggleGrassFoliageDebug", IANeighbours)
		addConsoleCommand("iaShowFieldProbes", "Fields of Stories: show ring+grid probe debug markers for a field by farmland ID", "consoleCommandIaShowFieldProbes", IANeighbours, "[farmlandId]")
		addConsoleCommand("iaDumpGrowthStates", "Fields of Stories: dump all growth state names via getFruitTypeGrowthStateName (optional fruit name filter)",
			"consoleCommandIaDumpGrowthStates", IANeighbours, "[fruitName]")
		addConsoleCommand("iaDumpSeedCalendar", "Fields of Stories: dump current month/period + planting calendar for all fruit types", "consoleCommandIaDumpSeedCalendar",
			IANeighbours, "[fruitNameFilter]")
		addConsoleCommand("iaSpawnPlaceable", "Fields of Stories: spawn a placeable at the player position (optional: xmlFilename)", "consoleCommandIaSpawnPlaceable", IANeighbours, "[xmlFilename]")
		addConsoleCommand("iaSpawnPart",
			"Fields of Stories: spawn a movable spare/construction part in front of the player (spareTine, spareTractorWheel, shedPad, shedRoofPanelMid ...)", "consoleCommandIaSpawnPart",
			IANeighbours, "[name]; [distance]")
		addConsoleCommand("iaSpawnPickup", "Fields of Stories: spawn a hand-pickable quest pickup in front of the player (documents, parcel, watercanister)",
			"consoleCommandIaSpawnPickup", IANeighbours, "[name]; [distance]")
		addConsoleCommand("iaSpawnFieldSurveyDownArrow", "Fields of Stories: spawn the static field-survey arrow marker in front of the player",
			"consoleCommandIaSpawnFieldSurveyDownArrow", IANeighbours, "[distance]")
		addConsoleCommand("iaSiloAccessTest", "Fields of Stories (TEMP): test silo access — dump silo data for current mission's farmer", "consoleCommandIaSiloAccessTest", IANeighbours)
		addConsoleCommand("iaSiloSetForeign", "Fields of Stories (TEMP): set foreignSilo=true on all farmer silos", "consoleCommandIaSiloSetForeign", IANeighbours)
		addConsoleCommand("iaSiloSetFarm1", "Fields of Stories (TEMP): set ownerFarmId=1 on all farmer silos (revert with iaSiloSetFarm99)", "consoleCommandIaSiloSetFarm1", IANeighbours)
		addConsoleCommand("iaSiloSetFarm99", "Fields of Stories (TEMP): restore ownerFarmId=99 on all farmer silos", "consoleCommandIaSiloSetFarm99", IANeighbours)
		addConsoleCommand("iaSiloStationFarm1", "Fields of Stories (TEMP): set unloadingStation+loadingStation.ownerFarmId=1 on all silos", "consoleCommandIaSiloStationFarm1", IANeighbours)
		addConsoleCommand("iaSiloStationRestore", "Fields of Stories (TEMP): restore unloadingStation+loadingStation.ownerFarmId on all silos", "consoleCommandIaSiloStationRestore", IANeighbours)
		addConsoleCommand("iaSiloDumpFuncs", "Fields of Stories (TEMP): dump all functions on unloadingStation, loadingStation, storageSystem to find access gate",
			"consoleCommandIaSiloDumpFuncs", IANeighbours)
		addConsoleCommand("iaSiloHookTest", "Fields of Stories (TEMP): test silo access hooks — show status, mark/unmark a silo, verify getIsFillAllowedFromFarm",
			"consoleCommandIaSiloHookTest", IANeighbours)
		addConsoleCommand("iaCyclePlaceSize", "Fields of Stories: cycle placeable tool size (1-5) for construction preview", "consoleCommandIaCyclePlaceSize", IANeighbours)
		addConsoleCommand("iaHarvestTrack", "Fields of Stories (TEMP): show harvest tracking state for all active FoS missions", "consoleCommandIaHarvestTrack", IANeighbours)
		addConsoleCommand("iaToggleDebug", "Fields of Stories: toggle the debug log (IANeighbours.debug) and print the new state", "consoleCommandIaToggleDebug", IANeighbours)
		addConsoleCommand("iaTogglePresenceDebug", "Fields of Stories: toggle equipment presence and reconcile debug logging", "consoleCommandIaTogglePresenceDebug", IANeighbours)
		addConsoleCommand("iaForcePlace", "Fields of Stories (debug): pin situation place selection to a place id (off = normal selection)", "consoleCommandIaForcePlace", IANeighbours,
			"<placeId|off>")
		addConsoleCommand("iaSpawnStepMode", "Fields of Stories (debug): pause situation spawning before tractor placement and before attaching (on|off)",
			"consoleCommandIaSpawnStepMode", IANeighbours, "<on|off>")
		addConsoleCommand("iaSpawnStep", "Fields of Stories (debug): run one spawn sub-step: info|tractor|teleport|physics|attach|fill|fold|unfold|finish|auto",
			"consoleCommandIaSpawnStep", IANeighbours, "<neighbour>; <step>; [back|front]")
		addConsoleCommand("iaExpireSituation", "Fields of Stories (debug): expire the neighbour's active situation now (runs the normal expiry, incl. AutoDrive drive injection)",
			"consoleCommandIaExpireSituation", IANeighbours, "<neighbour>")
		addConsoleCommand("iaForceNextSituation", "Fields of Stories (debug): pin the situation id used for the neighbour's next situation pick (one-shot; off = clear)",
			"consoleCommandIaForceNextSituation", IANeighbours, "<neighbour>; <situationId|off>")
		addConsoleCommand("iaStartQuest", "Fields of Stories: force-start a quest by id (bypasses start conditions)", "consoleCommandIaStartQuest", IANeighbours, "[questId]")
		addConsoleCommand("iaResetQuest", "Fields of Stories: reset a quest runtime back to not_started", "consoleCommandIaResetQuest", IANeighbours, "[questId]")
		addConsoleCommand("iaProbeDirt", "Fields of Stories: print dirt amount (0..1) of the current/nearest vehicle", "consoleCommandIaProbeDirt", IANeighbours)
		addConsoleCommand("iaSetDirt", "Fields of Stories: set dirt amount (0..1) of the current/nearest vehicle", "consoleCommandIaSetDirt", IANeighbours, "<0..1>")
		addConsoleCommand("iaAddDirt", "Fields of Stories: add dirt amount (0..1) to the current/nearest vehicle", "consoleCommandIaAddDirt", IANeighbours, "<0..1>")
		addConsoleCommand("iaProbeWear", "Fields of Stories: print damage amount (0..1) of the current/nearest vehicle", "consoleCommandIaProbeWear", IANeighbours)
		addConsoleCommand("iaSetDamage", "Fields of Stories: set damage amount (0..1) of the current/nearest vehicle", "consoleCommandIaSetDamage", IANeighbours, "<0..1>")
		addConsoleCommand("iaRepairVehicle", "Fields of Stories: repair the current/nearest vehicle", "consoleCommandIaRepairVehicle", IANeighbours)
		addConsoleCommand("iaProbeFuel", "Fields of Stories: print fuel litres of the current/nearest motorized vehicle", "consoleCommandIaProbeFuel", IANeighbours)
		addConsoleCommand("iaProbeWeather", "Fields of Stories: print the normalized weather bucket", "consoleCommandIaProbeWeather", IANeighbours)
		addConsoleCommand("iaProbeSnow", "Fields of Stories: print snow system availability, state and depth", "consoleCommandIaProbeSnow", IANeighbours)
		addConsoleCommand("iaPlayNpcGesture", "Fields of Stories: play a gesture clip on the nearest visible NPC (best-effort)", "consoleCommandIaPlayNpcGesture", IANeighbours, "<clipName>")
		addConsoleCommand("iaTestQuestOffer", "Fields of Stories: simulate the quest offer flow for a quest id", "consoleCommandIaTestQuestOffer", IANeighbours, "<questId>")
		-- R24 M7: verify the `forest` position selector (50 m cells, >= 30 trees, border + slope filters)
		addConsoleCommand("iaForestCheck",
			"Fields of Stories: scan the map for forest chunks (50 m cells, >= 30 trees, map-border and slope filters) and test the `forest` position selector (optional: [minTrees]; [maxChunks])",
			"consoleCommandIaForestCheck", IANeighbours, "[minTrees]; [maxChunks]")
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
end

--- Developer console: iaToggleDebug — flips the master debug log switch (IANeighbours.debug).
--- R17: debug defaults to false so a normal session does not flood the log (or the structured test
--- bridge inside IAprintDebug) frame after frame.
function IANeighbours:consoleCommandIaToggleDebug()
	IANeighbours.debug = not IANeighbours.debug
	IAprintConsole("IANeighbours:consoleCommandIaToggleDebug", "[iaToggleDebug] IANeighbours.debug=" .. tostring(IANeighbours.debug)
		.. (IANeighbours.debug and " (debug logging ON)" or " (debug logging OFF)"))
end

function IANeighbours:consoleCommandIaTogglePresenceDebug()
	IANeighbours.debugPresence = not IANeighbours.debugPresence
	IAprintConsole("IANeighbours:consoleCommandIaTogglePresenceDebug", "[iaTogglePresenceDebug] IANeighbours.debugPresence=" .. tostring(IANeighbours.debugPresence)
		.. (IANeighbours.debugPresence and " (presence/reconcile logging ON)" or " (presence/reconcile logging OFF)"))
end

--- Developer console: iaToggleVehiclePresenceDebug
function IANeighbours:consoleCommandIaToggleVehiclePresenceDebug()
	IANeighbours.debugVehiclePresencePositions = not IANeighbours.debugVehiclePresencePositions
	IAprintConsole("IANeighbours:consoleCommandIaToggleVehiclePresenceDebug", "[iaToggleVehiclePresenceDebug] debugVehiclePresencePositions=" .. tostring(IANeighbours.debugVehiclePresencePositions))
end

--- Developer console: iaToggleFieldworkBorderDebug
function IANeighbours:consoleCommandIaToggleFieldworkBorderDebug()
	IANeighbours.debugFieldworkBorderGeometry = not IANeighbours.debugFieldworkBorderGeometry
	IAprintConsole("IANeighbours:consoleCommandIaToggleFieldworkBorderDebug", "[iaToggleFieldworkBorderDebug] debugFieldworkBorderGeometry=" .. tostring(IANeighbours.debugFieldworkBorderGeometry))
end

--- Developer console: iaToggleFieldMissionProbeDebug
function IANeighbours:consoleCommandIaToggleFieldMissionProbeDebug()
	IANeighbours.debugFieldMissionProbes = not IANeighbours.debugFieldMissionProbes
	IAprintConsole("IANeighbours:consoleCommandIaToggleFieldMissionProbeDebug", "[iaToggleFieldMissionProbeDebug] debugFieldMissionProbes=" .. tostring(IANeighbours.debugFieldMissionProbes))
	if IAFieldOutcomeMission ~= nil and type(IAFieldOutcomeMission.syncProbeDebugMarkersForAllActive) == "function" then
		IAFieldOutcomeMission.syncProbeDebugMarkersForAllActive()
	end
end

--- Developer console: iaToggleGrassFoliageDebug
function IANeighbours:consoleCommandIaToggleGrassFoliageDebug()
	IANeighbours.debugGrassFoliageFill = not IANeighbours.debugGrassFoliageFill
	IAprintConsole("IANeighbours:consoleCommandIaToggleGrassFoliageDebug", "[iaToggleGrassFoliageDebug] debugGrassFoliageFill=" .. tostring(IANeighbours.debugGrassFoliageFill))
	if IAFieldOutcomeMission ~= nil and type(IAFieldOutcomeMission.syncGrassFoliageDebugMarkersForAllActive) == "function" then
		IAFieldOutcomeMission.syncGrassFoliageDebugMarkersForAllActive()
	end
end

--- Developer console: iaShowFieldProbes [farmlandId]
function IANeighbours:consoleCommandIaShowFieldProbes(farmlandIdStr)
	local farmlandId = tonumber(farmlandIdStr)
	if farmlandId == nil then
		IAprintConsole("IANeighbours:consoleCommandIaShowFieldProbes", "[iaShowFieldProbes] usage: iaShowFieldProbes <farmlandId>")
		return
	end
	if IAHelper_getFieldForFarmlandId == nil then
		IAprintConsole("IANeighbours:consoleCommandIaShowFieldProbes", "[iaShowFieldProbes] IAHelper_getFieldForFarmlandId not available")
		return
	end
	local field = IAHelper_getFieldForFarmlandId(farmlandId)
	if field == nil then
		IAprintConsole("IANeighbours:consoleCommandIaShowFieldProbes", "[iaShowFieldProbes] no field found for farmlandId=" .. tostring(farmlandId))
		return
	end
	if IAHelper_showFieldProbesDebug == nil then
		IAprintConsole("IANeighbours:consoleCommandIaShowFieldProbes", "[iaShowFieldProbes] IAHelper_showFieldProbesDebug not available")
		return
	end
	IAHelper_showFieldProbesDebug(field)
end

--- TEMP developer console: iaCombinePipeInfo
-- Find the nearest combine with a movable pipe (auger spout) and print its
-- spec_pipe state fields so we can verify the fold-in mapping before wiring it
-- into spawn/parking. Remove together with iaFoldCombinePipe.
function IANeighbours:consoleCommandIaCombinePipeInfo()
	local refX, refY, refZ = self:resolvePlayerRefPosition()
	if refX == nil then
		IAprintConsole("IANeighbours:consoleCommandIaCombinePipeInfo", "[iaCombinePipeInfo] could not resolve player position")
		return
	end
	local vehicle, distSq = IAHelper_findNearestVehicleWithPipe(refX, refY, refZ)
	if vehicle == nil then
		IAprintConsole("IANeighbours:consoleCommandIaCombinePipeInfo", "[iaCombinePipeInfo] no combine with a movable pipe found")
		return
	end
	local spec = vehicle.spec_pipe
	local name = (vehicle.getFullName ~= nil) and vehicle:getFullName() or tostring(vehicle)
	IAprintConsole("IANeighbours:consoleCommandIaCombinePipeInfo", string.format("[iaCombinePipeInfo] %s (dist=%.1fm)", tostring(name), math.sqrt(distSq or 0)))
	IAprintConsole("IANeighbours:consoleCommandIaCombinePipeInfo", string.format("  currentState=%s targetState=%s foldMinState=%s foldMaxState=%s",
		tostring(spec.currentState), tostring(spec.targetState),
		tostring(spec.foldMinState), tostring(spec.foldMaxState)))
	IAprintConsole("IANeighbours:consoleCommandIaCombinePipeInfo", string.format("  hasMovablePipe=%s anim=%s foldMinTime=%s foldMaxTime=%s",
		tostring(spec.hasMovablePipe), tostring(spec.animation and spec.animation.name),
		tostring(spec.foldMinTime), tostring(spec.foldMaxTime)))
end

--- TEMP developer console: iaFoldCombinePipe
-- Find the nearest combine with a movable pipe and fold its auger spout in via
-- IAHelper_foldCombinePipeIn (the production logic). Remove this command once the
-- spawn/parking wiring is verified.
function IANeighbours:consoleCommandIaFoldCombinePipe()
	local refX, refY, refZ = self:resolvePlayerRefPosition()
	if refX == nil then
		IAprintConsole("IANeighbours:consoleCommandIaFoldCombinePipe", "[iaFoldCombinePipe] could not resolve player position")
		return
	end
	local vehicle, distSq = IAHelper_findNearestVehicleWithPipe(refX, refY, refZ)
	if vehicle == nil then
		IAprintConsole("IANeighbours:consoleCommandIaFoldCombinePipe", "[iaFoldCombinePipe] no combine with a movable pipe found")
		return
	end
	local ok, msg = IAHelper_foldCombinePipeIn(vehicle)
	local name = (vehicle.getFullName ~= nil) and vehicle:getFullName() or tostring(vehicle)
	IAprintConsole("IANeighbours:consoleCommandIaFoldCombinePipe", string.format("[iaFoldCombinePipe] %s (dist=%.1fm) -> ok=%s %s",
		tostring(name), math.sqrt(distSq or 0), tostring(ok), tostring(msg)))
end

--- TEMP developer console: iaUnfoldCombinePipe
-- Find the nearest combine with a movable pipe and unfold its auger spout out via
-- IAHelper_unfoldCombinePipeOut. Counterpart of iaFoldCombinePipe.
function IANeighbours:consoleCommandIaUnfoldCombinePipe()
	local refX, refY, refZ = self:resolvePlayerRefPosition()
	if refX == nil then
		IAprintConsole("IANeighbours:consoleCommandIaUnfoldCombinePipe", "[iaUnfoldCombinePipe] could not resolve player position")
		return
	end
	local vehicle, distSq = IAHelper_findNearestVehicleWithPipe(refX, refY, refZ)
	if vehicle == nil then
		IAprintConsole("IANeighbours:consoleCommandIaUnfoldCombinePipe", "[iaUnfoldCombinePipe] no combine with a movable pipe found")
		return
	end
	local ok, msg = IAHelper_unfoldCombinePipeOut(vehicle)
	local name = (vehicle.getFullName ~= nil) and vehicle:getFullName() or tostring(vehicle)
	IAprintConsole("IANeighbours:consoleCommandIaUnfoldCombinePipe", string.format("[iaUnfoldCombinePipe] %s (dist=%.1fm) -> ok=%s %s",
		tostring(name), math.sqrt(distSq or 0), tostring(ok), tostring(msg)))
end

--- TEMP developer console: consoleCommandIaOpenConstruction
function IANeighbours:consoleCommandIaOpenConstruction()
    if g_gui ~= nil then
        IAprintConsole("IANeighbours:consoleCommandIaOpenConstruction", "[iaOpenConstruction] trying g_gui:showGui")
        g_gui:showGui("ConstructionScreen")
    end
end

--- Developer console: iaHudForceShow — toggle the construction-place HUD overlay to always draw.
function IANeighbours:consoleCommandIaHudForceShow()
	if IAHud == nil then
		IAprintConsole("IANeighbours:consoleCommandIaHudForceShow", "[iaHudForceShow] IAHud not available")
		return
	end
	IAHud.forceShow = not IAHud.forceShow
	IAprintConsole("IANeighbours:consoleCommandIaHudForceShow", "[iaHudForceShow] forceShow = " .. tostring(IAHud.forceShow))
end

--- Developer console: iaHudDebugDraw — toggle per-frame debug logging from IAHud:draw().
function IANeighbours:consoleCommandIaHudDebugDraw()
	if IAHud == nil then
		IAprintConsole("IANeighbours:consoleCommandIaHudDebugDraw", "[iaHudDebugDraw] IAHud not available")
		return
	end
	IAHud.debugDraw = not IAHud.debugDraw
	IAprintConsole("IANeighbours:consoleCommandIaHudDebugDraw", "[iaHudDebugDraw] debugDraw = " .. tostring(IAHud.debugDraw))
end


--- Developer console: iaSpawnPlaceable
-- Spawn a placeable at the player's current position. Uses IAPlaceableHelper.spawnPlaceable.
-- Optional argument: store item XML path (defaults to the delivery silo XML).
function IANeighbours:consoleCommandIaSpawnPlaceable(xmlFilename)
	if IAPlaceableHelper == nil or type(IAPlaceableHelper.spawnPlaceable) ~= "function" then
		IAprintConsole("IANeighbours:consoleCommandIaSpawnPlaceable", "[iaSpawnPlaceable] IAPlaceableHelper.spawnPlaceable not available")
		return
	end
	local refX, refY, refZ = self:resolvePlayerRefPosition()
	if refX == nil then
		IAprintConsole("IANeighbours:consoleCommandIaSpawnPlaceable", "[iaSpawnPlaceable] could not resolve player position")
		return
	end
	local xml = (type(xmlFilename) == "string" and xmlFilename:match("^%s*(.-)%s*$") ~= "") and xmlFilename:match("^%s*(.-)%s*$")
		or (IAFieldOutcomeDeliveryHelper ~= nil and IAFieldOutcomeDeliveryHelper.DELIVERY_SILO_XML)
		or "data/placeables/mapUS/storage/storage.xml"
	local farmId = g_currentMission ~= nil and type(g_currentMission.getFarmId) == "function" and g_currentMission:getFarmId() or 1
	IAprintConsole("IANeighbours:consoleCommandIaSpawnPlaceable", string.format("[iaSpawnPlaceable] spawning '%s' at (%.1f, %.1f, %.1f) farmId=%d", xml, refX, refY, refZ, farmId))
	IAPlaceableHelper.spawnPlaceable(xml, refX, refY, refZ, 0, farmId,
		function(placeable, errorMsg)
			if placeable ~= nil then
				IAprintConsole("IANeighbours:consoleCommandIaSpawnPlaceable", string.format("[iaSpawnPlaceable] OK — placeable spawned at (%.1f, %.1f, %.1f)", refX, refY, refZ))
			else
				IAprintConsole("IANeighbours:consoleCommandIaSpawnPlaceable", "[iaSpawnPlaceable] FAILED: " .. tostring(errorMsg))
			end
		end
	)
end


--- Spare parts + shed construction kit (helper/3d/build_spare_parts.py, helper/3d/build_shed_parts.py).
--- Loose PhysicsObjects, same pattern as data/waterCanister_pickup.i3d: one dynamic,
--- non-rendered convex body with the visual shape(s) as children.
--- Quest pickups (data/*_pickup.i3d) for the iaSpawnPickup dev command.
IANeighbours.PICKUP_FILES = {
-- documents
documents = "data/documents_pickup.i3d",
-- parcel
parcel = "data/parcel_pickup.i3d",
-- watercanister
watercanister = "data/waterCanister_pickup.i3d",
}
--- Mass in kg used when spawning a pickup by hand (the quest steps use 5 / 10 / 20 kg).
IANeighbours.PICKUP_MASSES = {
documents = 5,
parcel = 10,
watercanister = 20,
}

IANeighbours.SPARE_PART_FILES = {
-- claas/arion400
fendertractor = "data/spareParts/claas/arion400/fenderTractor.i3d",
-- claas/jaguar990TT
pipeunloader = "data/spareParts/claas/jaguar990TT/pipeUnloader.i3d",
-- claas/lexion8900
cylinderunloader = "data/spareParts/claas/lexion8900/cylinderUnloader.i3d",
-- easyShed/easyShed01
shedpad = "data/spareParts/easyShed/easyShed01/shedPad.i3d",
shedpostlong = "data/spareParts/easyShed/easyShed01/shedPostLong.i3d",
shedpostshort = "data/spareParts/easyShed/easyShed01/shedPostShort.i3d",
shedroofpanelfront = "data/spareParts/easyShed/easyShed01/shedRoofPanelFront.i3d",
shedroofpanelmid = "data/spareParts/easyShed/easyShed01/shedRoofPanelMid.i3d",
shedroofpanelrear = "data/spareParts/easyShed/easyShed01/shedRoofPanelRear.i3d",
shedwallpanel = "data/spareParts/easyShed/easyShed01/shedWallPanel.i3d",
-- horsch/maestro2450SV
hosehydraulic = "data/spareParts/horsch/maestro2450SV/hoseHydraulic.i3d",
-- horsch/tiger8MT
sharecultivator = "data/spareParts/horsch/tiger8MT/shareCultivator.i3d",
-- international/cvSeries
doortruck = "data/spareParts/international/cvSeries/doorTruck.i3d",
-- kuhn/maxima3TIL
discseeder = "data/spareParts/kuhn/maxima3TIL/discSeeder.i3d",
-- planET/bga1mw_mixers
pipemixer = "data/spareParts/planET/bga1mw_mixers/pipeMixer.i3d",
-- scharmuller/scharmullerHitches
hitchballcoupling = "data/spareParts/scharmuller/scharmullerHitches/hitchBallCoupling.i3d",
hitchclevis = "data/spareParts/scharmuller/scharmullerHitches/hitchClevis.i3d",
-- schwarzmueller/timberTrailer
fendertrailer = "data/spareParts/schwarzmueller/timberTrailer/fenderTrailer.i3d",
-- summersMfg/superChisel
tinecultivator = "data/spareParts/summersMfg/superChisel/tineCultivator.i3d",
-- valtra/sSeries
displayarmrest = "data/spareParts/valtra/sSeries/displayArmrest.i3d",
displayterminal = "data/spareParts/valtra/sSeries/displayTerminal.i3d",
fenderfrontleft = "data/spareParts/valtra/sSeries/fenderFrontLeft.i3d",
fenderfrontright = "data/spareParts/valtra/sSeries/fenderFrontRight.i3d",
fenderrear = "data/spareParts/valtra/sSeries/fenderRear.i3d",
frontcylinderleft = "data/spareParts/valtra/sSeries/frontCylinderLeft.i3d",
frontcylinderright = "data/spareParts/valtra/sSeries/frontCylinderRight.i3d",
frontlift = "data/spareParts/valtra/sSeries/frontLift.i3d",
lowerlinkleft = "data/spareParts/valtra/sSeries/lowerLinkLeft.i3d",
lowerlinkright = "data/spareParts/valtra/sSeries/lowerLinkRight.i3d",
mirrorarmleft = "data/spareParts/valtra/sSeries/mirrorArmLeft.i3d",
mirrorarmright = "data/spareParts/valtra/sSeries/mirrorArmRight.i3d",
ptocover = "data/spareParts/valtra/sSeries/ptoCover.i3d",
seatpassenger = "data/spareParts/valtra/sSeries/seatPassenger.i3d",
seattractor = "data/spareParts/valtra/sSeries/seatTractor.i3d",
steeringcolumn = "data/spareParts/valtra/sSeries/steeringColumn.i3d",
steeringwheel = "data/spareParts/valtra/sSeries/steeringWheel.i3d",
tirefront = "data/spareParts/valtra/sSeries/tireFront.i3d",
tirerear = "data/spareParts/valtra/sSeries/tireRear.i3d",
toplinkholder = "data/spareParts/valtra/sSeries/topLinkHolder.i3d",
toplinkhydraulic = "data/spareParts/valtra/sSeries/topLinkHydraulic.i3d",
wheelfront = "data/spareParts/valtra/sSeries/wheelFront.i3d",
wheelrear = "data/spareParts/valtra/sSeries/wheelRear.i3d",
worklightroof = "data/spareParts/valtra/sSeries/workLightRoof.i3d",
}
IANeighbours.spawnedSpareParts = {}

--- Developer console: iaSpawnPart
-- Spawn one movable spare/construction part in front of the player. The parts are plain
-- PhysicsObjects, so runtime-spawned nodes need register() only (no onCreateObjectSystem,
-- that is map-load only).
-- @param string|nil partName e.g. spareTine, spareTractorWheel, shedRoofPanelMid, shedPad
-- @param number|nil distance metres in front of the player (default 6, clamped 3..60)
--- Spawn a loose PhysicsObject in front of the player, ready to be picked up and strapped down.
--- Tension belts only fasten objects that implement the mount interface
--- (getSupportsTensionBelts / getMeshNodes / getTensionBeltNodeId); a bare PhysicsObject has none of
--- those, so the belt ignores it. Same wiring IAQuestItemProvisioning uses for quest items.
--- Returns the object plus the spawn pose, or nil when spawning failed.
function IANeighbours:spawnLoosePhysicsObject(rel, label, distance, massKg)
	if g_currentMission == nil or PhysicsObject == nil or g_i3DManager == nil then
		IAprintDebug("IANeighbours:spawnLoosePhysicsObject", "[" .. label .. "] physics object spawning unavailable")
		return nil
	end
	local refX, refY, refZ = self:resolvePlayerRefPosition()
	if refX == nil then
		IAprintConsole("IANeighbours:spawnLoosePhysicsObject", "[" .. label .. "] could not resolve player position")
		return nil
	end
	local dist = math.max(3, math.min(60, tonumber(distance) or 6))
	local yaw = 0
	local dirX, dirZ = nil, nil
	local vehicle = g_localPlayer ~= nil and g_localPlayer.getCurrentVehicle and g_localPlayer:getCurrentVehicle()
	if vehicle ~= nil and vehicle.rootNode ~= nil and localDirectionToWorld ~= nil then
		local dx, _, dz = localDirectionToWorld(vehicle.rootNode, 0, 0, 1)
		dirX, dirZ = dx, dz
	elseif g_localPlayer ~= nil and type(g_localPlayer.getMovementYaw) == "function" then
		yaw = g_localPlayer:getMovementYaw() or 0
		dirX, dirZ = math.sin(yaw), math.cos(yaw)
	end
	if dirX ~= nil and dirZ ~= nil then
		local len = math.sqrt(dirX * dirX + dirZ * dirZ)
		if len > 1e-4 then
			dirX, dirZ = dirX / len, dirZ / len
			yaw = (MathUtil ~= nil and MathUtil.getYRotationFromDirection ~= nil)
				and MathUtil.getYRotationFromDirection(dirX, dirZ) or math.atan2(dirX, dirZ)
			refX, refZ = refX + dirX * dist, refZ + dirZ * dist
		end
	end
	local y = refY
	if g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
		y = getTerrainHeightAtWorldPos(g_terrainNode, refX, 0, refZ) + 0.3
	end
	local filename = Utils.getFilename(rel, IANeighbours.dir)
	local root = g_i3DManager:loadSharedI3DFile(filename, false, false)
	if root == nil or root == 0 then
		IAprintConsole("IANeighbours:spawnLoosePhysicsObject", "[" .. label .. "] FAILED to load " .. tostring(filename))
		return nil
	end
	local part = getChildAt(root, 0)
	link(getRootNode(), part)
	delete(root)
	local ok, obj = IAsafeCall("IAConsoleCommands.createPhysicsObject",
		function() return PhysicsObject.new(g_currentMission:getIsServer(), g_currentMission:getIsClient()) end)
	if not ok or obj == nil then
		IAprintConsole("IANeighbours:spawnLoosePhysicsObject", "[" .. label .. "] PhysicsObject allocation failed")
		return nil
	end
	IAsafeCall("IAConsoleCommands.setPhysicsObjectNode", obj.setNodeId, obj, part)
	setTranslation(part, refX, y, refZ)
	setRotation(part, 0, yaw, 0)

	-- belt interface: without it the tension belt never considers the object
	local visualShapes = {}
	local function collectShapes(node)
		if node == nil then
			return
		end
		if getHasClassId(node, ClassIds.SHAPE) then
			table.insert(visualShapes, node)
		end
		for i = 0, getNumOfChildren(node) - 1 do
			collectShapes(getChildAt(node, i))
		end
	end
	for i = 0, getNumOfChildren(part) - 1 do
		collectShapes(getChildAt(part, i))
	end
	obj.tensionBeltMeshes = visualShapes
	obj.getSupportsTensionBelts = function() return true end
	obj.getMeshNodes = function() return obj.tensionBeltMeshes end
	obj.getTensionBeltNodeId = function() return obj.nodeId end

	-- rest on the trailer instead of rolling away, and allow a forced mass (kg)
	if setAngularDamping ~= nil then
		IAsafeCall("IAConsoleCommands.setAngularDamping", setAngularDamping, part, 1.0)
	end
	if setLinearDamping ~= nil then
		IAsafeCall("IAConsoleCommands.setLinearDamping", setLinearDamping, part, 0.3)
	end
	local mass = tonumber(massKg)
	if mass ~= nil and mass > 0 then
		obj.isPallet = true
		IAsafeCall("IAConsoleCommands.setMass", setMass, part, mass / 1000)
		local massTons = mass / 1000
		obj.getTotalMass = function() return massTons end
	end

	IAsafeCall("IAConsoleCommands.registerPhysicsObject", obj.register, obj)
	return obj, refX, y, refZ, yaw
end

function IANeighbours:consoleCommandIaSpawnPart(partName, distance)
	local key = type(partName) == "string" and string.lower(partName:match("^%s*(.-)%s*$")) or ""
	local rel = IANeighbours.SPARE_PART_FILES[key]
	if rel == nil then
		IAprintConsole("IANeighbours:consoleCommandIaSpawnPart", "[iaSpawnPart] unknown part '" .. tostring(partName) .. "' — e.g. spareTine, spareTractorWheel, shedPad, shedRoofPanelMid")
		return
	end
	local obj, x, y, z, yaw = self:spawnLoosePhysicsObject(rel, "iaSpawnPart", distance)
	if obj == nil then
		return
	end
	table.insert(IANeighbours.spawnedSpareParts, obj)
	IAprintConsole("IANeighbours:consoleCommandIaSpawnPart", string.format("[iaSpawnPart] OK — %s at (%.1f, %.1f, %.1f) yaw=%.0f", key, x, y, z, math.deg(yaw)))
end

--- Dev helper: spawn one of the mod's quest pickups so it can be compared with the spare parts.
function IANeighbours:consoleCommandIaSpawnPickup(itemName, distance)
	local key = type(itemName) == "string" and string.lower(itemName:match("^%s*(.-)%s*$")) or ""
	local rel = IANeighbours.PICKUP_FILES[key]
	if rel == nil then
		IAprintConsole("IANeighbours:consoleCommandIaSpawnPickup", "[iaSpawnPickup] unknown item '" .. tostring(itemName) .. "' — documents, parcel, watercanister")
		return
	end
	local obj, x, y, z, yaw = self:spawnLoosePhysicsObject(rel, "iaSpawnPickup", distance, IANeighbours.PICKUP_MASSES[key])
	if obj == nil then
		return
	end
	table.insert(IANeighbours.spawnedSpareParts, obj)
	IAprintConsole("IANeighbours:consoleCommandIaSpawnPickup", string.format("[iaSpawnPickup] OK — %s at (%.1f, %.1f, %.1f) yaw=%.0f", key, x, y, z, math.deg(yaw)))
end

--- Dev-only visual check for the static, non-physics field-survey marker.
function IANeighbours:consoleCommandIaSpawnFieldSurveyDownArrow(distance)
	if g_currentMission == nil or g_i3DManager == nil then
		IAprintConsole("IANeighbours:consoleCommandIaSpawnFieldSurveyDownArrow", "[iaSpawnFieldSurveyDownArrow] unavailable: mission/i3D manager not ready")
		return
	end
	local x, _, z = self:resolvePlayerRefPosition()
	if x == nil then
		IAprintConsole("IANeighbours:consoleCommandIaSpawnFieldSurveyDownArrow", "[iaSpawnFieldSurveyDownArrow] could not resolve player position")
		return
	end

	local dist = math.max(3, math.min(60, tonumber(distance) or 6))
	local yaw = 0
	local dirX, dirZ
	local vehicle = g_localPlayer ~= nil and g_localPlayer.getCurrentVehicle
		and g_localPlayer:getCurrentVehicle() or nil
	if vehicle ~= nil and vehicle.rootNode ~= nil and localDirectionToWorld ~= nil then
		dirX, _, dirZ = localDirectionToWorld(vehicle.rootNode, 0, 0, 1)
	elseif g_localPlayer ~= nil and type(g_localPlayer.getMovementYaw) == "function" then
		yaw = g_localPlayer:getMovementYaw() or 0
		dirX, dirZ = math.sin(yaw), math.cos(yaw)
	end
	if dirX ~= nil and dirZ ~= nil then
		local length = math.sqrt(dirX * dirX + dirZ * dirZ)
		if length > 1e-4 then
			dirX, dirZ = dirX / length, dirZ / length
			yaw = (MathUtil ~= nil and MathUtil.getYRotationFromDirection ~= nil)
				and MathUtil.getYRotationFromDirection(dirX, dirZ) or math.atan2(dirX, dirZ)
			x, z = x + dirX * dist, z + dirZ * dist
		end
	end

	local y = 0
	if g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
		y = getTerrainHeightAtWorldPos(g_terrainNode, x, 0, z)
	else
		local _, playerY = self:resolvePlayerRefPosition()
		y = playerY or 0
	end
	local filename = Utils.getFilename("data/questMarkers/field_survey_down_arrow.i3d", IANeighbours.dir)
	local root = g_i3DManager:loadSharedI3DFile(filename, false, false)
	if root == nil or root == 0 then
		IAprintConsole("IANeighbours:consoleCommandIaSpawnFieldSurveyDownArrow", "[iaSpawnFieldSurveyDownArrow] FAILED to load " .. tostring(filename))
		return
	end
	local node = getChildAt(root, 0)
	if node == nil or node == 0 then
		delete(root)
		IAprintConsole("IANeighbours:consoleCommandIaSpawnFieldSurveyDownArrow", "[iaSpawnFieldSurveyDownArrow] FAILED: i3d has no visual child")
		return
	end
	link(getRootNode(), node)
	delete(root)
	setTranslation(node, x, y, z)
	setRotation(node, 0, yaw, 0)
	local previous = IANeighbours.fieldSurveyDownArrowDebugNode
	IANeighbours.fieldSurveyDownArrowDebugNode = node
	if previous ~= nil and previous ~= 0 then
		delete(previous)
	end
	IAprintConsole("IANeighbours:consoleCommandIaSpawnFieldSurveyDownArrow", string.format("[iaSpawnFieldSurveyDownArrow] OK — static visual at (%.1f, %.1f, %.1f) yaw=%.0f",
		x, y, z, math.deg(yaw)))
end

--- TEMP: find all farmer silos and return them as an array of placeables.
function IANeighbours:iaFindAllFarmerSilos()
	local out = {}
	if g_currentMission == nil or g_currentMission.placeableSystem == nil then return out end
	local ps = g_currentMission.placeableSystem
	if ps.placeables == nil then return out end
	for _, p in ipairs(ps.placeables) do
		if p ~= nil and p.configFileNameClean == "farma400modified" then
			out[#out + 1] = p
		end
	end
	return out
end

--- TEMP: iaSiloAccessTest — dump silo data
function IANeighbours:consoleCommandIaSiloAccessTest()
	local silos = self:iaFindAllFarmerSilos()
	IAprintConsole("IANeighbours:consoleCommandIaSiloAccessTest", string.format("[iaSiloAccessTest] Found %d farma400 silo(s)", #silos))
	for i, s in ipairs(silos) do
		local ss = s.spec_silo
		IAprintConsole("IANeighbours:consoleCommandIaSiloAccessTest", string.format("[iaSiloAccessTest] Silo #%d uniqueId=%s ownerFarmId=%d foreignSilo=%s storagePerFarm=%s unloadingStation.ownerFarmId=%d loadingStation.ownerFarmId=%d",
			i, tostring(s.uniqueId), s.ownerFarmId or -1,
			tostring(ss ~= nil and ss.foreignSilo), tostring(ss ~= nil and ss.storagePerFarm),
			ss ~= nil and ss.unloadingStation ~= nil and ss.unloadingStation.ownerFarmId or -1,
			ss ~= nil and ss.loadingStation ~= nil and ss.loadingStation.ownerFarmId or -1))
		-- Dump supported fill types
		if ss ~= nil and ss.unloadingStation ~= nil and ss.unloadingStation.supportedFillTypes ~= nil then
			local fts = {}
			for ft, _ in pairs(ss.unloadingStation.supportedFillTypes) do fts[#fts+1] = tostring(ft) end
			IAprintConsole("IANeighbours:consoleCommandIaSiloAccessTest", string.format("[iaSiloAccessTest]   unloadFillTypes: %s", table.concat(fts, ",")))
		end
		if ss ~= nil and ss.loadingStation ~= nil and ss.loadingStation.supportedFillTypes ~= nil then
			local fts = {}
			for ft, _ in pairs(ss.loadingStation.supportedFillTypes) do fts[#fts+1] = tostring(ft) end
			IAprintConsole("IANeighbours:consoleCommandIaSiloAccessTest", string.format("[iaSiloAccessTest]   loadFillTypes: %s", table.concat(fts, ",")))
		end
		-- Dump storage fill levels
		if ss ~= nil and ss.storages ~= nil and ss.storages[1] ~= nil then
			local st = ss.storages[1]
			if st.fillLevels ~= nil then
				local fls = {}
				for ft, lvl in pairs(st.fillLevels) do
					fls[#fls+1] = string.format("%s=%d", tostring(ft), lvl)
				end
				IAprintConsole("IANeighbours:consoleCommandIaSiloAccessTest", string.format("[iaSiloAccessTest]   fillLevels: {%s}", table.concat(fls, ", ")))
			end
			if st.getFreeCapacity ~= nil then
				IAprintConsole("IANeighbours:consoleCommandIaSiloAccessTest", string.format("[iaSiloAccessTest]   freeCapacity=%d", st:getFreeCapacity()))
			end
		end
	end
end

--- TEMP: iaSiloSetForeign — set foreignSilo=true on all farmer silos
function IANeighbours:consoleCommandIaSiloSetForeign()
	local silos = self:iaFindAllFarmerSilos()
	for _, s in ipairs(silos) do
		if s.spec_silo ~= nil then
			s.spec_silo.foreignSilo = true
			IAprintConsole("IANeighbours:consoleCommandIaSiloSetForeign", string.format("[iaSiloSetForeign] %s foreignSilo=true", tostring(s.uniqueId)))
		end
	end
	IAprintConsole("IANeighbours:consoleCommandIaSiloSetForeign", string.format("[iaSiloSetForeign] Done. %d silo(s) updated. Try unloading now.", #silos))
end

--- TEMP: iaSiloSetFarm1 — set ownerFarmId=1 on all farmer silos
function IANeighbours:consoleCommandIaSiloSetFarm1()
	local silos = self:iaFindAllFarmerSilos()
	for _, s in ipairs(silos) do
		s:setOwnerFarmId(1, true)
		IAprintConsole("IANeighbours:consoleCommandIaSiloSetFarm1", string.format("[iaSiloSetFarm1] %s ownerFarmId=1", tostring(s.uniqueId)))
	end
	IAprintConsole("IANeighbours:consoleCommandIaSiloSetFarm1", string.format("[iaSiloSetFarm1] Done. %d silo(s) updated. Try unloading now.", #silos))
end

--- TEMP: iaSiloSetFarm99 — restore ownerFarmId=99
function IANeighbours:consoleCommandIaSiloSetFarm99()
	local silos = self:iaFindAllFarmerSilos()
	for _, s in ipairs(silos) do
		s:setOwnerFarmId(99, true)
		IAprintConsole("IANeighbours:consoleCommandIaSiloSetFarm99", string.format("[iaSiloSetFarm99] %s ownerFarmId=99", tostring(s.uniqueId)))
	end
	IAprintConsole("IANeighbours:consoleCommandIaSiloSetFarm99", string.format("[iaSiloSetFarm99] Done. %d silo(s) restored.", #silos))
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
			IAprintConsole("IANeighbours:consoleCommandIaSiloStationFarm1", string.format("[iaSiloStationFarm1] %s unloadingStation.ownerFarmId=%s loadingStation.ownerFarmId=%s",
				tostring(s.uniqueId),
				tostring(ss.unloadingStation and ss.unloadingStation.ownerFarmId),
				tostring(ss.loadingStation and ss.loadingStation.ownerFarmId)))
		end
	end
	IAprintConsole("IANeighbours:consoleCommandIaSiloStationFarm1", string.format("[iaSiloStationFarm1] Done. %d silo(s) — placeable ownerFarmId unchanged. Try unloading now.", #silos))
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
	IAprintConsole("IANeighbours:consoleCommandIaSiloStationRestore", string.format("[iaSiloStationRestore] Done. Stations restored to original farm IDs."))
end

--- TEMP: iaSiloDumpFuncs — dump all callable functions on silo stations & storageSystem
function IANeighbours:consoleCommandIaSiloDumpFuncs()
	local silos = self:iaFindAllFarmerSilos()
	if #silos == 0 then IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "[iaSiloDumpFuncs] No silos found") return end

	local s = silos[1]
	local ss = s.spec_silo
	if ss == nil then IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "[iaSiloDumpFuncs] No spec_silo") return end

	IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "=== unloadingStation functions ===")
	if ss.unloadingStation ~= nil then
		for k, v in pairs(ss.unloadingStation) do
			if type(v) == "function" then IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "  " .. k) end
		end
	else
		IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "  nil")
	end

	IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "=== loadingStation functions ===")
	if ss.loadingStation ~= nil then
		for k, v in pairs(ss.loadingStation) do
			if type(v) == "function" then IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "  " .. k) end
		end
	else
		IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "  nil")
	end

	IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "=== silo storages[1] functions ===")
	if ss.storages ~= nil and ss.storages[1] ~= nil then
		for k, v in pairs(ss.storages[1]) do
			if type(v) == "function" then IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "  " .. k) end
		end
	else
		IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "  nil")
	end

	IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "=== storageSystem functions ===")
	if g_currentMission ~= nil and g_currentMission.storageSystem ~= nil then
		for k, v in pairs(g_currentMission.storageSystem) do
			if type(v) == "function" then IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "  " .. k) end
		end
	else
		IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "  nil")
	end

	IAprintConsole("IANeighbours:consoleCommandIaSiloDumpFuncs", "[iaSiloDumpFuncs] Done. Look for getIsFillType*, canUnload*, isAllowed* functions.")
end

--- TEMP: iaSiloHookTest — test the silo station access hooks
-- Usage: iaSiloHookTest           -> show status of all farmer silos + hook state
--        iaSiloHookTest mark <id>  -> mark silo by uniqueId substring as mission-accessible
--        iaSiloHookTest unmark <id> -> remove mission access mark
--        iaSiloHookTest call <id>  -> call getIsFillAllowedFromFarm(1) on silo's unloadingStation
function IANeighbours:consoleCommandIaSiloHookTest(markOrUnmark, idToken)
	local silos = self:iaFindAllFarmerSilos()
	IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", string.format("[iaSiloHookTest] Found %d farmer silo(s)", #silos))

	-- Show hook installation status
	if IABorrowAccess ~= nil then
		IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", string.format("  Hooks installed: accessHandler=%s siloStation=%s",
			tostring(IABorrowAccess._accessHandlerHookInstalled),
			tostring(IABorrowAccess._siloStationAccessHookInstalled)))
		-- Show marked silos
		local marked = IABorrowAccess._missionAccessiblePlaceableIds or {}
		local count = 0
		for _ in pairs(marked) do count = count + 1 end
		IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", string.format("  Mission-accessible silos: %d", count))
		for uid, _ in pairs(marked) do
			IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", string.format("    %s", uid))
		end
	else
		IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", "  IABorrowAccess not available")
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
				IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", string.format("[iaSiloHookTest] No silo matching '%s' found. Available:", tostring(idToken)))
				for _, s in ipairs(silos) do
					IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", string.format("  id=%s ownerFarm=%d foreign=%s",
						tostring(s.uniqueId or "?"), s.ownerFarmId or -1,
						tostring(s.spec_silo and s.spec_silo.foreignSilo)))
				end
				return
			end

			if cmd == "mark" then
				IABorrowAccess.markMissionSilo(target.uniqueId)
				IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", string.format("[iaSiloHookTest] MARKED silo %s as mission-accessible", tostring(target.uniqueId)))
			elseif cmd == "unmark" then
				IABorrowAccess.unmarkMissionSilo(target.uniqueId)
				IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", string.format("[iaSiloHookTest] UNMARKED silo %s", tostring(target.uniqueId)))
			elseif cmd == "call" then
				-- Directly call getIsFillAllowedFromFarm to verify hook works
				local ss = target.spec_silo
				if ss ~= nil and ss.unloadingStation ~= nil then
					local us = ss.unloadingStation
					local ok, result = IAsafeCall("IAConsoleCommands.getIsFillAllowedFromFarm",
						us.getIsFillAllowedFromFarm, us, 1)
					IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", string.format("[iaSiloHookTest] getIsFillAllowedFromFarm(farmId=1) -> ok=%s result=%s",
						tostring(ok), tostring(result)))
					-- Also test the loading station side
					if ss.loadingStation ~= nil then
						local ls = ss.loadingStation
						local ok2, result2 = IAsafeCall("IAConsoleCommands.getIsFillAllowedToFarm",
							ls.getIsFillAllowedToFarm, ls, 1)
						IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", string.format("[iaSiloHookTest] getIsFillAllowedToFarm(farmId=1) -> ok=%s result=%s",
							tostring(ok2), tostring(result2)))
					end
				else
					IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", "[iaSiloHookTest] Silo has no unloadingStation")
				end
			end
			return
		end
	end

	-- Default: list all farmer silos with their access state
	for i, s in ipairs(silos) do
		local ss = s.spec_silo
		local uid = tostring(s.uniqueId or "?")
		local marked = IABorrowAccess ~= nil and (IABorrowAccess._missionAccessiblePlaceableIds[uid] or 0) > 0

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
						local ok1, r1 = IAsafeCall("IAConsoleCommands.getStorageFillLevel", storage.getFillLevel, storage)
						if ok1 then fl0 = r1 end
						local ok2, r2 = IAsafeCall("IAConsoleCommands.getStorageFillLevel", storage.getFillLevel, storage, 0)
						if ok2 then flv = r2 end
					end
					if storage.fillLevel ~= nil then
						flFunc = storage.fillLevel
					end
					-- Also try getFillLevels (plural) which returns a table
					local flsTable = {}
					if type(storage.getFillLevels) == "function" then
						local ok3, r3 = IAsafeCall("IAConsoleCommands.getStorageFillLevels", storage.getFillLevels, storage)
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
			local ok, r = IAsafeCall("IAConsoleCommands.getIsFillAllowedFromFarm",
				ss.unloadingStation.getIsFillAllowedFromFarm, ss.unloadingStation, 1)
			unloadResult = ok and tostring(r) or ("err:" .. tostring(r))
		end
		local loadResult = "n/a"
		if ss ~= nil and ss.loadingStation ~= nil then
			local ok, r = IAsafeCall("IAConsoleCommands.getIsFillAllowedToFarm",
				ss.loadingStation.getIsFillAllowedToFarm, ss.loadingStation, 1)
			loadResult = ok and tostring(r) or ("err:" .. tostring(r))
		end

		IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", string.format("  [%d] uid=%s ownerFarm=%d foreign=%s missionMarked=%s unloadAllow=%s loadAllow=%s fill=%dL",
			i, uid, s.ownerFarmId or -1,
			tostring(ss ~= nil and ss.foreignSilo),
			tostring(marked), unloadResult, loadResult,
			fillSum))
	end

	IAprintConsole("IANeighbours:consoleCommandIaSiloHookTest", "Usage: iaSiloHookTest [mark|unmark|call] <uniqueId_substring>")
end

--- TEMP: iaHarvestTrack — show harvest tracking state for all active FoS delivery missions
function IANeighbours:consoleCommandIaHarvestTrack()
	if g_missionManager == nil or g_missionManager.missions == nil then
		IAprintConsole("IANeighbours:consoleCommandIaHarvestTrack", "[iaHarvestTrack] No mission manager")
		return
	end
	local found = 0
	for _, m in ipairs(g_missionManager.missions) do
		if m ~= nil and m.iaFieldsOfStoriesMission == true and m.getMissionTypeName ~= nil then
			local okName, typeName = IAsafeCall("IAConsoleCommands.getMissionTypeName",
				m.getMissionTypeName, m)
			if okName and typeName == "iaFieldOutcomeMission" and m.status ~= MissionStatus.FINISHED then
				local jt = IAFieldwork.normalizeFieldworkJobType(tostring(m.iaFoSFieldworkJob or ""))
				if IAFieldwork.isDeliveryRequiredJobType(jt) then
					found = found + 1
					local harvested = m.iaFoSFieldHarvestedLiters or 0
					local received = m.iaFoSReceivedLiters or 0
					local target = harvested * 0.99
					local deliveryPct = target > 0 and math.min(1, received / target) * 100 or 0
					local probesDone = m.iaProbeEvalAllFinished == true
					IAprintConsole("IANeighbours:consoleCommandIaHarvestTrack", string.format("[iaHarvestTrack] Mission farmlandId=%s job=%s probesDone=%s harvested=%.0fL received=%.0fL target=%.0fL (%.0f%%) deliveryComplete=%s nid=%s ftIdx=%s poolTotal=%s",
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
		IAprintConsole("IANeighbours:consoleCommandIaHarvestTrack", "[iaHarvestTrack] No active FoS delivery missions found")
		return
	end
	-- Dump silo storage for each unique neighbour among the found missions
	local dumpedNeighbourIds = {}
	for _, m in ipairs(g_missionManager.missions) do
		if m ~= nil and m.iaFieldsOfStoriesMission == true and m.getMissionTypeName ~= nil then
			local okName, typeName = IAsafeCall("IAConsoleCommands.getMissionTypeName",
				m.getMissionTypeName, m)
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
							IAprintConsole("IANeighbours:consoleCommandIaHarvestTrack", string.format("[iaHarvestTrack] Silo nid=%s uid=%s missionFtIdx=%s windrowFtIdx=%s",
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
									IAprintConsole("IANeighbours:consoleCommandIaHarvestTrack", string.format("[iaHarvestTrack]   storage[%d] fillLevels: {%s}", si, table.concat(fls, ", ")))
								end
							end
							-- unloadingStation getFillLevel for both ftIdx values
							if silo.spec_silo.unloadingStation ~= nil and type(silo.spec_silo.unloadingStation.getFillLevel) == "function" then
								local us = silo.spec_silo.unloadingStation
								local flMission = select(2, IAsafeCall("IAConsoleCommands.getSiloFillLevel",
									us.getFillLevel, us, missionFtIdx, 1))
								local flWindrow = windrowFtIdx ~= nil and select(2, IAsafeCall(
									"IAConsoleCommands.getSiloFillLevel", us.getFillLevel, us, windrowFtIdx, 1)) or nil
								IAprintConsole("IANeighbours:consoleCommandIaHarvestTrack", string.format("[iaHarvestTrack]   unloadSt.getFillLevel(ftIdx=%s)=%s  getFillLevel(ftIdx=%s)=%s",
									tostring(missionFtIdx), tostring(flMission),
									tostring(windrowFtIdx), tostring(flWindrow)))
							end
						else
							IAprintConsole("IANeighbours:consoleCommandIaHarvestTrack", string.format("[iaHarvestTrack] Silo nid=%s: nil or no storages (silo=%s)",
								tostring(nid), tostring(silo ~= nil and "found" or "not found")))
						end
					end
				end
			end
		end
	end
end

--- Phase-B probe: iaProbeDirt — print dirt amount of the current/nearest vehicle.
function IANeighbours:consoleCommandIaProbeDirt()
	if IAQuestVehicleCondition == nil then
		IAprintConsole("IANeighbours:consoleCommandIaProbeDirt", "[iaProbeDirt] IAQuestVehicleCondition not available")
		return
	end
	local vehicle = IAQuestVehicleCondition.resolveVehicle(nil, 60)
	if vehicle == nil then
		IAprintConsole("IANeighbours:consoleCommandIaProbeDirt", "[iaProbeDirt] no vehicle found")
		return
	end
	local name = (vehicle.getFullName ~= nil) and vehicle:getFullName() or tostring(vehicle.uniqueId or "?")
	local amount = IAQuestVehicleCondition.getDirtAmount(vehicle)
	IAprintConsole("IANeighbours:consoleCommandIaProbeDirt", string.format("[iaProbeDirt] %s dirt=%s (0..1)", tostring(name), tostring(amount)))
end

--- Phase-B probe: iaSetDirt <0..1> — set dirt amount of the current/nearest vehicle.
function IANeighbours:consoleCommandIaSetDirt(argStr)
	local value = tonumber(argStr)
	if value == nil then
		IAprintConsole("IANeighbours:consoleCommandIaSetDirt", "[iaSetDirt] usage: iaSetDirt <0..1>")
		return
	end
	if IAQuestVehicleCondition == nil then
		IAprintConsole("IANeighbours:consoleCommandIaSetDirt", "[iaSetDirt] IAQuestVehicleCondition not available")
		return
	end
	local vehicle = IAQuestVehicleCondition.resolveVehicle(nil, 60)
	if vehicle == nil then
		IAprintConsole("IANeighbours:consoleCommandIaSetDirt", "[iaSetDirt] no vehicle found")
		return
	end
	local ok = IAQuestVehicleCondition.setDirtAmount(vehicle, value)
	local amount = IAQuestVehicleCondition.getDirtAmount(vehicle)
	IAprintConsole("IANeighbours:consoleCommandIaSetDirt", string.format("[iaSetDirt] set %s -> ok=%s dirt=%s", tostring(value), tostring(ok), tostring(amount)))
end

--- Phase-B probe: iaAddDirt <0..1> — add dirt to the current/nearest vehicle.
function IANeighbours:consoleCommandIaAddDirt(argStr)
	local value = tonumber(argStr)
	if value == nil then
		IAprintConsole("IANeighbours:consoleCommandIaAddDirt", "[iaAddDirt] usage: iaAddDirt <0..1>")
		return
	end
	if IAQuestVehicleCondition == nil then
		IAprintConsole("IANeighbours:consoleCommandIaAddDirt", "[iaAddDirt] IAQuestVehicleCondition not available")
		return
	end
	local vehicle = IAQuestVehicleCondition.resolveVehicle(nil, 60)
	if vehicle == nil then
		IAprintConsole("IANeighbours:consoleCommandIaAddDirt", "[iaAddDirt] no vehicle found")
		return
	end
	local ok = IAQuestVehicleCondition.addDirtAmount(vehicle, value)
	local amount = IAQuestVehicleCondition.getDirtAmount(vehicle)
	IAprintConsole("IANeighbours:consoleCommandIaAddDirt", string.format("[iaAddDirt] add %s -> ok=%s dirt=%s", tostring(value), tostring(ok), tostring(amount)))
end

--- Phase-B probe: iaProbeWear — print damage amount of the current/nearest vehicle.
function IANeighbours:consoleCommandIaProbeWear()
	if IAQuestVehicleCondition == nil then
		IAprintConsole("IANeighbours:consoleCommandIaProbeWear", "[iaProbeWear] IAQuestVehicleCondition not available")
		return
	end
	local vehicle = IAQuestVehicleCondition.resolveVehicle(nil, 60)
	if vehicle == nil then
		IAprintConsole("IANeighbours:consoleCommandIaProbeWear", "[iaProbeWear] no vehicle found")
		return
	end
	local name = (vehicle.getFullName ~= nil) and vehicle:getFullName() or tostring(vehicle.uniqueId or "?")
	local amount = IAQuestVehicleCondition.getDamageAmount(vehicle)
	IAprintConsole("IANeighbours:consoleCommandIaProbeWear", string.format("[iaProbeWear] %s damage=%s (0..1)", tostring(name), tostring(amount)))
end

--- Phase-B probe: iaSetDamage <0..1> — set damage amount of the current/nearest vehicle.
function IANeighbours:consoleCommandIaSetDamage(argStr)
	local value = tonumber(argStr)
	if value == nil then
		IAprintConsole("IANeighbours:consoleCommandIaSetDamage", "[iaSetDamage] usage: iaSetDamage <0..1>")
		return
	end
	if IAQuestVehicleCondition == nil then
		IAprintConsole("IANeighbours:consoleCommandIaSetDamage", "[iaSetDamage] IAQuestVehicleCondition not available")
		return
	end
	local vehicle = IAQuestVehicleCondition.resolveVehicle(nil, 60)
	if vehicle == nil then
		IAprintConsole("IANeighbours:consoleCommandIaSetDamage", "[iaSetDamage] no vehicle found")
		return
	end
	local ok = IAQuestVehicleCondition.setDamageAmount(vehicle, value)
	local amount = IAQuestVehicleCondition.getDamageAmount(vehicle)
	IAprintConsole("IANeighbours:consoleCommandIaSetDamage", string.format("[iaSetDamage] set %s -> ok=%s damage=%s", tostring(value), tostring(ok), tostring(amount)))
end

--- Phase-B probe: iaRepairVehicle — repair the current/nearest vehicle.
function IANeighbours:consoleCommandIaRepairVehicle()
	if IAQuestVehicleCondition == nil then
		IAprintConsole("IANeighbours:consoleCommandIaRepairVehicle", "[iaRepairVehicle] IAQuestVehicleCondition not available")
		return
	end
	local vehicle = IAQuestVehicleCondition.resolveVehicle(nil, 60)
	if vehicle == nil then
		IAprintConsole("IANeighbours:consoleCommandIaRepairVehicle", "[iaRepairVehicle] no vehicle found")
		return
	end
	local before = IAQuestVehicleCondition.getDamageAmount(vehicle)
	local ok = IAQuestVehicleCondition.repairVehicle(vehicle)
	local after = IAQuestVehicleCondition.getDamageAmount(vehicle)
	IAprintConsole("IANeighbours:consoleCommandIaRepairVehicle", string.format("[iaRepairVehicle] ok=%s damage %s -> %s", tostring(ok), tostring(before), tostring(after)))
end

--- Phase-B probe: iaProbeFuel — print fuel amount of the current/nearest motorized vehicle.
function IANeighbours:consoleCommandIaProbeFuel()
	if IAQuestVehicleCondition == nil then
		IAprintConsole("IANeighbours:consoleCommandIaProbeFuel", "[iaProbeFuel] IAQuestVehicleCondition not available")
		return
	end
	local vehicle = IAQuestVehicleCondition.resolveVehicle(nil, 60)
	if vehicle == nil then
		IAprintConsole("IANeighbours:consoleCommandIaProbeFuel", "[iaProbeFuel] no vehicle found")
		return
	end
	local name = (vehicle.getFullName ~= nil) and vehicle:getFullName() or tostring(vehicle.uniqueId or "?")
	local fuel = IAQuestVehicleCondition.getFuelAmount(vehicle)
	IAprintConsole("IANeighbours:consoleCommandIaProbeFuel", string.format("[iaProbeFuel] %s fuel=%s L", tostring(name), tostring(fuel)))
end

--- Phase-B probe: iaProbeWeather — print the normalized weather bucket.
function IANeighbours:consoleCommandIaProbeWeather()
	if IAQuestVehicleCondition == nil then
		IAprintConsole("IANeighbours:consoleCommandIaProbeWeather", "[iaProbeWeather] IAQuestVehicleCondition not available")
		return
	end
	local state = IAQuestVehicleCondition.getWeatherState()
	IAprintConsole("IANeighbours:consoleCommandIaProbeWeather", string.format("[iaProbeWeather] weather=%s", tostring(state)))
end

--- Phase-B probe: iaProbeSnow — print snow system state and depth.
function IANeighbours:consoleCommandIaProbeSnow()
	if IAQuestSnowHelper == nil then
		IAprintConsole("IANeighbours:consoleCommandIaProbeSnow", "[iaProbeSnow] IAQuestSnowHelper not available")
		return
	end
	local probe = IAQuestSnowHelper.probe()
	IAprintConsole("IANeighbours:consoleCommandIaProbeSnow", string.format("[iaProbeSnow] available=%s state=%s depth=%s", tostring(probe.available), tostring(probe.state), tostring(probe.depth)))
end

--- Phase-B probe: iaPlayNpcGesture <clipName> — play a gesture clip on the nearest visible NPC
-- (best-effort; missing clip or character node simply logs and returns).
function IANeighbours:consoleCommandIaPlayNpcGesture(clipName)
	local clip = clipName ~= nil and tostring(clipName):match("^%s*(.-)%s*$") or ""
	if clip == "" then
		IAprintConsole("IANeighbours:consoleCommandIaPlayNpcGesture", "[iaPlayNpcGesture] usage: iaPlayNpcGesture <clipName>")
		return
	end
	local best, bestDistSq = nil, nil
	for _, n in pairs(self.neighbours or {}) do
		if n ~= nil and n.initialized and n.activeSituation ~= nil then
			local distSq = n.distanceToPlayerSq or nil
			if distSq == nil and n.distanceToPlayer ~= nil then
				distSq = n.distanceToPlayer * n.distanceToPlayer
			end
			if distSq ~= nil and (bestDistSq == nil or distSq < bestDistSq) then
				best, bestDistSq = n, distSq
			end
		end
	end
	if best == nil then
		IAprintConsole("IANeighbours:consoleCommandIaPlayNpcGesture", "[iaPlayNpcGesture] no visible NPC found")
		return
	end
	local charNode = best.npcInstance ~= nil and best.npcInstance.characterNode or nil
	local animSet = nil
	if charNode ~= nil and getComponent ~= nil then
		animSet = getComponent(charNode, "AnimCharacterSet")
	end
	if animSet == nil and best.npcInstance ~= nil and best.npcInstance.animCharacterSet ~= nil then
		animSet = best.npcInstance.animCharacterSet
	end
	if animSet == nil then
		IAprintConsole("IANeighbours:consoleCommandIaPlayNpcGesture", "[iaPlayNpcGesture] no AnimCharacterSet on nearest NPC (" .. tostring(best.name) .. ")")
		return
	end
	local played = false
	if type(animSet.playAnimation) == "function" then
		played = IAsafeCall("IAConsoleCommands.playAnimation", animSet.playAnimation, animSet, clip, 1, true)
	elseif type(animSet.setAnimation) == "function" then
		played = IAsafeCall("IAConsoleCommands.setAnimation", animSet.setAnimation, animSet, clip)
	end
	IAprintConsole("IANeighbours:consoleCommandIaPlayNpcGesture", string.format("[iaPlayNpcGesture] NPC=%s clip=%s played=%s", tostring(best.name), clip, tostring(played)))
end

--- Phase-B probe: iaTestQuestOffer <questId> — simulate the phone quest-offer flow for a quest id.
function IANeighbours:consoleCommandIaTestQuestOffer(questId)
	if questId == nil or questId == "" then
		IAprintConsole("IANeighbours:consoleCommandIaTestQuestOffer", "[iaTestQuestOffer] usage: iaTestQuestOffer <questId>")
		return
	end
	local qm = self.questManager
	if qm == nil or type(qm.getRuntimeById) ~= "function" then
		IAprintConsole("IANeighbours:consoleCommandIaTestQuestOffer", "[iaTestQuestOffer] quest manager not available")
		return
	end
	local runtime = qm:getRuntimeById(questId)
	if runtime == nil then
		IAprintConsole("IANeighbours:consoleCommandIaTestQuestOffer", "[iaTestQuestOffer] quest not found: " .. tostring(questId))
		return
	end
	-- Ring the actual offer conversation first; answering + finishing the call starts the quest,
	-- declining/missing leaves it unstarted. Falls back to a direct start when the offer pipeline
	-- is unavailable (e.g. no authored offer conversation).
	if IAQuestOfferTrigger ~= nil and type(IAQuestOfferTrigger.offerQuestById) == "function" then
		local okOffer, offerReason = IAQuestOfferTrigger.offerQuestById(self, questId)
		IAprintConsole("IANeighbours:consoleCommandIaTestQuestOffer", string.format("[iaTestQuestOffer] offerQuestById(%s) -> ringing=%s reason=%s status=%s",
			tostring(questId), tostring(okOffer), tostring(offerReason), tostring(runtime.status)))
		if okOffer then
			return
		end
	end
	local ok, reason = IAsafeCall("IAConsoleCommands.startQuestById", qm.startQuestById, qm, questId)
	IAprintConsole("IANeighbours:consoleCommandIaTestQuestOffer", string.format("[iaTestQuestOffer] startQuestById(%s) -> ok=%s reason=%s status=%s",
		tostring(questId), tostring(ok), tostring(reason), tostring(runtime.status)))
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

--- Developer console: iaDumpSeedCalendar
-- Dumps the current month/period/growthMode and the planting calendar
-- (growthDataSeasonal.periods[].plantingAllowed) for all fruit types.
-- Optional argument: a (case-insensitive, partial-match) fruit name filter.
function IANeighbours:consoleCommandIaDumpSeedCalendar(fruitNameFilter)
	local month = getEnvironmentMonth1to12()
	local period = getEnvironmentCurrentPeriodOrNil()
	local growthMode = getMissionGrowthModeOrNil()

	IAprintConsole("IANeighbours:consoleCommandIaDumpSeedCalendar", string.format("[iaDumpSeedCalendar] === Planting Calendar ==="))
	IAprintConsole("IANeighbours:consoleCommandIaDumpSeedCalendar", string.format("[iaDumpSeedCalendar] Current month (1-12): %s", tostring(month)))
	IAprintConsole("IANeighbours:consoleCommandIaDumpSeedCalendar", string.format("[iaDumpSeedCalendar] Current period:        %s", tostring(period)))
	IAprintConsole("IANeighbours:consoleCommandIaDumpSeedCalendar", string.format("[iaDumpSeedCalendar] Growth mode:           %s", tostring(growthMode)))

	if g_fruitTypeManager == nil then
		IAprintConsole("IANeighbours:consoleCommandIaDumpSeedCalendar", "[iaDumpSeedCalendar] g_fruitTypeManager is not available")
		return "g_fruitTypeManager not available"
	end

	local fruitTypes = g_fruitTypeManager:getFruitTypes()
	if fruitTypes == nil then
		IAprintConsole("IANeighbours:consoleCommandIaDumpSeedCalendar", "[iaDumpSeedCalendar] no fruit types registered")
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
					local ok, r = IAsafeCall("IAConsoleCommands.checkFruitPlantingAllowed", function()
						return fruitType:getIsPlantingAllowedInPeriod(growthMode, p)
					end)
					if ok and type(r) == "boolean" then
						allowed = r
					else
						local ok2, r2 = IAsafeCall("IAConsoleCommands.checkFruitPlantingAllowed", function()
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
				local ok3, r3 = IAsafeCall("IAConsoleCommands.checkFruitPlantingAllowed", function()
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
			IAprintConsole("IANeighbours:consoleCommandIaDumpSeedCalendar", string.format("[iaDumpSeedCalendar] %s (idx=%s): plantable months = [%s]%s",
				tostring(fruitName), tostring(fruitType.index), plantableMonths, marker))
		end
	end

	local summary = string.format("[iaDumpSeedCalendar] done: %d fruit type(s) listed, month=%s, period=%s",
		fruitCount, tostring(month), tostring(period))
	IAprintConsole("IANeighbours:consoleCommandIaDumpSeedCalendar", summary)
	return summary
end

--- Developer console: iaStartQuest — force-start a quest by id (bypasses start conditions).
function IANeighbours:consoleCommandIaStartQuest(questId)
	if self.questManager == nil then
		return "quest manager not initialized"
	end
	if questId == nil or questId == "" then
		return "usage: iaStartQuest <questId>"
	end
	local ok, err = self.questManager:forceStartQuestById(questId)
	if not ok then
		return tostring(err or "failed to start quest")
	end
	local runtime = self.questManager:getRuntimeById(questId)
	return "quest started: " .. tostring(questId) .. " (status=" .. tostring(runtime and runtime.status or "?") .. ")"
end

--- Developer console: iaResetQuest — reset a quest runtime back to not_started.
function IANeighbours:consoleCommandIaResetQuest(questId)
	if self.questManager == nil then
		return "quest manager not initialized"
	end
	if questId == nil or questId == "" then
		return "usage: iaResetQuest <questId>"
	end
	local ok, err = self.questManager:resetQuestById(questId)
	if not ok then
		return tostring(err or "failed to reset quest")
	end
	return "quest reset: " .. tostring(questId)
end

--- Developer console: iaDumpGrowthStates
-- Dumps every fruit type and all of its growth state names, resolved via the
-- global getFruitTypeGrowthStateName(fruitTypeIndex, growthState) helper.
-- Optional argument: a (case-insensitive, partial-match) fruit name filter.
function IANeighbours:consoleCommandIaDumpGrowthStates(fruitNameFilter)
	if g_fruitTypeManager == nil then
		IAprintConsole("IANeighbours:consoleCommandIaDumpGrowthStates", "[iaDumpGrowthStates] g_fruitTypeManager is not available")
		return "g_fruitTypeManager is not available"
	end

	local fruitTypes = g_fruitTypeManager:getFruitTypes()
	if fruitTypes == nil then
		IAprintConsole("IANeighbours:consoleCommandIaDumpGrowthStates", "[iaDumpGrowthStates] no fruit types registered")
		return "no fruit types registered"
	end

	local filter = nil
	if fruitNameFilter ~= nil and fruitNameFilter ~= "" then
		filter = string.lower(tostring(fruitNameFilter))
	end

	local fruitCount = 0
	local stateCount = 0
	IAprintConsole("IANeighbours:consoleCommandIaDumpGrowthStates", "[iaDumpGrowthStates] dumping growth state names via getFruitTypeGrowthStateName" .. (filter ~= nil and (" (filter='" .. filter .. "')") or ""))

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
			IAprintConsole("IANeighbours:consoleCommandIaDumpGrowthStates", string.format("[iaDumpGrowthStates] fruit '%s' (index=%s, growthStates=%d)", tostring(fruitName), tostring(fruitType.index), maxState))
			for growthState = 1, maxState do
				local name = getFruitTypeGrowthStateName(fruitType.index, growthState)
				if name ~= nil then
					stateCount = stateCount + 1
					IAprintConsole("IANeighbours:consoleCommandIaDumpGrowthStates", string.format("    [%d] %s", growthState, tostring(name)))
				end
			end
		end
	end

	local summary = string.format("[iaDumpGrowthStates] done: %d fruit type(s), %d growth state name(s)", fruitCount, stateCount)
	IAprintConsole("IANeighbours:consoleCommandIaDumpGrowthStates", summary)
	return summary
end

--- Performance debugging: iaPerfToggleNeighbours
function IANeighbours:consoleCommandIaPerfToggleNeighbours()
	IANeighbours.skipNeighbourUpdate = not IANeighbours.skipNeighbourUpdate
	IAprintConsole("IANeighbours:consoleCommandIaPerfToggleNeighbours", "[iaPerf] skipNeighbourUpdate = " .. tostring(IANeighbours.skipNeighbourUpdate))
end

--- Performance debugging: iaPerfToggleDebugDrawing
function IANeighbours:consoleCommandIaPerfToggleDebugDrawing()
	IANeighbours.skipDebugDrawing = not IANeighbours.skipDebugDrawing
	IAprintConsole("IANeighbours:consoleCommandIaPerfToggleDebugDrawing", "[iaPerf] skipDebugDrawing = " .. tostring(IANeighbours.skipDebugDrawing))
end

--- Performance debugging: iaPerfToggleBorrowUpdate
function IANeighbours:consoleCommandIaPerfToggleBorrowUpdate()
	IANeighbours.skipBorrowUpdate = not IANeighbours.skipBorrowUpdate
	IAprintConsole("IANeighbours:consoleCommandIaPerfToggleBorrowUpdate", "[iaPerf] skipBorrowUpdate = " .. tostring(IANeighbours.skipBorrowUpdate))
end

--- Performance debugging: iaPerfStatus — print all toggle states
function IANeighbours:consoleCommandIaPerfStatus()
	IAprintConsole("IANeighbours:consoleCommandIaPerfStatus", "=== [iaPerf] Performance Debug State ===")
	IAprintConsole("IANeighbours:consoleCommandIaPerfStatus", "  debugPerformance       = " .. tostring(IANeighbours.debugPerformance))
	IAprintConsole("IANeighbours:consoleCommandIaPerfStatus", "  frameTimeLogThresholdMs = " .. tostring(IANeighbours.frameTimeLogThresholdMs))
	IAprintConsole("IANeighbours:consoleCommandIaPerfStatus", "  skipNeighbourUpdate     = " .. tostring(IANeighbours.skipNeighbourUpdate))
	IAprintConsole("IANeighbours:consoleCommandIaPerfStatus", "  skipDebugDrawing        = " .. tostring(IANeighbours.skipDebugDrawing))
	IAprintConsole("IANeighbours:consoleCommandIaPerfStatus", "  skipBorrowUpdate        = " .. tostring(IANeighbours.skipBorrowUpdate))
	IAprintConsole("IANeighbours:consoleCommandIaPerfStatus", "=======================================")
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
	if type(IANeighbours.installPerformanceInstrumentation) == "function" then
		IANeighbours:installPerformanceInstrumentation()
	end
	IAprintConsole("IANeighbours:consoleCommandIaPerfEnableAll", "[iaPerf] debugPerformance = true, frameTimeLogThresholdMs = "
		.. tostring(IANeighbours.frameTimeLogThresholdMs) .. " (logged only above threshold)")
end

--- Install a temporary, instance-local wrapper around the current mission update.
--- It is installed only for an explicit capture and is removed by endMissionFramePerformanceCapture.
function IANeighbours:beginMissionFramePerformanceCapture()
	if self._missionFramePerformanceHook ~= nil then
		return false, "mission update capture is already installed"
	end
	if type(getTimeSec) ~= "function" then
		return false, "getTimeSec is unavailable"
	end
	local mission = g_currentMission
	if type(mission) ~= "table" or type(mission.update) ~= "function" then
		return false, "current mission update is not a hookable Lua table method"
	end

	local original = mission.update
	local previousOwnUpdate = rawget(mission, "update")
	local capture = { phase = "baseline", samples = {} }
	self._missionFramePerformanceRestoreSucceeded = nil
	local wrapped = function(receiver, ...)
		local activeCapture = IANeighbours._missionFramePerformanceCapture
		local phase = activeCapture ~= nil and activeCapture.phase or nil
		if phase == nil or type(getTimeSec) ~= "function" then
			return original(receiver, ...)
		end
		local startSec = getTimeSec()
		return IANeighbours.finishMissionFramePerformanceSample(activeCapture, phase, startSec,
			original(receiver, ...))
	end

	self._missionFramePerformanceCapture = capture
	rawset(mission, "update", wrapped)
	if mission.update ~= wrapped then
		self._missionFramePerformanceCapture = nil
		rawset(mission, "update", previousOwnUpdate)
		return false, "mission update wrapper could not be installed"
	end
	self._missionFramePerformanceHook = {
		mission = mission,
		previousOwnUpdate = previousOwnUpdate,
		wrapped = wrapped,
	}
	IAprintDebug("IANeighbours:beginMissionFramePerformanceCapture", "[FOS_PERF] mission_update_hook=installed scope=current mission:update only")
	return true
end

function IANeighbours.finishMissionFramePerformanceSample(capture, phase, startSec, ...)
	if startSec ~= nil and type(getTimeSec) == "function" then
		local elapsedMs = (getTimeSec() - startSec) * 1000
		local samples = capture.samples[phase]
		if samples == nil then
			samples = {}
			capture.samples[phase] = samples
		end
		samples.missionUpdate = samples.missionUpdate or {}
		table.insert(samples.missionUpdate, elapsedMs)
	end
	return ...
end

function IANeighbours:recordMissionFramePerformanceSample(phase, label, elapsedMs)
	local capture = self._missionFramePerformanceCapture
	if capture == nil or phase == nil or elapsedMs == nil then
		return
	end
	local samples = capture.samples[phase]
	if samples == nil then
		samples = {}
		capture.samples[phase] = samples
	end
	samples[label] = samples[label] or {}
	table.insert(samples[label], elapsedMs)
end

function IANeighbours:getMissionFramePerformanceSummary(phase, label)
	local capture = self._missionFramePerformanceCapture
	local values = capture ~= nil and capture.samples[phase] ~= nil
		and capture.samples[phase][label] or nil
	if type(values) ~= "table" or #values == 0 then
		return { count = 0, meanMs = 0, p95Ms = 0, maxMs = 0 }
	end
	local sorted = {}
	local total = 0
	local maximum = 0
	for index, value in ipairs(values) do
		sorted[index] = value
		total = total + value
		maximum = math.max(maximum, value)
	end
	table.sort(sorted)
	local p95Index = math.max(1, math.ceil(#sorted * 0.95))
	return {
		count = #sorted,
		meanMs = total / #sorted,
		p95Ms = sorted[p95Index],
		maxMs = maximum,
	}
end

function IANeighbours:endMissionFramePerformanceCapture()
	local hook = self._missionFramePerformanceHook
	self._missionFramePerformanceCapture = nil
	self._missionFramePerformanceHook = nil
	if hook == nil then
		self._missionFramePerformanceRestoreSucceeded = false
		return false, "mission update capture was not installed"
	end
	if hook.mission.update == hook.wrapped then
		rawset(hook.mission, "update", hook.previousOwnUpdate)
		self._missionFramePerformanceRestoreSucceeded = true
		IAprintDebug("IANeighbours:endMissionFramePerformanceCapture", "[FOS_PERF] mission_update_hook=restored")
		return true
	end
	self._missionFramePerformanceRestoreSucceeded = false
	IAprintDebug("IANeighbours:endMissionFramePerformanceCapture", "[FOS_PERF] mission_update_hook=not_restored reason=method changed by another runtime wrapper")
	return false, "mission update changed while capture was active; left the newer wrapper intact"
end

--- Performance debugging: iaPerfDisableAll — disable profiling and reset all skip guards
function IANeighbours:consoleCommandIaPerfDisableAll()
	IANeighbours.debugPerformance = false
	IANeighbours.frameTimeLogThresholdMs = 2
	IANeighbours.skipNeighbourUpdate = false
	IANeighbours.skipDebugDrawing = false
	IANeighbours.skipBorrowUpdate = false
	if IANeighbours._missionFramePerformanceHook ~= nil then
		IANeighbours:endMissionFramePerformanceCapture()
	end
	IAprintConsole("IANeighbours:consoleCommandIaPerfDisableAll", "[iaPerf] All performance debugging reset: profiling OFF, all skip guards cleared")
end

--- Developer console: iaForceSituation [index|id|name]; [situationId]
function IANeighbours:consoleCommandIaForceSituation(neighbourToken, situationToken)
	if self.BlockMod == true or self.removeModRequested == true then
		IAprintConsole("IANeighbours:consoleCommandIaForceSituation", "[iaForceSituation] Mod inactive (multiplayer or removed).")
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
		IAprintDebug("trimToken", "[iaForceSituation] Usage: iaForceSituation <1-based index | characterId | name> <situationId>  (two separate args)")
		local list = self.neighbours or {}
		for i = 1, #list do
			local n = list[i]
			if n ~= nil then
				IAprintDebug("trimToken", string.format("  [%d] id=%s name=%s", i, tostring(n.id), tostring(n.name)))
			end
		end
		return
	end
	local neighbour = self:resolveNeighbourForConsoleToken(neighbourToken)
	if neighbour == nil then
		IAprintDebug("trimToken", "[iaForceSituation] No neighbour matches: " .. tostring(neighbourToken))
		return
	end
	local ok, err = neighbour:forceNewSituation(situationToken)
	if ok then
		IAprintDebug("trimToken", "[iaForceSituation] OK: " .. tostring(neighbour.name) .. " -> situation " .. tostring(neighbour.activeSituationId))
	else
		IAprintConsole("trimToken", "[iaForceSituation] Failed for " .. tostring(neighbour.name) .. " (situation " .. tostring(situationToken) .. "): " .. tostring(err))
	end
end

--- Developer console: iaForceFieldwork [index|id|name]
function IANeighbours:consoleCommandIaForceFieldwork(argStr)
	if self.BlockMod == true or self.removeModRequested == true then
		IAprintConsole("IANeighbours:consoleCommandIaForceFieldwork", "[iaForceFieldwork] Mod inactive (multiplayer or removed).")
		return
	end
	local token
	if type(argStr) == "string" then
		token = argStr:match("^%s*(.-)%s*$") or ""
	else
		token = tostring(argStr or ""):match("^%s*(.-)%s*$") or ""
	end
	if token == "" then
		IAprintConsole("IANeighbours:consoleCommandIaForceFieldwork", "[iaForceFieldwork] Usage: iaForceFieldwork <1-based index | characterId | name>")
		local list = self.neighbours or {}
		for i = 1, #list do
			local n = list[i]
			if n ~= nil then
				IAprintConsole("IANeighbours:consoleCommandIaForceFieldwork", string.format("  [%d] id=%s name=%s", i, tostring(n.id), tostring(n.name)))
			end
		end
		return
	end
	local neighbour = self:resolveNeighbourForConsoleToken(token)
	if neighbour == nil then
		IAprintConsole("IANeighbours:consoleCommandIaForceFieldwork", "[iaForceFieldwork] No neighbour matches: " .. token)
		return
	end
	local ok, err = neighbour:forceNewFieldworkSituation()
	if ok then
		IAprintConsole("IANeighbours:consoleCommandIaForceFieldwork", "[iaForceFieldwork] OK: " .. tostring(neighbour.name) .. " -> situation " .. tostring(neighbour.activeSituationId))
	else
		IAprintConsole("IANeighbours:consoleCommandIaForceFieldwork", "[iaForceFieldwork] Failed for " .. tostring(neighbour.name) .. ": " .. tostring(err))
	end
end

--- Rebuild a neighbour's daily fieldwork schedule (regenerates contract offers immediately).
function IANeighbours:consoleCommandIaRebuildSchedule(argStr)
	if self.BlockMod == true or self.removeModRequested == true then
		IAprintConsole("IANeighbours:consoleCommandIaRebuildSchedule", "[iaRebuildSchedule] Mod inactive.")
		return
	end
	local token
	if type(argStr) == "string" then
		token = argStr:match("^%s*(.-)%s*$") or ""
	else
		token = tostring(argStr or ""):match("^%s*(.-)%s*$") or ""
	end
	if token == "" then
		IAprintConsole("IANeighbours:consoleCommandIaRebuildSchedule", "[iaRebuildSchedule] Usage: iaRebuildSchedule <1-based index | characterId | name>")
		local list = self.neighbours or {}
		for i = 1, #list do
			local n = list[i]
			if n ~= nil then
				IAprintConsole("IANeighbours:consoleCommandIaRebuildSchedule", string.format("  [%d] id=%s name=%s", i, tostring(n.id), tostring(n.name)))
			end
		end
		return
	end
	local neighbour = self:resolveNeighbourForConsoleToken(token)
	if neighbour == nil then
		IAprintConsole("IANeighbours:consoleCommandIaRebuildSchedule", "[iaRebuildSchedule] No neighbour matches: " .. token)
		return
	end
	if self.gameLoopHelper == nil or self.gameLoopHelper.rebuildDailyFieldworkSchedule == nil then
		IAprintConsole("IANeighbours:consoleCommandIaRebuildSchedule", "[iaRebuildSchedule] gameLoopHelper not available")
		return
	end
	self.gameLoopHelper:rebuildDailyFieldworkSchedule(neighbour)
	local tasks = neighbour.fieldworkScheduleTasks or {}
	local contractCount = 0
	for _, row in ipairs(tasks) do
		if row ~= nil and row.contractEnabled == true then
			contractCount = contractCount + 1
		end
	end
	IAprintConsole("IANeighbours:consoleCommandIaRebuildSchedule", string.format("[iaRebuildSchedule] Done: %s -> %d tasks, %d contract offers",
		tostring(neighbour.name), #tasks, contractCount))
end

--- Console command: trigger the next incoming phone call immediately, bypassing all cooldowns,
--- time-of-day checks, per-day caps, and retry intervals. Clears any pending ring first.
--- @param argStr string|nil optional neighbour identifier (index|id|name); if omitted, picks the first farmer with contract rows.
function IANeighbours:consoleCommandIaTriggerNextCall(argStr)
	if self.BlockMod == true or self.removeModRequested == true then
		IAprintConsole("IANeighbours:consoleCommandIaTriggerNextCall", "[iaTriggerNextCall] Mod inactive (multiplayer or removed).")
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
			IAprintConsole("IANeighbours:consoleCommandIaTriggerNextCall", "[iaTriggerNextCall] No neighbour matches: " .. token)
			return
		end
	else
		-- No argument: pick the first farmer neighbour with contract-enabled tasks.
		local nbs = self.neighbours or {}
		for i = 1, #nbs do
			local n = nbs[i]
			if n ~= nil and n.initialized and n.job == "Farmer" and n.role == "Neighbour" then
				local tasks = n.fieldworkScheduleTasks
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
			IAprintConsole("IANeighbours:consoleCommandIaTriggerNextCall", "[iaTriggerNextCall] No farmer neighbour with contract-enabled tasks found. " ..
				"Provide a neighbour argument (iaTriggerNextCall <index|id|name>) to target a specific neighbour.")
			return
		end
	end

	-- Bypass checks.
	if target.job ~= "Farmer" or target.role ~= "Neighbour" then
		IAprintConsole("IANeighbours:consoleCommandIaTriggerNextCall", "[iaTriggerNextCall] Neighbour " .. tostring(target.name) .. " is not a Farmer/Neighbour (job=" .. tostring(target.job) .. " role=" .. tostring(target.role) .. ").")
		return
	end

	-- Clear any currently pending phone ring so it doesn't block the forced one.
	if IANeighbours._incomingPhonePayload ~= nil then
		IAprintConsole("IANeighbours:consoleCommandIaTriggerNextCall", "[iaTriggerNextCall] Clearing existing pending phone payload before forcing new call.")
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
		IAprintConsole("IANeighbours:consoleCommandIaTriggerNextCall", "[iaTriggerNextCall] Forcing call from neighbour " .. tostring(target.name) .. " (id=" .. tostring(target.id) .. ")")
	end

	local showed = target:onContractCallTimeTriggered()
	if showed then
		IAprintConsole("IANeighbours:consoleCommandIaTriggerNextCall", "[iaTriggerNextCall] OK: incoming call ring triggered for " .. tostring(target.name))
	else
		IAprintConsole("IANeighbours:consoleCommandIaTriggerNextCall", "[iaTriggerNextCall] Failed: onContractCallTimeTriggered returned false for " .. tostring(target.name) ..
			" (no valid contract rows, player in conversation, or dialog blocked).")
	end
end

--- Developer console: iaForestCheck [minTrees] [maxChunks]
-- R24 M7 + IAForestPlaces refactor: verifies the `forest` position selector. A forest chunk is a
-- 50 m x 50 m cell holding at least `minTrees` standing trees (default IAForestPlaces.MIN_TREES = 30)
-- whose whole area stays at least IAForestPlaces.MIN_BORDER_DISTANCE_M (150 m) away from the map
-- border and whose terrain does not rise/fall more than IAForestPlaces.MAX_HEIGHT_DELTA_M (3 m) over
-- a 20 m footprint. Prints the scan statistics including how many cells each filter rejected, the
-- best chunks (tree count, height delta = slope, border distance, pass/fail), the concrete
-- IAForestPlaces.findSpot pose of each of them and finally whether the selector resolves right now.
-- The scan is cached per map/session; this command always rescans (refresh = true) so it doubles as
-- the cache validator.
function IANeighbours:consoleCommandIaForestCheck(minTreesArg, maxChunksArg)
	if IAForestPlaces == nil then
		IAprintConsole("IANeighbours:consoleCommandIaForestCheck", "[iaForestCheck] IAForestPlaces not available")
		return
	end
	local minTrees = tonumber(minTreesArg) or IAForestPlaces.MIN_TREES
	local maxChunks = tonumber(maxChunksArg) or 5
	if maxChunks < 1 then
		maxChunks = 5
	end

	-- A scan with a custom threshold is never cached (see IAForestPlaces.getChunks), so this cannot
	-- poison the quest path.
	local chunks, stats = IAForestPlaces.getChunks({ minTrees = minTrees, refresh = true })
	if chunks == nil then
		IAprintConsole("IANeighbours:consoleCommandIaForestCheck", "[iaForestCheck] FAILED: " .. tostring(stats))
		return
	end
	IAprintConsole("IANeighbours:consoleCommandIaForestCheck", string.format(
		"[iaForestCheck] scan: map=%s size=%.0fm bounds=(%.0f..%.0f | %.0f..%.0f) " ..
		"cells=%.0fm grid=%d minTrees=%d scanned=%d rejected(border)=%d " ..
		"rejected(slope)=%d skipped(water)=%d skipped(noTerrain)=%d trees=%d in %.0f ms",
		tostring(g_currentMission ~= nil and g_currentMission.missionInfo ~= nil and g_currentMission.missionInfo.mapId or "?"),
		stats.terrainSize or 0, stats.minX or 0, stats.maxX or 0, stats.minZ or 0, stats.maxZ or 0,
		stats.cellSize or 0, stats.cellsTotal or 0, stats.minTrees or 0,
		stats.cellsScanned or 0, stats.cellsSkippedBorder or 0, stats.cellsSkippedSlope or 0,
		stats.cellsSkippedWater or 0, stats.cellsSkippedNoTerrain or 0,
		stats.treesSeen or 0, stats.elapsedMs or 0))
	IAprintConsole("IANeighbours:consoleCommandIaForestCheck", string.format("[iaForestCheck] filters: border=whole cell >= %.0f m inside the map edge (%s) | slope=max height delta %.1f m over a %.0f m footprint | threshold=%d trees/%.0f m cell",
		tonumber(stats.minBorderDistanceM) or 0, stats.borderFilter and "active" or "off",
		tonumber(stats.maxHeightDeltaM) or 0, 2 * (tonumber(IAForestPlaces.SLOPE_SAMPLE_HALF_EXTENT_M) or 10),
		tonumber(stats.minTrees) or 0, tonumber(stats.cellSize) or 0))
	IAprintConsole("IANeighbours:consoleCommandIaForestCheck", string.format("[iaForestCheck] water filter: %s",
		stats.waterFilter and "available (cells under a water plane are skipped)" or "unavailable (no shallowWaterSimulation.waterPlanes)"))
	IAprintConsole("IANeighbours:consoleCommandIaForestCheck", string.format("[iaForestCheck] slope filter: %s checked=%d unknown=%d maxDelta=%s m maxGradient=%s deg",
		stats.slopeFilter and "available" or "unavailable (no terrain height API — check skipped)",
		stats.slopeChecked or 0, stats.slopeUnknown or 0,
		stats.maxSlopeHeightDelta ~= nil and string.format("%.2f", stats.maxSlopeHeightDelta) or "-",
		stats.maxSlopeDeg ~= nil and string.format("%.2f", stats.maxSlopeDeg) or "-"))
	IAprintConsole("IANeighbours:consoleCommandIaForestCheck", "[iaForestCheck] " .. IAForestPlaces.describeScan(stats))
	IAprintConsole("IANeighbours:consoleCommandIaForestCheck", string.format("[iaForestCheck] forest chunks: %d", #chunks))
	if #chunks == 0 then
		IAprintConsole("IANeighbours:consoleCommandIaForestCheck", "[iaForestCheck] no chunk reaches the tree threshold — lower <minTrees> or check the map")
		return
	end
	for index = 1, math.min(#chunks, maxChunks) do
		local chunk = chunks[index]
		local passText = chunk.aboveThreshold == true and "yes"
			or ("no(fallback=" .. tostring(chunk.fallback or "densest") .. ")")
		IAprintConsole("IANeighbours:consoleCommandIaForestCheck", string.format("[iaForestCheck] #%d pos=(%.1f, %.1f, %.1f) trees=%d delta=%s m edge=%s m pass=%s cell=[%.0f..%.0f | %.0f..%.0f]",
			index, chunk.x, chunk.y, chunk.z, chunk.treeCount,
			chunk.slopeHeightDelta ~= nil and string.format("%.2f", chunk.slopeHeightDelta) or "-",
			chunk.borderDistance ~= nil and string.format("%.0f", chunk.borderDistance) or "-",
			passText, chunk.minX, chunk.maxX, chunk.minZ, chunk.maxZ))
		-- "an area in it where we can spawn or deliver items": the concrete pose the selector hands out
		local spot, spotInfo = IAForestPlaces.findSpot(chunk)
		if spot == nil then
			IAprintConsole("IANeighbours:consoleCommandIaForestCheck", string.format("[iaForestCheck] #%d spot: none (%s)", index, tostring(spotInfo)))
		else
			IAprintConsole("IANeighbours:consoleCommandIaForestCheck", string.format("[iaForestCheck] #%d spot=(%.1f, %.1f, %.1f) localTrees=%s delta=%s m edge=%s m fallback=%s",
				index, spot.x, spot.y, spot.z,
				spot.localTreeCount ~= nil and tostring(spot.localTreeCount) or "-",
				spot.slopeHeightDelta ~= nil and string.format("%.2f", spot.slopeHeightDelta) or "-",
				spot.borderDistance ~= nil and string.format("%.0f", spot.borderDistance) or "-",
				tostring(spotInfo ~= nil and spotInfo.fallback or (spot.onCellCentre and "centre" or "none"))))
		end
	end

	-- Does the selector resolve right now? (uses the cached default scan, i.e. the quest path)
	IAForestPlaces.invalidateCache()
	if IAQuestPositionResolver == nil or type(IAQuestPositionResolver.new) ~= "function" then
		IAprintConsole("IANeighbours:consoleCommandIaForestCheck", "[iaForestCheck] selector <position selector=\"forest\"/> -> FAILED: IAQuestPositionResolver not available")
		return
	end
	local pose, poseReason = IAQuestPositionResolver.new():resolve({ selector = "forest" }, nil)
	if pose == nil then
		IAprintConsole("IANeighbours:consoleCommandIaForestCheck", "[iaForestCheck] selector <position selector=\"forest\"/> -> FAILED: " .. tostring(poseReason))
	else
		IAprintConsole("IANeighbours:consoleCommandIaForestCheck", string.format("[iaForestCheck] selector <position selector=\"forest\"/> -> OK pos=(%.1f, %.1f, %.1f) trees=%d cell=%.0fm delta=%s m edge=%s m spot=%s",
			pose.x, pose.y, pose.z, pose.treeCount or 0, pose.cellSize or 0,
			pose.slopeHeightDelta ~= nil and string.format("%.2f", pose.slopeHeightDelta) or "-",
			pose.borderDistance ~= nil and string.format("%.0f", pose.borderDistance) or "-",
			pose.onCellCentre == true and "cell-centre" or "grid"))
	end
end


-- ---------------------------------------------------------------------------
-- Debug: manual situation spawn stepping (iaForcePlace / iaSpawnStepMode / iaSpawnStep)
-- ---------------------------------------------------------------------------

--- Developer console: iaForcePlace <placeId|off> — pins selectRandomPlaceForSituation to one place.
function IANeighbours:consoleCommandIaForcePlace(placeToken)
	local token = placeToken ~= nil and (tostring(placeToken):match("^%s*(.-)%s*$") or "") or ""
	if token == "" or string.lower(token) == "off" then
		IANeighbours.debugForcedPlaceId = nil
		IAprintConsole("IANeighbours:consoleCommandIaForcePlace", "[iaForcePlace] off (normal place selection)")
		return
	end
	IANeighbours.debugForcedPlaceId = tonumber(token) or token
	IAprintConsole("IANeighbours:consoleCommandIaForcePlace", "[iaForcePlace] pinned to place " .. tostring(IANeighbours.debugForcedPlaceId))
end

--- Developer console: iaSpawnStepMode <on|off>
function IANeighbours:consoleCommandIaSpawnStepMode(modeToken)
	local token = string.lower(tostring(modeToken or ""):match("^%s*(.-)%s*$") or "")
	if token == "" then
		IANeighbours.debugSpawnStepMode = not (IANeighbours.debugSpawnStepMode == true)
	else
		IANeighbours.debugSpawnStepMode = (token == "on" or token == "1" or token == "true")
	end
	IAprintConsole("IANeighbours:consoleCommandIaSpawnStepMode", "[iaSpawnStepMode] " .. (IANeighbours.debugSpawnStepMode and "ON - new situations pause before tractor placement and before attaching" or "OFF"))
end

local function iaSpawnStepFmt(v)
	return v ~= nil and string.format("%.2f", v) or "nil"
end

--- Print the physical state of one convoy unit (pose, physics, attach, fold, animations, components).
local function iaSpawnStepDescribeUnit(label, ia)
	if ia == nil or ia.vehicle == nil or ia.vehicle.rootNode == nil then
		IAprintDebug("iaSpawnStepDescribeUnit", "  " .. label .. ": none")
		return
	end
	local v = ia.vehicle
	local x, y, z = getWorldTranslation(v.rootNode)
	local yaw = getNodeYawFromForward(v.rootNode, 0)
	local attacher = nil
	if type(v.getAttacherVehicle) == "function" then
		attacher = v:getAttacherVehicle()
	end
	IAprintDebug("iaSpawnStepDescribeUnit", string.format("  %s: %s pos=(%s, %s, %s) yaw=%s physics=%s wrapperVisible=%s attachedTo=%s storedRot=%s",
		label, tostring(ia.vehicleName or ia.name), iaSpawnStepFmt(x), iaSpawnStepFmt(y), iaSpawnStepFmt(z),
		iaSpawnStepFmt(yaw), tostring(v.isAddedToPhysics), tostring(ia.vehicleIsVisible),
		tostring(attacher ~= nil and (attacher.getName and attacher:getName() or attacher.rootNode) or nil),
		iaSpawnStepFmt(ia.rotation)))
	local fs = v.spec_foldable
	if fs ~= nil then
		IAprintDebug("iaSpawnStepDescribeUnit", string.format("    fold: foldAnimTime=%s foldMoveDirection=%s turnOnFoldDirection=%s foldingParts=%d",
			iaSpawnStepFmt(fs.foldAnimTime), tostring(fs.foldMoveDirection), tostring(fs.turnOnFoldDirection),
			fs.foldingParts ~= nil and #fs.foldingParts or 0))
		for i, part in ipairs(fs.foldingParts or {}) do
			local t = nil
			if part.animationName ~= nil and type(v.getAnimationTime) == "function" then
				t = v:getAnimationTime(part.animationName)
			end
			IAprintDebug("iaSpawnStepDescribeUnit", string.format("      foldingPart %d anim=%s time=%s componentJoint=%s", i, tostring(part.animationName), iaSpawnStepFmt(t), tostring(part.componentJoint ~= nil)))
		end
	end
	local anim = v.spec_animatedVehicle
	if anim ~= nil and anim.animations ~= nil and type(v.getAnimationTime) == "function" then
		for name, _ in pairs(anim.animations) do
			local okT, t = IAsafeCall("IAConsoleCommands.getAnimationTime", v.getAnimationTime, v, name)
			IAprintDebug("iaSpawnStepDescribeUnit", string.format("    animation %s time=%s", tostring(name), okT and iaSpawnStepFmt(t) or "?"))
		end
	end
	local comp1 = v.components ~= nil and v.components[1] or nil
	for i, c in ipairs(v.components or {}) do
		local cx, cy, cz = getWorldTranslation(c.node)
		local line = string.format("    component %d pos=(%s, %s, %s)", i, iaSpawnStepFmt(cx), iaSpawnStepFmt(cy), iaSpawnStepFmt(cz))
		if i > 1 and comp1 ~= nil then
			local fx, fy, fz = localDirectionToWorld(c.node, 0, 0, 1)
			local lx, ly, lz = worldDirectionToLocal(comp1.node, fx, fy, fz)
			local ox, oy, oz = worldToLocal(comp1.node, cx, cy, cz)
			line = line .. string.format(" pitchVsComp1=%.1fdeg offsetInComp1=(%s, %s, %s)", math.deg(math.atan2(ly, lz)),
				iaSpawnStepFmt(ox), iaSpawnStepFmt(oy), iaSpawnStepFmt(oz))
		end
		IAprintDebug("iaSpawnStepDescribeUnit", line)
	end
	for i, j in ipairs(v.componentJoints or {}) do
		IAprintDebug("iaSpawnStepDescribeUnit", string.format("    componentJoint %d jointIndex=%s", i, tostring(j.jointIndex)))
	end
end

--- Developer console: iaSpawnStep <neighbour> <step> [back|front]
-- Steps: info, tractor (release step 1), teleport (hitch pose, out of physics, visible),
-- physics (addToPhysics), attach (attachImplement), fill, fold, unfold,
-- finish (commit situation as loaded), auto (release the normal step 3).
function IANeighbours:consoleCommandIaSpawnStep(neighbourToken, stepToken, roleToken)
	local function trim(v)
		if v == nil then return nil end
		local s = tostring(v):match("^%s*(.-)%s*$") or ""
		return s ~= "" and s or nil
	end
	neighbourToken, stepToken, roleToken = trim(neighbourToken), trim(stepToken), trim(roleToken)
	if neighbourToken == nil or stepToken == nil then
		IAprintDebug("trim", "[iaSpawnStep] Usage: iaSpawnStep <neighbour> <info|tractor|teleport|physics|attach|fill|fold|unfold|finish|auto> [back|front]")
		return
	end
	local neighbour = self:resolveNeighbourForConsoleToken(neighbourToken)
	if neighbour == nil then
		IAprintDebug("trim", "[iaSpawnStep] No neighbour matches: " .. tostring(neighbourToken))
		return
	end
	local sit = neighbour.activeSituation
	if sit == nil then
		IAprintDebug("trim", "[iaSpawnStep] " .. tostring(neighbour.name) .. " has no active situation")
		return
	end
	local step = string.lower(stepToken)
	local role = string.lower(roleToken or "back")
	local main = sit.vehicle
	local att = (role == "front") and sit.attachmentFront or sit.attachmentBack
	local function describe()
		IAprintDebug("describe", string.format("[iaSpawnStep] %s situation=%s loadStep=%s place=%s stepMode=%s", tostring(neighbour.name),
			tostring(sit.id), tostring(sit.loadStep), tostring(sit.place ~= nil and sit.place.id or nil), tostring(IANeighbours.debugSpawnStepMode == true)))
		iaSpawnStepDescribeUnit("main", main)
		iaSpawnStepDescribeUnit("back", sit.attachmentBack)
		iaSpawnStepDescribeUnit("front", sit.attachmentFront)
	end
	if step == "info" then
		describe()
		return
	end
	if step == "tractor" then
		sit._debugReleaseStep1 = true
		IAprintDebug("describe", "[iaSpawnStep] step 1 released - tractor is placed on the next update (then iaSpawnStep ... info)")
		return
	end
	if step == "auto" then
		if att ~= nil then att._debugManualStep = nil end
		sit._debugReleaseStep1 = true
		sit._debugManualStepRelease = true
		IAprintDebug("describe", "[iaSpawnStep] released - normal spawn continues on the next update")
		return
	end
	if main == nil or main.vehicle == nil then
		IAprintDebug("describe", "[iaSpawnStep] situation has no main vehicle")
		return
	end
	if att == nil or att.vehicle == nil then
		IAprintDebug("describe", "[iaSpawnStep] situation has no " .. role .. " attachment")
		return
	end
	att._debugManualStep = true
	local ok, err = true, nil
	if step == "teleport" then
		local identify = (role == "front") and identifyAttachmentJointFront or identifyAttachmentJoint
		local joint, attacherIndex, attachmentNode, vehicleAttacherNode = identify(att.vehicle, main.vehicle)
		if joint == nil or attacherIndex == nil then
			IAprintDebug("describe", "[iaSpawnStep] no matching attacher joint")
			return
		end
		sit._debugStepJoint = { joint = joint, index = attacherIndex }
		local x, _, z = calculateAttachmentRootPosition2(main.vehicle.rootNode, att.vehicle.rootNode, vehicleAttacherNode, attachmentNode)
		local y = MathUtil.round(getTerrainHeightAtWorldPos(g_terrainNode, x, 0, z), 1) + 0.5
		att.vehicleIsVisible = false
		ok, err = IAsafeCall("IAConsoleCommands.teleportImplement", function()
			local tOk, tErr = att:mech_teleportToPose({ x = x, y = y, z = z, rotation = main.rotation })
			att.vehicle:setVisibility(true)
			if tOk == false then error(tErr) end
		end)
		IAprintConsole("IANeighbours:consoleCommandIaSpawnStep", string.format("[iaSpawnStep] teleport to hitch pose (%.2f, %.2f, %.2f) rot=%s - out of physics, visible", x, y, z, iaSpawnStepFmt(main.rotation)))
	elseif step == "physics" then
		ok, err = IAsafeCall("IAConsoleCommands.showImplement", function() att:mech_show() end)
		IAprintConsole("IANeighbours:consoleCommandIaSpawnStep", "[iaSpawnStep] addToPhysics + visible")
	elseif step == "attach" then
		local j = sit._debugStepJoint
		if j == nil then
			local identify = (role == "front") and identifyAttachmentJointFront or identifyAttachmentJoint
			local joint, attacherIndex = identify(att.vehicle, main.vehicle)
			j = { joint = joint, index = attacherIndex }
		end
		ok, err = IAsafeCall("IAConsoleCommands.attachImplement", function()
			main.vehicle:attachImplement(att.vehicle, j.joint, j.index, true, nil, nil, false)
		end)
		IAprintConsole("IANeighbours:consoleCommandIaSpawnStep", "[iaSpawnStep] attachImplement joint=" .. tostring(j.joint) .. " index=" .. tostring(j.index))
	elseif step == "fill" then
		ok, err = IAsafeCall("IAConsoleCommands.fillAttachmentBack", function() sit:fillAttachmentBackIfNeeded() end)
		IAprintConsole("IANeighbours:consoleCommandIaSpawnStep", "[iaSpawnStep] fillAttachmentBackIfNeeded")
	elseif step == "fold" then
		ok, err = IAsafeCall("IAConsoleCommands.foldImplement", function() att:tryFold("iaSpawnStep") end)
		IAprintConsole("IANeighbours:consoleCommandIaSpawnStep", "[iaSpawnStep] tryFold")
	elseif step == "unfold" then
		ok, err = IAsafeCall("IAConsoleCommands.unfoldImplement", function() att:tryUnfold("iaSpawnStep") end)
		IAprintConsole("IANeighbours:consoleCommandIaSpawnStep", "[iaSpawnStep] tryUnfold")
	elseif step == "finish" then
		att._debugManualStep = nil
		ok, err = IAsafeCall("IAConsoleCommands.restoreSpawnStepSituation", function()
			sit:setDesiredConvoyPresencePolicy({ setMain = false })
		end)
		sit._debugManualStepRelease = true
		sit.initCommitted = true
		sit.loadStep = 99
		sit.loaded = true
		IAprintConsole("IANeighbours:consoleCommandIaSpawnStep", "[iaSpawnStep] situation committed as loaded (presence policy set, no further automatic steps)")
	else
		IAprintConsole("IANeighbours:consoleCommandIaSpawnStep", "[iaSpawnStep] unknown step: " .. tostring(stepToken))
		return
	end
	if not ok then
		IAprintConsole("IANeighbours:consoleCommandIaSpawnStep", "[iaSpawnStep] step failed: " .. tostring(err))
	end
	describe()
end


--- Developer console: iaExpireSituation <neighbour> — expire the active situation on the next update.
function IANeighbours:consoleCommandIaExpireSituation(neighbourToken)
	local token = neighbourToken ~= nil and (tostring(neighbourToken):match("^%s*(.-)%s*$") or "") or ""
	if token == "" then
		IAprintConsole("IANeighbours:consoleCommandIaExpireSituation", "[iaExpireSituation] Usage: iaExpireSituation <neighbour>")
		return
	end
	local neighbour = self:resolveNeighbourForConsoleToken(token)
	if neighbour == nil then
		IAprintConsole("IANeighbours:consoleCommandIaExpireSituation", "[iaExpireSituation] No neighbour matches: " .. token)
		return
	end
	if neighbour.activeSituation == nil then
		IAprintConsole("IANeighbours:consoleCommandIaExpireSituation", "[iaExpireSituation] " .. tostring(neighbour.name) .. " has no active situation")
		return
	end
	neighbour.activeSituation._forceExpired = true
	IAprintConsole("IANeighbours:consoleCommandIaExpireSituation", "[iaExpireSituation] " .. tostring(neighbour.name) .. ": situation " .. tostring(neighbour.activeSituationId)
		.. " expires on the next update (next pick: " .. tostring(neighbour._debugForcedNextSituationId or "random") .. ")")
end

--- Developer console: iaForceNextSituation <neighbour> <situationId|off> — one-shot pin for getNextSituation.
function IANeighbours:consoleCommandIaForceNextSituation(neighbourToken, situationToken)
	local function trim(v)
		if v == nil then return nil end
		local s = tostring(v):match("^%s*(.-)%s*$") or ""
		return s ~= "" and s or nil
	end
	neighbourToken, situationToken = trim(neighbourToken), trim(situationToken)
	if neighbourToken == nil or situationToken == nil then
		IAprintDebug("trim", "[iaForceNextSituation] Usage: iaForceNextSituation <neighbour> <situationId|off>")
		return
	end
	local neighbour = self:resolveNeighbourForConsoleToken(neighbourToken)
	if neighbour == nil then
		IAprintDebug("trim", "[iaForceNextSituation] No neighbour matches: " .. neighbourToken)
		return
	end
	if string.lower(situationToken) == "off" then
		neighbour._debugForcedNextSituationId = nil
		IAprintDebug("trim", "[iaForceNextSituation] " .. tostring(neighbour.name) .. ": cleared")
		return
	end
	neighbour._debugForcedNextSituationId = situationToken
	IAprintDebug("trim", "[iaForceNextSituation] " .. tostring(neighbour.name) .. ": next situation pick -> " .. situationToken .. " (one-shot)")
end
