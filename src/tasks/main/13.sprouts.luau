const Types = require("@s/types")
const Manager = require("@s/core/manager")

const StateConfig = require("@s/core/config").State

const State = require("@s/state")
const Context = State.Context

const Items = require("@s/listeners/state").Items
const Sprouts = Items.Sprout

const Services = require("@s/services")
const Lighting = Services.Lighting
const RunService = Services.RunService
const Player = Services.LocalPlayer
const WaitWhile = Services.WaitWhile

const Remotes = require("@s/remotes")
const IsMobReady = Remotes.IsMobReady
const Cache = Remotes.Cache

const Field = require("@s/movement/field")
const FindField = Field.Find
const SetField = Field.Set

const Movement = require("@s/movement")
const Pathfind = require("@s/movement/pathfinding").Pathfind

const Farm = require("@s/tasks").Farm
const Config = require("@s/core/config")

local plant_amount_left = 0
local quota_revision = 0
local reject_retry_at = 0
local reject_retry_profile: string? = nil
local pending_plant: {
	Field: string,
	Beans: number?,
	BeforeCount: number,
	SentAt: number,
	Confirmed: boolean,
	Seen: boolean,
	Quota: number,
	Profile: string,
}? = nil

const function update_amount_label()
	const update = Config.GetUpdateEvent("sprouts_left")
	if update then
		update(`Amount Left: {plant_amount_left}`)
	end
end

Config.OnChange("sprouts_amount", function(value)
	if type(value) == "number" and value >= 0 and value % 1 == 0 then
		quota_revision += 1
		plant_amount_left = value
		update_amount_label()

		if value > 0 and StateConfig.sprouts_plant then
			Manager.EnabledTasks.sprouts = true
		end
	end
end)

const function get_sprout_amount()
	local amount = 0
	for _ in Sprouts do
		amount += 1
	end
	return amount
end

const function sprout_in_field(field: string): boolean
	for _, data in Sprouts do
		if data.Field == field then
			return true
		end
	end
	return false
end

const function get_field_sprout_amount(field: string): number
	local amount = 0
	for _, data in Sprouts do
		if data.Field == field then
			amount += 1
		end
	end
	return amount
end

const function has_pending_plant(): boolean
	const pending = pending_plant
	if not pending then return false end

	-- The instance can disappear before the inventory update arrives.
	-- Require sprout count above the pre-send snapshot so pre-existing sprouts cannot confirm a pending request.
	-- Note: BSS provides no server plant ID, so a simultaneous foreign sprout + unrelated bean drop remains indistinguishable.
	pending.Seen = pending.Seen or get_field_sprout_amount(pending.Field) > pending.BeforeCount
	const data = Cache()
	const eggs = data and data.Eggs
	const after = eggs and eggs.MagicBean
	if pending.Beans and type(after) == "number" and after < pending.Beans then
		pending.Confirmed = true
	end
	if not pending.Seen or not pending.Confirmed then return true end

	pending_plant = nil
	if pending.Quota == quota_revision and pending.Profile == State.ActiveConfig then
		plant_amount_left = math.max(plant_amount_left - 1, 0)
		update_amount_label()
	end
	return false
end

const function request_plant(field: string, beans: number, timeout: number): boolean
	if reject_retry_profile == State.ActiveConfig and os.clock() < reject_retry_at then
		return false
	end
	const data = Cache()
	const eggs = data and data.Eggs
	if has_pending_plant() or plant_amount_left <= 0 or sprout_in_field(field) or not State.Active
		or Context.Cancelled or State.Humanoid.Health <= 0 or not StateConfig.autofarm
		or not StateConfig.sprouts_plant or StateConfig.field ~= field or FindField(State.Root.Position) ~= field
		or beans <= 0 or type(eggs) ~= "table" or eggs.MagicBean ~= beans then
		return false
	end
	const before_count = get_field_sprout_amount(field)
	const pending = {
		Field = field,
		Beans = beans,
		BeforeCount = before_count,
		SentAt = os.clock(),
		Seen = false,
		Confirmed = false,
		Quota = quota_revision,
		Profile = State.ActiveConfig,
	}
	pending_plant = pending
	const ok, result = pcall(Remotes.Event.PlayerActivesCommand, { Name = "Magic Bean" })
	if ok and result == false then
		-- Confirmed explicit rejection: clear lock with backoff to prevent spam or permanent deadlock.
		pending_plant = nil
		reject_retry_at = os.clock() + 15
		reject_retry_profile = State.ActiveConfig
		const console = assert(State.Console)
		console.Warn("[Sprouts] Magic Bean rejected. Retrying after cooldown.")
		return false
	end
	-- Standard RemoteEvent returns nil (void); keep pending_plant locked until both sprout and inventory confirm.
	pending.Confirmed = ok and result == true
	if ok then
		WaitWhile(function()
			return not Context.Cancelled and get_field_sprout_amount(field) <= before_count
		end, timeout)
	end
	if has_pending_plant() then
		const console = assert(State.Console)
		console.Warn("[Sprouts] Magic Bean confirmation pending. Automatic retry blocked.")
		return false
	end
	return not Context.Cancelled and pending.Quota == quota_revision and pending.Profile == State.ActiveConfig
