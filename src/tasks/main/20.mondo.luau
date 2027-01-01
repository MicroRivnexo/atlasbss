const Types = require("@s/types")
const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State
const Items = require("@s/listeners/state").Items

const RunService = require("@s/services").RunService
const GetBuffInfo = require("@s/remotes").GetBuffInfo
const Field = require("@s/movement/field")
const Farm = require("@s/tasks").Farm

const MOUNTAIN_TOP = "Mountain Top Field"

const function get_spawn_seconds_remaining(): number?
	const clock_part = workspace:FindFirstChild("Clock")
	const surface = if clock_part then clock_part:FindFirstChild("SurfaceGui") else nil
	const label = if surface then surface:FindFirstChild("TextLabel") else nil
	if not label or not label:IsA("TextLabel") then
		return nil
	end

	const text = label.Text
	const min_text, sec_text = string.match(text, "(%d+):(%d+)")
	if min_text and sec_text then
		return (tonumber(min_text) or 0) * 60 + (tonumber(sec_text) or 0)
	end

	const only_sec = string.match(text, "%d+")
	return if only_sec then tonumber(only_sec) else nil
end

const function get_mondo_minutes_remaining(mondo: Model): number?
	const head = mondo:FindFirstChild("Head")
	const attach = if head then head:FindFirstChild("GuiAttachment") else nil
	const gui = if attach then attach:FindFirstChild("MonsterGui") else nil
	if not gui then
		return nil
	end

	for _, child in gui:GetChildren() do
		if child.Name ~= "BarRow" then
			continue
		end

		const bar = child:FindFirstChild("Bar")
		const number_label = if bar then bar:FindFirstChild("NumberLabel") else nil
		const fill_bar = if bar then bar:FindFirstChild("FillBar") else nil

		if
			number_label
			and number_label:IsA("TextLabel")
			and string.find(number_label.Text, "Time", 1, true)
			and fill_bar
			and fill_bar:IsA("GuiObject")
		then
			return fill_bar.Size.X.Scale * 15
		end
	end

	return nil
end

const function wait_for_baby_love(): boolean
	if not StateConfig.baby_love or GetBuffInfo("Baby Love") then
		return true
	end

	const console = assert(State.Console)
	console.Status(true, `Waiting for Baby Love in {MOUNTAIN_TOP}`)

	const deadline = os.clock() + 20
	while not Context.Cancelled and not GetBuffInfo("Baby Love") and os.clock() < deadline do
		if StateConfig.baby_love_farm then
			Farm()
		else
			RunService.Heartbeat:Wait()
		end
	end

	return not Context.Cancelled
end

const function collect_loot()
	const console = assert(State.Console)
	console.Status(true, "Collecting Mondo Chick loot")

	const bucket = assert(Items.Field[MOUNTAIN_TOP])
	const options: Types.Context = {
		NoFarm = true,
		LootOnly = true,
		SkipFlower = true,
		IgnorePrioBuff = true,
		IgnoreTokenLink = true,
	}

	const start = os.clock()
	local last_loot: number?

	while not Context.Cancelled and os.clock() - start < 20 and RunService.Heartbeat:Wait() do
		if next(bucket.Sticker) or next(bucket.ItemToken) then
			last_loot = os.clock()
		elseif last_loot and os.clock() - last_loot > 3 then
			break
		end

		Farm(options)
	end
end

Manager.Add("mondo", function()
	if not StateConfig.autofarm or not StateConfig.mondo then
		Manager.EnabledTasks.mondo = nil
		return true
	end

	local mondo = Items.Mondo
	if not mondo then
		if not StateConfig.mondo_prep then
			return true
		end

		const remaining = get_spawn_seconds_remaining()
		if not remaining or remaining > StateConfig.mondo_prep_time then
			return true
		end

		const console = assert(State.Console)
		console.Status(nil, "Preparing to kill Mondo Chick")
		Field.Set(MOUNTAIN_TOP, true)

		const deadline = os.clock() + 60
		while not Items.Mondo and not Context.Cancelled and os.clock() < deadline and RunService.Heartbeat:Wait() do
			Farm()
		end

		if Context.Cancelled then
			return false
		end

		mondo = Items.Mondo
		if not mondo then
			return true
		end
	end

	if StateConfig.mondo_time < 15 then
		const minutes_left = get_mondo_minutes_remaining(mondo)
		if not minutes_left or minutes_left > StateConfig.mondo_time then
			return true
		end
	end

	const console = assert(State.Console)
	console.Status(nil, "Killing Mondo Chick")
	Field.Set(MOUNTAIN_TOP, true)

	if not wait_for_baby_love() then
		return false
	end

	while
		mondo.Parent
		and StateConfig.autofarm
		and StateConfig.mondo
		and not Context.Cancelled
		and RunService.Heartbeat:Wait()
	do
		Farm()
	end

	if Context.Cancelled then
		return false
	end

	if StateConfig.mondo_loot then
		collect_loot()
	end

	return true
end)

const function refresh()
	const enabled = StateConfig.autofarm and StateConfig.mondo
	Manager.Cancel("mondo", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("mondo", refresh)
Config.OnChange("autofarm", refresh)
return nil
