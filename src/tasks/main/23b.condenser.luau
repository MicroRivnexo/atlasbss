const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State

const Remotes = require("@s/remotes")
const Movement = require("@s/movement")
const Nectars = require("@s/utils/constants/planters/nectars")

const NECTAR_COST = 43200
const USE_COOLDOWN = 5
const MAX_VIALS = 10
const CHECK_INTERVAL = 30

local next_check = 0
local last_use = 0

const function get_nectar_remaining(nectar: string, now: number): number
	const tile = if Remotes.GetBuffTile then Remotes.GetBuffTile(`{nectar} Nectar`) else nil
	if not tile or type(tile.TimerStart) ~= "number" or type(tile.TimerDur) ~= "number" then
		return 0
	end
	return math.max(0, tile.TimerStart + tile.TimerDur - now)
end

const function pick_nectar(data: any, now: number): string?
	const selected = StateConfig.condenser_nectars
	if type(selected) ~= "table" then
		return nil
	end
	const eggs = if type(data) == "table" and type(data.Eggs) == "table" then data.Eggs else nil
	if not eggs then
		return nil
	end

	for _, nectar in Nectars do
		if selected[nectar] ~= true then
			continue
		end
		if (eggs[`{nectar}Vial`] or 0) >= MAX_VIALS then
			continue
		end
		if get_nectar_remaining(nectar, now) >= NECTAR_COST then
			return nectar
		end
	end

	return nil
end

Manager.Add("condenser", function()
	if not StateConfig.autofarm or not StateConfig.condenser then
		Manager.EnabledTasks.condenser = nil
		return true
	end

	if State.Bees < 35 or os.clock() < next_check then
		return true
	end

	const now = workspace:GetServerTimeNow()
	const data = Remotes.Cache()
	const nectar = pick_nectar(data, now)
	if not nectar then
		next_check = os.clock() + CHECK_INTERVAL
		return true
	end

	if os.clock() - last_use < USE_COOLDOWN then
		return true
	end

	const toy = workspace.Toys:FindFirstChild("Nectar Condenser")
	const platform = if toy then toy:FindFirstChild("Platform") else nil
	if not toy or not platform or not platform:IsA("BasePart") then
		next_check = os.clock() + CHECK_INTERVAL
		return true
	end

	const console = assert(State.Console)
	console.Status(nil, `Condensing {nectar} Nectar`)

	if (State.Root.Position - platform.Position).Magnitude > 14 then
		if not Movement.Move(platform.Position, "Nectar Condenser", nil, true) then
			next_check = os.clock() + CHECK_INTERVAL
			return false
		end
	end

	if Context.Cancelled or not StateConfig.autofarm or not StateConfig.condenser then
		return false
	end

	const fresh_nectar = pick_nectar(Remotes.Cache(), workspace:GetServerTimeNow())
	if not fresh_nectar then
		next_check = os.clock() + CHECK_INTERVAL
		return true
	end

	const ok, err = pcall(Remotes.Event.NectarCondenser, fresh_nectar)
	last_use = os.clock()
	next_check = os.clock() + (if ok then USE_COOLDOWN + 2 else CHECK_INTERVAL)
	if ok then
		console.Log(`Condensed 12h of {fresh_nectar} Nectar into a vial`)
	else
		console.Warn(`Failed to condense {fresh_nectar} Nectar:`, tostring(err))
	end

	return not Context.Cancelled
end, nil, { "Passive" })

const function refresh()
	next_check = 0
	const enabled = StateConfig.autofarm and StateConfig.condenser
	Manager.Cancel("condenser", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("condenser", refresh)
Config.OnChange("condenser_nectars", refresh)
Config.OnChange("autofarm", refresh)
return nil
