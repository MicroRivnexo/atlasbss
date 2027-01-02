const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State

const Remotes = require("@s/remotes")
const Field = require("@s/movement/field")
const FieldAvailable = require("@s/features/field_available")
const Toys = require("@s/features/toys")
const X4 = require("@s/features/x4")

const BOOSTER_MACHINES = {
	"Field Booster",
	"Blue Field Booster",
	"Red Field Booster",
}

const DICE_ORDER = { "Loaded Dice", "Smooth Dice", "Field Dice" }
const RETRY_DELAY = 3

local next_item_at = 0

const function read_boost(field: string, now: number): (number, number)
	const tile = if Remotes.GetBuffTile then Remotes.GetBuffTile(`{field} Boost`) else nil
	const stacks, left = X4.Read(tile, now)
	return stacks or 0, left or 0
end

const function pick_boosted_field(now: number): (string?, number, number)
	const bl = StateConfig.boosters_fields_bl
	const preferred = StateConfig.field
	local best_field: string?
	local best_stacks = 0
	local best_left = 0

	for field in Field.FieldNames do
		if (bl and bl[field]) or not FieldAvailable(field) then
			continue
		end
		const stacks, left = read_boost(field, now)
		if stacks <= 0 then
			continue
		end
		const better = not best_field
			or stacks > best_stacks
			or (stacks == best_stacks and field == preferred and best_field ~= preferred)
			or (stacks == best_stacks and (field == preferred) == (best_field == preferred) and left > best_left)
		if better then
			best_field = field
			best_stacks = stacks
			best_left = left
		end
	end

	return best_field, best_stacks, best_left
end

const function try_machine(data: any): boolean
	const allowed = StateConfig.boosters_allowed
	if type(allowed) ~= "table" then
		return false
	end

	for _, name in BOOSTER_MACHINES do
		if allowed[name] ~= true then
			continue
		end
		const toy = workspace.Toys:FindFirstChild(name)
		const platform = if toy then toy:FindFirstChild("Platform") else nil
		if not toy or not platform or not platform:IsA("BasePart") then
			continue
		end
		if Toys.GetCooldown(name, toy, data) <= 0 then
			const ok = Toys.DoToy(name, { Instance = toy, Position = platform.Position })
			return ok
		end
	end
	return false
end

const function can_use_item(name: string, data: any, now: number): boolean
	const allowed = StateConfig.boosters_allowed
	if type(allowed) ~= "table" or allowed[name] ~= true then
		return false
	end
	const info = X4.Sources[name]
	if not info or type(data.Eggs) ~= "table" or type(data.PlayerActiveTimes) ~= "table" then
		return false
	end
	if (data.Eggs[info.egg] or 0) <= 0 then
		return false
	end
	const last = data.PlayerActiveTimes[name]
	if type(last) == "number" and now - last < info.cooldown + 0.5 then
		return false
	end
	return true
end

const function use_item(name: string, data: any, now: number): boolean
	const console = assert(State.Console)
	const ok, err = pcall(Remotes.Event.PlayerActivesCommand, { Name = name })
	if ok then
		if type(data.PlayerActiveTimes) == "table" then
			data.PlayerActiveTimes[name] = now
		end
		console.Log(`Booster: used {name}`)
		next_item_at = os.clock() + RETRY_DELAY
		return true
	end
	console.Warn(`Booster: failed to use {name}:`, tostring(err))
	next_item_at = os.clock() + RETRY_DELAY
	return false
end

Manager.Add("boosters", function()
	if not StateConfig.autofarm or not StateConfig.boosters_enabled or StateConfig.x4_enabled then
		if not StateConfig.boosters_enabled then
			Manager.EnabledTasks.boosters = nil
		end
		return true
	end

	const data = Remotes.Cache()
	if type(data) ~= "table" then
		return true
	end

	const now = workspace:GetServerTimeNow()
	const min_boost = StateConfig.boosters_min or 1
	const wanted = math.max(min_boost, StateConfig.boosters_wanted or 1)
	const dice_time = StateConfig.boosters_dice_time or 90
	const required = StateConfig.boosters_required == true

	local field, stacks, left = pick_boosted_field(now)

	-- First spin any ready Field Booster if we need a boost or want higher stacks
	if (not field or stacks < wanted) and try_machine(data) then
		field, stacks, left = pick_boosted_field(workspace:GetServerTimeNow())
	end

	if Context.Cancelled then
		return false
	end

	const use_now = workspace:GetServerTimeNow()
	-- Use Glitter / Dice if allowed and needed
	if os.clock() >= next_item_at and (not required or (field ~= nil and stacks > 0)) then
		const target = field or StateConfig.field
		const target_ok = target
			and (not StateConfig.boosters_fields_bl or not StateConfig.boosters_fields_bl[target])
			and FieldAvailable(target)
		if target_ok then
			const needs_extend = stacks > 0 and left <= dice_time
			const needs_more = stacks < wanted

			if
				stacks > 0
				and left <= math.max(15, math.min(dice_time, 30))
				and Field.Find(State.Root.Position) == target
				and can_use_item("Glitter", data, use_now)
			then
				use_item("Glitter", data, use_now)
			elseif needs_more or needs_extend then
				for _, dice in DICE_ORDER do
					if can_use_item(dice, data, use_now) then
						use_item(dice, data, use_now)
						break
					end
				end
			end
		end
	end

	field, stacks, left = pick_boosted_field(workspace:GetServerTimeNow())
	if not field or stacks < min_boost then
		return true
	end

	if field ~= State.FieldName then
		Field.Set(field, true, true)
	end

	const console = assert(State.Console)
	console.Status(true, `Farming boosted {field} (x{stacks})`)
	return "farm"
end)

const function refresh()
	next_item_at = 0
	const enabled = StateConfig.autofarm and StateConfig.boosters_enabled
	Manager.Cancel("boosters", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("boosters_enabled", refresh)
Config.OnChange("boosters_fields_bl", refresh)
Config.OnChange("boosters_allowed", refresh)
Config.OnChange("autofarm", refresh)
return nil