end

const function farm_sprout(instance: Instance, data: Types.Sprout, planted_by_me: boolean?): boolean
	const profile = State.ActiveConfig
	const version = Config.GetVersion("autofarm")
	const plant_version = Config.GetVersion("sprouts_plant")
	SetField(data.Field, true)

	while instance.Parent and StateConfig.autofarm and not Context.Cancelled and RunService.Heartbeat:Wait() do
		Farm()
	end

	if Context.Cancelled then
		return false
	end

	Items.SproutLooting = true
	Context.Priority = 0

	const bucket = assert(Items.Field[data.Field])
	local start = os.clock()
	local last_loot, planted

	const options: Types.Context = {
		NoFarm = true,
		Priority = 0,
	}

	while not Context.Cancelled and StateConfig.autofarm and os.clock() - start < 20 and RunService.Heartbeat:Wait() do
		if State.Humanoid.Health <= 0 then
			const old_char = State.Character
			const deadline = os.clock() + 10
			while not Context.Cancelled and State.Character == old_char and os.clock() < deadline do
				RunService.Heartbeat:Wait()
			end
			if State.Humanoid.Health > 0 and not Context.Cancelled then
				task.wait(1)
			end
			continue
		end

		if not planted_by_me or StateConfig.sprouts_collect then
			const looting = next(bucket.Sticker) ~= nil or next(bucket.ItemToken) ~= nil
			options.SkipFlower = looting

			options.LootOnly = looting
			options.IgnorePrioBuff = looting
			options.IgnoreTokenLink = looting

			if looting then
				last_loot = os.clock()
			elseif last_loot and os.clock() - last_loot > 3 then
				break
			end

			Farm(options)
		end

		if planted then
			for i, data_new in Sprouts do
				if data_new.Field == data.Field then
					Items.SproutLooting = nil
					Items.SproutCurrent = i

					const console = assert(State.Console)
					console.Status(nil, "Farming", data_new.RarityName, "Sprout in", data_new.Field)
					return farm_sprout(i, data_new, true)
				end
			end
		end

		if
			StateConfig.sprouts_plant
			and StateConfig.field == data.Field
			and plant_amount_left > 0
			and (data.Field ~= "Stump Field" or not IsMobReady("StumpSnail"))
			and (data.Field ~= "Coconut Field" or not IsMobReady("CoconutCrab"))
			and (data.Field ~= "Mountain Top Field" or not Items.Mondo)
			and (not StateConfig.sprouts_plant_day and not StateConfig.sprouts_plant_night or StateConfig.sprouts_plant_night and (Lighting.ClockTime >= 19 or Lighting.ClockTime <= 5) or StateConfig.sprouts_plant_day and Lighting.ClockTime < 19 and Lighting.ClockTime > 5)
			and not sprout_in_field(data.Field)
		then
			const cache = Cache()
			const last = cache and cache.PlayerActiveTimes and cache.PlayerActiveTimes["Magic Bean"]
			const amount = cache and cache.Eggs and cache.Eggs.MagicBean

			if
				not Context.Cancelled
				and StateConfig.autofarm
				and StateConfig.field == data.Field
				and FindField(State.Root.Position) == data.Field
				and State.ActiveConfig == profile
				and Config.GetVersion("autofarm") == version
				and Config.GetVersion("sprouts_plant") == plant_version
				and not has_pending_plant()
				and amount
				and amount > 0
				and (not last or workspace:GetServerTimeNow() - last > 5)
			then
				if request_plant(data.Field, amount, 3) then
					const console = assert(State.Console)
					console.Log("Planting sprout in", data.Field)
					start = os.clock()
					last_loot = nil
					planted = true
				end
			end
		end
	end

	Items.SproutLooting = nil
	return true
end

