-- IADriveSituation.lua
-- DEPRECATED compatibility stub — drive logic has been integrated into IASituation.
-- (c) 2026 Fields of Stories
--
-- All drive functionality is now handled natively by IASituation:
--   - IASituation.DRIVE_STATE_* constants for drive state enum
--   - IASituation.DRIVE_LOADSTEP_* constants for loadStep range 10-19
--   - IASituation:_manageDrivePositioning() for the main drive tick
--   - IASituation:_driveStepSpawning(), _driveStepDriving(), _driveStepArriving() for phases
--   - IASituation:_driveCleanup() for resource cleanup
--
-- This stub provides backward-compatible state constants and delegates
-- remaining calls to the integrated IASituation methods.

IADriveSituation = {}

-- Drive state enum (mirrors IASituation.DRIVE_STATE_*)
IADriveSituation.STATE_SPAWNING  = IASituation.DRIVE_STATE_SPAWNING
IADriveSituation.STATE_DRIVING   = IASituation.DRIVE_STATE_DRIVING
IADriveSituation.STATE_ARRIVING  = IASituation.DRIVE_STATE_ARRIVING
IADriveSituation.STATE_COMPLETED = IASituation.DRIVE_STATE_COMPLETED
IADriveSituation.STATE_STUCK     = IASituation.DRIVE_STATE_STUCK

-- Deprecated constants (now in IASituationConfig)
IADriveSituation.STUCK_TIMEOUT_S = 120
IADriveSituation.ARRIVE_DISTANCE_M = 5

--- Deprecated: drive initialization is now in IASituation.new().
function IADriveSituation.init(situation)
	-- Fields are initialized in IASituation.new(); no-op stub
end

--- Deprecated: delegates to IASituation:_manageDrivePositioning().
function IADriveSituation.manageDrivePositioning(situation)
	if type(situation._manageDrivePositioning) == "function" then
		situation:_manageDrivePositioning()
	end
end

--- Deprecated: delegates to IASituation:_driveCleanup().
function IADriveSituation.cleanup(situation)
	if type(situation._driveCleanup) == "function" then
		situation:_driveCleanup()
	end
end

--- Deprecated: getStatusString.
function IADriveSituation.getStatusString(situation)
	if situation.driveState == IADriveSituation.STATE_SPAWNING then return "AD: spawning..."
	elseif situation.driveState == IADriveSituation.STATE_DRIVING then return "AD: driving to " .. (situation.driveTargetPlace ~= nil and situation.driveTargetPlace.name or "?")
	elseif situation.driveState == IADriveSituation.STATE_ARRIVING then return "AD: arriving..."
	elseif situation.driveState == IADriveSituation.STATE_STUCK then return "AD: STUCK!"
	elseif situation.driveState == IADriveSituation.STATE_COMPLETED then return "AD: done"
	end
	return "AD: ?"
end

