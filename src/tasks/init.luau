const Types = require("@s/types")
const StateConfig = require("@s/core/config").State

const State = require("@s/state")
const Context = State.Context

const Manager = require("@s/core/manager")
const EnabledTasks = Manager.EnabledTasks
const Queue = Manager.Queue
const Fallback = Manager.Fallback

const IsPlayerFrozen = require("@s/remotes").IsPlayerFrozen
const Tasks = require("@s/core/tasks")

const Services = require("@s/services")
const Player = Services.LocalPlayer
const RunService = Services.RunService

const TASK_ERROR_INTERVAL = 1
const TASK_ERROR_BACKOFF = 5
const CRITICAL_FALLBACK: { [string]: boolean? } = {
	movetofield = true,
	convert = true,
	avoidmobs = true,
}
const last_task_error: { [string]: number? } = {}
const task_backoff_until: { [string]: number? } = {}

const function should_skip(skip_conditions: { Types.TaskSkipCondition? }): boolean
	for _, v in skip_conditions do
		if Context[v] then
			return true
		end
	end

	return false
end

const function running(): boolean
	return State.Active and StateConfig.autofarm and State.Humanoid.Health > 0
end

const function run_task(data: Types.Task, fallback: boolean): (boolean | string)?
	const backoff = task_backoff_until[data.Name]
	if backoff and os.clock() < backoff then
		if fallback and CRITICAL_FALLBACK[data.Name] then
			return "abort"
		end
		return "skip"
	end

	const parent_priority = Context.Priority
	if fallback then
		Context.Cancelled2 = nil
		State.Task2 = data
		const prio = Manager.Priorities.movetofield

		if prio and data.Priority > prio then
			State.Status = "farm"
		end
	else
		Context.Cancelled = nil
		Context.Cancelled2 = nil
		State.Task1 = data
		State.Task2 = nil
	end

	const identity = getthreadidentity()

	const ok, result = xpcall(data.FN, function(message)
		return debug.traceback(tostring(message), 2)
	end, Context)

	setthreadidentity(identity)
	-- A pass with nothing left to walk to can finish before the next
	-- heartbeat. Preserve facing across this gap only while idle on-field.
	if ok and State.Status == "farm" and StateConfig.face_fires and not Context.Cancelled and not Context.Cancelled2 then
		State.FarmIdleUntil = os.clock() + 0.12
		State.FarmIdleField = State.FieldName
	else
		State.FarmIdleUntil = nil
	end
	State.Status = nil

	if fallback then
		State.Task2 = nil
		Context.PickupUntil = nil
		Context.Priority = parent_priority
	end

	if ok then
		task_backoff_until[data.Name] = nil
		return result
	end

	const now = os.clock()
	task_backoff_until[data.Name] = now + TASK_ERROR_BACKOFF
	const last = last_task_error[data.Name]

	if not last or now - last >= TASK_ERROR_INTERVAL then
		last_task_error[data.Name] = now

		const shown, reason = pcall(function()
			const notify = assert(State.Notify)
			notify(`Task Error: {data.Name} (paused {TASK_ERROR_BACKOFF}s)`, tostring(result), { Type = "error", Persistent = true })
		end)

		if not shown then
			warn("Task Error:", data.Name, result, "(not shown:", reason, ")")
		end
	end

	if fallback and CRITICAL_FALLBACK[data.Name] then
		return "abort"
	end

	return "skip"
end

const function run_fallback(): boolean
	for _, data in Fallback do
		if not running() or Context.Cancelled then
			return false
		end

		if EnabledTasks[data.Name] and not (data.SkipConditions and should_skip(data.SkipConditions)) then
			const result = run_task(data, true)
			if not result or result == "abort" then
				return false
			end
		end
	end
	return true
end

const function Farm(task_context: Types.Context?): boolean
	if Context.Cancelled then
		return false
	end

	table.clear(Context)

	if task_context then
		for k, v in task_context do
			Context[k] = v
		end
	end

	return run_fallback()
end

const function Start()
	Tasks.Add("farm", function()
		while RunService.Heartbeat:Wait() do
			if State.Humanoid.Health <= 0 then
				const old_char = State.Character
				const deadline = os.clock() + 10
				while State.Character == old_char and os.clock() < deadline do
					RunService.Heartbeat:Wait()
				end
				task.wait(0.5)
				continue
			end

			if running() then
				table.clear(Context)

				for _, data in Queue do
					if not running() then
						break
					end

					if
						EnabledTasks[data.Name]
						and (data.Name == "menus" or data.Name == "party_cake" or not IsPlayerFrozen())
						and not (data.SkipConditions and should_skip(data.SkipConditions))
					then
						-- stylua: ignore start
						local result = run_task(data, false)
						if result == "planters_then_farm" then
							-- Run through the normal task boundary for cancellation and error backoff.
							result = "farm"
							for _, other in Queue do
								if other.Name ~= "planters" then continue end
								if not running() or Context.Cancelled or IsPlayerFrozen() then
									result = false
								elseif EnabledTasks.planters and not (other.SkipConditions and should_skip(other.SkipConditions)) then
									const done = run_task(other, false)
									State.Task1 = data
									if not done or Context.Cancelled or not running() then result = false end
								end
								break
							end
						end
						if result == "farm" then run_fallback() end
						State.Task1 = nil
						-- stylua: ignore end

						if not result or result == "farm" or Context.Cancelled then
							break
						end
					end
				end
			else
				task.wait(0.05)
			end
		end
	end)
end

return {
	Farm = Farm,
	Start = Start,
}