const function plant_sprout(): boolean
	const target_field = StateConfig.field
	const profile = State.ActiveConfig
	const version = Config.GetVersion("autofarm")
	const plant_version = Config.GetVersion("sprouts_plant")
	const quota = quota_revision
	if has_pending_plant() then
		return true
	end

	const data = Cache()
	const eggs = data and data.Eggs
	const magic_beans = eggs and eggs.MagicBean
	const before_count = get_field_sprout_amount(target_field)

	if magic_beans and magic_beans > 0 then
		const console = assert(State.Console)
		console.Status(nil, "Planting sprout in", target_field)
		SetField(target_field)

		if FindField(State.Root.Position) ~= target_field then
			if not Movement.GummyLeave() then
				return false
			end

			if not Pathfind(assert(State.FieldPosition), target_field) then
				return false
			end
		end

		if Context.Cancelled or not StateConfig.autofarm or not StateConfig.sprouts_plant or plant_amount_left <= 0 then
			return false
		end

		const last = data.PlayerActiveTimes["Magic Bean"]
		if last and workspace:GetServerTimeNow() - last < 5 then
			WaitWhile(function()
				return not Context.Cancelled and get_field_sprout_amount(target_field) <= before_count
			end, 5)

			if Context.Cancelled or not StateConfig.autofarm or not StateConfig.sprouts_plant or plant_amount_left <= 0 then
				return false
			end

			if get_field_sprout_amount(target_field) > before_count then
				return true
			end
		end

		if
			Context.Cancelled
			or not StateConfig.autofarm
			or not StateConfig.sprouts_plant
			or plant_amount_left <= 0
			or StateConfig.field ~= target_field
			or FindField(State.Root.Position) ~= target_field
			or State.ActiveConfig ~= profile
			or version ~= Config.GetVersion("autofarm")
			or plant_version ~= Config.GetVersion("sprouts_plant")
			or quota_revision ~= quota
			or has_pending_plant()
		then
			return false
		end

		request_plant(target_field, magic_beans, 5)
		if Context.Cancelled then return false end
	end

	return true
end

const function get_best_sprout(): (Instance?, Types.Sprout?)
	local id
	local nearest, nearestd
	const start_pos = State.Root.Position

	for i, data in Sprouts do
		const field = data.Field
		const rarity = data.Rarity

		if
			(
				field == StateConfig.field
				or StateConfig.sprouts_enabled and not StateConfig.sprouts_rarity_bl[data.RarityName]
			)
			and not (
				field ~= StateConfig.field and StateConfig.sprouts_fields_bl[field]
				or field == "Stump Field" and IsMobReady("StumpSnail")
				or field == "Coconut Field" and IsMobReady("CoconutCrab")
				or field == "Mountain Top Field" and Items.Mondo
			)
		then
			const pos = data.Pos
			const dx = pos.X - start_pos.X
			const dz = pos.Z - start_pos.Z
			const distance = dx * dx + dz * dz

			if
				not nearest
				or not nearestd
				or rarity > nearest.Rarity
				or rarity == nearest.Rarity and distance < nearestd
			then
				id = i
				nearest = data
				nearestd = distance
			end
		end
	end

	return id, nearest
end

Manager.Add("sprouts", function(context)
	-- Always reconcile any pending Magic Bean plant before selecting or farming sprouts
	has_pending_plant()

	if not next(Sprouts) and not (StateConfig.sprouts_plant and plant_amount_left > 0) then
		Manager.EnabledTasks.sprouts = nil
		return true
	end

	local current = Items.SproutCurrent
	local data = if current then Sprouts[current] else nil
	const is_new = data == nil

	if not data then
		current, data = get_best_sprout()
		Items.SproutCurrent = current
	end

	if current and data then
		if is_new then
			require("@s/integrations/webhook").Stats["Total Sprouts"] += 1
			const console = assert(State.Console)
			console.Status(nil, "Farming", data.RarityName, "Sprout in", data.Field)
		end

		return farm_sprout(current, data)
	end

	if
		StateConfig.sprouts_plant
		and plant_amount_left > 0
		and (StateConfig.field ~= "Stump Field" or not IsMobReady("StumpSnail"))
		and (StateConfig.field ~= "Coconut Field" or not IsMobReady("CoconutCrab"))
		and (StateConfig.field ~= "Mountain Top Field" or not Items.Mondo)
		and (
			not StateConfig.sprouts_plant_day and not StateConfig.sprouts_plant_night
			or StateConfig.sprouts_plant_night and (Lighting.ClockTime >= 19 or Lighting.ClockTime <= 5)
			or StateConfig.sprouts_plant_day and Lighting.ClockTime < 19 and Lighting.ClockTime > 5
		)
	then
		return plant_sprout()
	end

	return true
end)
return nil
