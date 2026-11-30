--
-- FS25 - InteractiveNeighbours - Quest Follow (R24 / M6, Kyle's workout)
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 01.11.2026
-- @Version: 1.0.0.0
--
-- R24: merge with feature/charakter_animation later (follow path + facing next waypoint, no animation)
--
-- The character (quest giver) walks BEHIND the player along the path the player actually walked:
--   * while a follow-enabled step (`run_distance`, and the `goto` return leg that follows it) is
--     current, the player's position is recorded as breadcrumbs, sampled every
--     SAMPLE_DISTANCE_M metres (not every frame),
--   * every breadcrumb older than FOLLOW_DISTANCE_M of walked path is dropped, so the character
--     always walks towards the OLDEST remaining breadcrumb: it trails the player by ~5 m and,
--     when the player stops, it walks the remaining ~5 m of breadcrumbs up and stops behind him,
--   * the character's yaw is the direction to the NEXT recorded waypoint
--     (MathUtil.getYRotationFromDirection) — NOT the player's recorded orientation,
--   * the human model is placed exactly like the situation system already places it
--     (IANeighbour.realPosition* + IANeighbour:syncHumanModelWorldPose), so no animation/clip work
--     is done here at all. The walking clip belongs to feature/charakter_animation.
--
-- Everything is optional and fail-soft:
--   * IAQuestFollow.ENABLED = false switches the whole mechanic off (quests are unaffected),
--   * a runtime error disables it for that run with ONE IAprintDebug warning
--     (runtime.iaFollowDisabled) — the quest never depends on the follow path,
--   * a missing NPC / missing player / npc model not spawned is a silent no-op.
--
-- Test probe: IAQuestFollow.getState(runtime) → { active, points, distance, stepId } | nil.

IAQuestFollow = {}

--- Master switch. false = no path recording, no NPC movement (quests keep working).
IAQuestFollow.ENABLED = true
--- Record one breadcrumb every N metres the player walks (never per frame).
IAQuestFollow.SAMPLE_DISTANCE_M = 2.0
--- Trailing distance the character keeps behind the player.
IAQuestFollow.FOLLOW_DISTANCE_M = 5.0
--- Character walking speed (m/s of real time); catch-up boost applies when he fell behind.
IAQuestFollow.SPEED_MPS = 4.5
--- A single-frame position delta above this is a teleport / test jump, not a walked step.
IAQuestFollow.MAX_JUMP_M = 40.0
--- Hard cap on the breadcrumb list (the 5 m window needs 3 points; the cap only guards
--- against pathological paths).
IAQuestFollow.MAX_POINTS = 64
--- Step types during which a follow session may exist. Any other step (the debrief
--- meet_character, an item step, …) ends the session and hands the NPC back.
IAQuestFollow.FOLLOW_STEP_TYPES = {
	run_distance = true,
	goto = true,
}

--- True when the mechanic may run at all (flag + a live mission).
function IAQuestFollow.isEnabled()
	if IAQuestFollow.ENABLED ~= true then
		return false
	end
	if g_currentMission == nil then
		return false
	end
	return true
end

--- Test/inspection probe for the current follow session of a run.
--- @return table|nil { active = true, points = <breadcrumb count>, distance = <recorded m>,
---                     stepId = <step that started the session>, x, z }
function IAQuestFollow.getState(runtime)
	local state = runtime ~= nil and runtime.iaFollow or nil
	if state == nil then
		return nil
	end
	return {
		active = true,
		points = state.points ~= nil and #state.points or 0,
		distance = state.distance or 0,
		stepId = state.stepId,
		x = state.lastX,
		z = state.lastZ,
	}
end

--- Drop the follow session of a run (quest end, step change, savegame reset).
function IAQuestFollow.reset(runtime)
	if runtime ~= nil then
		runtime.iaFollow = nil
	end
end

local function distanceXZ(ax, az, bx, bz)
	if ax == nil or az == nil or bx == nil or bz == nil then
		return nil
	end
	local dx = bx - ax
	local dz = bz - az
	return math.sqrt(dx * dx + dz * dz)
end

--- XZ of the local player, or nil when unknown.
function IAQuestFollow.getPlayerXZ(context)
	if context ~= nil and context.currentPosition ~= nil then
		local position = context.currentPosition
		if position.x ~= nil and position.z ~= nil then
			return position.x, position.z
		end
	end
	if context ~= nil and context.playerPosition ~= nil then
		local position = context.playerPosition
		if position.x ~= nil and position.z ~= nil then
			return position.x, position.z
		end
	end
	if g_localPlayer ~= nil and type(g_localPlayer.getPosition) == "function" then
		local ok, x, _, z = IAsafeCall("IAQuestFollow.getPlayerPosition",
			g_localPlayer.getPosition, g_localPlayer)
		if ok and x ~= nil and z ~= nil then
			return x, z
		end
	end
	return nil, nil
end

--- True while the player is on foot (a recorded car ride must not drag the character along).
function IAQuestFollow.isPlayerOnFoot(context)
	if context ~= nil and (context.vehicle ~= nil or context.currentVehicle ~= nil) then
		return false
	end
	if g_localPlayer ~= nil and type(g_localPlayer.getCurrentVehicle) == "function" then
		local ok, vehicle = IAsafeCall("IAQuestFollow.getPlayerVehicle",
			g_localPlayer.getCurrentVehicle, g_localPlayer)
		if ok and vehicle ~= nil then
			return false
		end
	end
	return true
end

--- Quest giver neighbour of a run (nil-safe; IAQuestMission owns the canonical lookup).
function IAQuestFollow.getGiver(runtime)
	if runtime == nil then
		return nil
	end
	if IAQuestMission ~= nil and type(IAQuestMission.getNeighbour) == "function" then
		local neighbour = IAQuestMission.getNeighbour(runtime)
		if neighbour ~= nil then
			return neighbour
		end
	end
	local definition = runtime.definition
	local characterId = definition ~= nil and definition.character or nil
	if characterId == nil or IANeighbours == nil or IANeighbours.neighbours == nil then
		return nil
	end
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and not neighbour.isDeleted
			and tostring(neighbour.id) == tostring(characterId) then
			return neighbour
		end
	end
	return nil
end

--- Drop breadcrumbs older than `keepM` metres of walked path (front of the list).
function IAQuestFollow.trimPath(points, keepM)
	if points == nil or #points < 2 then
		return
	end
	local total = 0
	local cut = 1
	for index = #points, 2, -1 do
		local segment = distanceXZ(points[index].x, points[index].z, points[index - 1].x, points[index - 1].z)
		total = total + (segment or 0)
		cut = index - 1
		if total > keepM then
			break
		end
	end
	for index = cut - 1, 1, -1 do
		table.remove(points, index)
	end
end

--- Place the character at the oldest breadcrumb (capped speed) and face the next waypoint.
function IAQuestFollow.moveNpc(runtime, context, state, dt)
	if state == nil or state.points == nil or #state.points == 0 then
		return
	end
	local neighbour = IAQuestFollow.getGiver(runtime)
	if neighbour == nil or type(neighbour.syncHumanModelWorldPose) ~= "function" then
		return
	end
	-- The human model must exist; without it we only remember the path (the NPC is invisible,
	-- e.g. driving around in his own schedule) and never teleport a later respawn into the world.
	if neighbour.npcInstance == nil then
		return
	end
	local target = state.points[1]
	local x, z = target.x, target.z
	local deltaTime = tonumber(dt)
	if deltaTime == nil or deltaTime <= 0 or deltaTime > 1 then
		deltaTime = 1 / 60
	end
	local npcX, npcZ = neighbour.realPositionX, neighbour.realPositionZ
	local dist = distanceXZ(npcX, npcZ, x, z)
	if dist ~= nil and dist > 0 then
		local speed = IAQuestFollow.SPEED_MPS
		if dist > IAQuestFollow.FOLLOW_DISTANCE_M * 2 then
			-- Fell behind (reload, teleport, long stop): walk faster instead of teleporting.
			speed = speed * 1.8
		end
		local stepLength = speed * deltaTime
		if dist > stepLength then
			local factor = stepLength / dist
			x = npcX + (x - npcX) * factor
			z = npcZ + (z - npcZ) * factor
		end
	end
	-- Orientation = look at the NEXT recorded waypoint (never the player's recorded rotation).
	local nextPoint = state.points[2]
	if nextPoint == nil then
		local playerX, playerZ = IAQuestFollow.getPlayerXZ(context)
		if playerX ~= nil then
			nextPoint = { x = playerX, z = playerZ }
		end
	end
	local rotation = neighbour.realRotation
	if nextPoint ~= nil and MathUtil ~= nil and type(MathUtil.getYRotationFromDirection) == "function" then
		local ok, yaw = IAsafeCall("IAQuestFollow.getDirectionYaw",
			MathUtil.getYRotationFromDirection, nextPoint.x - x, nextPoint.z - z)
		if ok and yaw ~= nil then
			rotation = yaw
		end
	end
	neighbour.realPositionX = x
	neighbour.realPositionZ = z
	if rotation ~= nil then
		neighbour.realRotation = rotation
	end
	-- Same placement path the situation system uses (terrain height + model node).
	IAsafeCall("IAQuestFollow.syncHumanModelWorldPose", neighbour.syncHumanModelWorldPose, neighbour)
end

--- Per-frame follow update (cheap: one position read, one distance compare, at most one sample).
--- @param table step current quest step (its type decides whether a session may run)
--- @param table runtime quest runtime (owns the session state)
--- @param table context manager context (player position / vehicle / dt)
--- @param boolean canStart true only for steps that may OPEN a session (run_distance)
function IAQuestFollow._update(step, runtime, context, canStart)
	local stepType = string.lower(tostring(step.type or ""))
	local state = runtime.iaFollow
	if IAQuestFollow.FOLLOW_STEP_TYPES[stepType] ~= true then
		-- Any other step ends the session (the NPC is handed back to the situation system).
		runtime.iaFollow = nil
		return true
	end
	local playerX, playerZ = IAQuestFollow.getPlayerXZ(context)
	if playerX == nil or playerZ == nil then
		return true
	end
	local onFoot = IAQuestFollow.isPlayerOnFoot(context) == true
	if state == nil then
		if canStart ~= true or not onFoot then
			return true
		end
		runtime.iaFollow = {
			points = {},
			lastX = playerX,
			lastZ = playerZ,
			distance = 0,
			stepId = step.id,
		}
		return true
	end
	local delta = distanceXZ(state.lastX, state.lastZ, playerX, playerZ)
	if delta == nil then
		return true
	end
	if delta > IAQuestFollow.MAX_JUMP_M then
		-- Teleport / test jump: drop the recorded path and re-anchor behind the player instead of
		-- letting the character sprint across the map.
		state.points = {}
		state.distance = 0
		state.lastX, state.lastZ = playerX, playerZ
		return true
	end
	if not onFoot then
		-- Driving: keep the anchor current but do not extend the breadcrumb trail.
		state.lastX, state.lastZ = playerX, playerZ
		return true
	end
	state.lastX, state.lastZ = playerX, playerZ
	state.distance = (state.distance or 0) + delta
	local newest = state.points[#state.points]
	local sampleDistance = distanceXZ(newest ~= nil and newest.x or nil, newest ~= nil and newest.z or nil, playerX, playerZ)
	if newest == nil or sampleDistance == nil or sampleDistance >= IAQuestFollow.SAMPLE_DISTANCE_M then
		if #state.points >= IAQuestFollow.MAX_POINTS then
			table.remove(state.points, 1)
		end
		table.insert(state.points, { x = playerX, z = playerZ })
	end
	IAQuestFollow.trimPath(state.points, IAQuestFollow.FOLLOW_DISTANCE_M)
	IAQuestFollow.moveNpc(runtime, context, state, context ~= nil and context.dt or nil)
	return true
end

--- Fail-soft entry point: never raises, disables itself for the run on the first error.
--- @return boolean true when the update ran
function IAQuestFollow.tick(step, runtime, context, canStart)
	if step == nil or runtime == nil then
		return false
	end
	if IAQuestFollow.ENABLED ~= true or runtime.iaFollowDisabled == true then
		return false
	end
	local ok, err = IAsafeCall("IAQuestFollow.update", IAQuestFollow._update,
		step, runtime, context, canStart == true)
	if not ok then
		runtime.iaFollowDisabled = true
		runtime.iaFollow = nil
		if type(IAprintDebug) == "function" then
			IAprintDebug("IAQuestFollow.tick()", "follow mechanic disabled for quest "
				.. tostring(runtime.id or "?") .. " (fail-soft, quest continues): " .. tostring(err))
		end
		return false
	end
	return true
end

return IAQuestFollow
