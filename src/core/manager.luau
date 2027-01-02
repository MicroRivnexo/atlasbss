const Types = require("@s/types")
const State = require("@s/state")
const Context = State.Context

export type Task = {
	read Name: string,
	read SkipConditions: { Types.TaskSkipCondition? }?,
	read Priority: number,
	read FN: (Types.Context, ...any) -> boolean | string,
}

const Queue: { Task } = {}
const Fallback: { Task } = {}
const EnabledTasks: { [string]: boolean? } = {}

const Priorities: { [string]: number? } = {}
local last_priority = 0

const function find_priority_index(list: { Task }, target_prio: number, high: number, inclusive: boolean): number
	local low = 1

	while low <= high do
		const mid = bit32.rshift(low + high, 1)
		const mid_prio = list[mid].Priority

		if mid_prio < target_prio or (inclusive and mid_prio == target_prio) then
			low = mid + 1
		else
			high = mid - 1
		end
	end

	return low
end

const function Add(
	name: string,
	fn: (Types.Context, ...any) -> boolean | string,
	fallback: boolean?,
	skip_conditions: { Types.TaskSkipCondition? }?,
	priority: number?
)
	const target_queue = if fallback then Fallback else Queue
	const next_prio = priority or (last_priority + 2)

	Priorities[name] = next_prio
	last_priority = next_prio

	const entry = {
		Name = name,
		SkipConditions = skip_conditions,
		Priority = next_prio,
		FN = fn,
	}

	const count = #target_queue
	if count == 0 or target_queue[count].Priority <= next_prio then
		target_queue[count + 1] = entry
		return
	end

	const index = find_priority_index(target_queue, next_prio, count - 1, true)
	table.insert(target_queue, index, entry)
end

const function Remove(name: string, fallback: boolean?)
	-- stylua: ignore start
	const prio = Priorities[name]
	if not prio then return end
	-- stylua: ignore end

	Priorities[name] = nil
	const target_queue: { Task } = if fallback then Fallback else Queue
	const start_index = find_priority_index(target_queue, prio, #target_queue, false)

	for i = start_index, #target_queue do
		const entry = target_queue[i]
		if entry.Priority ~= prio then
			break
		end

		if entry.Name == name then
			table.remove(target_queue, i)
			break
		end
	end
end

const function Cancel(name: string, bool: boolean?, task: Task?, cancel_key: Types.TaskCancelKey, set_value: boolean?)
	if set_value then
		EnabledTasks[name] = bool or nil
	end

	if not task or Context[cancel_key] then
		return
	end

	local cancel: boolean?
	if bool then
		const prio = Priorities[name]
		cancel = if prio then prio <= task.Priority else nil
	else
		cancel = task.Name == name and Priorities[name] == task.Priority
	end

	if cancel then
		Context[cancel_key] = true
	end
end

const function CancelTask1(name: string)
	const t1 = State.Task1
	const prio = Priorities[name]

	if t1 and prio and prio < t1.Priority then
		Context.Cancelled = true
	end
end

const function CancelTask2(name: string)
	const t2 = State.Task2
	const prio = Priorities[name]

	-- A new flame is a facing update, not a reason to abandon a pickup.
	-- A second disk from the same burst must not interrupt its predecessor.
	if t2 then
		const beam = t2.Name == "precise" or t2.Name == "precisemaintain" or t2.Name == "xflamelineup"
		const token = t2.Name == "token" or t2.Name == "prioritytoken" or t2.Name == "tokenlink"
		if name == "preciseavoid" then
			if beam or Context.NoFarm or Context.LootOnly then return end
			if token then
				if Context.PickupUntil and os.clock() < Context.PickupUntil then return end
				-- The next pass rebuilds avoidance before choosing a disk.
				-- An unrelated obstacle must not block a time-limited pickup.
				if prio and prio < (Context.Priority or t2.Priority) then Context.Cancelled2 = true end
				return
			end
		end
		if (name == "xflame" or name == "xflamelineup" or name == "flames")
			and (beam or token or t2.Name == "overlap") then
			return
		end
		if (name == "showers" or name == "coconuts" or name == "combo")
			and token and Context.PickupUntil and os.clock() < Context.PickupUntil then
			return
		end
	end

	if t2 and prio and not Context.Avoid and prio < (Context.Priority or t2.Priority) then
		Context.Cancelled2 = true
	end
end

return {
	Queue = Queue,
	Fallback = Fallback,
	EnabledTasks = EnabledTasks,
	Priorities = Priorities,

	Add = Add,
	Remove = Remove,
	Cancel = Cancel,
	CancelTask1 = CancelTask1,
	CancelTask2 = CancelTask2,
}
