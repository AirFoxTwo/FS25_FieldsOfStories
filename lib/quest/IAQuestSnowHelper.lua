--
-- FS25 - InteractiveNeighbours - Snow Helper
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 16.10.2026
-- @Version: 1.0.0.0
-- Snow-specific probe helpers for the quest system (clear_snow step, snow condition). Kept
-- separate from IAQuestVehicleCondition so the snow research surface is one file; the engine
-- calls are all nil-safe and pcall-guarded.
--
-- Pure module: no IANeighbours instance required.

IAQuestSnowHelper = {}

--- Snow depth in metres at the snow system's global sample (nil when unknown).
function IAQuestSnowHelper.getSnowDepth()
	if IAQuestVehicleCondition ~= nil then
		return IAQuestVehicleCondition.getSnowDepth()
	end
	return nil
end

--- "snow" when there is measurable snow, "none" when the system reports zero, nil when unknown.
function IAQuestSnowHelper.getSnowState()
	if IAQuestVehicleCondition ~= nil then
		return IAQuestVehicleCondition.getSnowState()
	end
	return nil
end

--- Clear snow at a world X/Z position (best-effort; false when unsupported).
function IAQuestSnowHelper.clearSnowAtPosition(x, z)
	if IAQuestVehicleCondition ~= nil then
		return IAQuestVehicleCondition.clearSnowAtPosition(x, z)
	end
	return false
end

--- Human-readable probe summary for console output / tests.
function IAQuestSnowHelper.probe()
	local depth = IAQuestSnowHelper.getSnowDepth()
	local state = IAQuestSnowHelper.getSnowState()
	return {
		available = depth ~= nil,
		depth = depth,
		state = state,
	}
end

return IAQuestSnowHelper
