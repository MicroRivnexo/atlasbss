const Types = require("@s/types")
const Manager = require("@s/core/manager")
const Config = require("@s/core/config")
const StateConfig = Config.State

const Remotes = require("@s/remotes")
const Cache = Remotes.Cache

const Shops = require("@s/movement/shops")
const Materials = require("@s/features/materials").Run
const FindField = require("@s/movement/field").Find
const Equip = require("@s/features/equipment").Equip
const Move = require("@s/movement").Move
const WreathReady = require("@s/tasks/main/25.wreath").Ready

const State = require("@s/state")
const Context = State.Context

const Services = require("@s/services")
const WaitWhile = Services.WaitWhile
const RunService = Services.RunService
const Player = Services.LocalPlayer

local lastfull: number?
local convert_retry_at = 0
local convert_retry_profile: string?
local convert_retry_hive: any = nil
local ticket_converter_retry_at = 0
const festive_skip: { [Instance]: number } = {}
const HIVE_GIFT_IDS: { [string]: boolean } = {
	["1874564120"] = true, -- Festive Gift
	["2652424740"] = true, -- Festive Blessing
	["2652364563"] = true, -- Beesmas Cheer
	["6299503651"] = true, -- Festive Nymph Blessing
}
const TICKET_CONVERTERS = { "Instant Converter", "Instant Converter B", "Instant Converter C" }

const function get_honey_value(cache: any?): number?
	const stats = Player.CoreStats :: any
	const honey_stat = if stats then stats.Honey else nil
	if (type(honey_stat) == "table" or typeof(honey_stat) == "Instance") and type(honey_stat.Value) == "number" then
		return honey_stat.Value
	end
	const c = if cache ~= nil then cache else Cache()
	if type(c) == "table" and type(c.Honey) == "number" then
		return c.Honey
	end
	return nil
end

const function clear_convert_retry()
	convert_retry_at = 0
	convert_retry_profile = nil
	convert_retry_hive = nil
end

Config.OnChange("convert_wait", function()
	lastfull = nil
end)
Config.OnChange("autofarm", clear_convert_retry)
Config.OnChange("convert_honey", clear_convert_retry)
Config.OnChange("convert_balloon", clear_convert_retry)

const function get_balloon_pollen(balloon: any): number?
	if type(balloon) == "table" and type(balloon.Pollen) == "number" then
		return balloon.Pollen
	end
	return nil
end

const function get_bag_percentage(): number
	const pollen = Player.CoreStats.Pollen.Value
	const capacity = Player.CoreStats.Capacity.Value
	if capacity <= 0 then
		lastfull = nil
		return 0
	end
	const percentage = pollen / capacity * 100

	if StateConfig.convert_wait then
		const full_at = math.min(StateConfig.convert_honey_at, 95)

		if not lastfull and percentage >= full_at then
			lastfull = os.clock()
		elseif percentage < full_at then
			lastfull = nil
		end
	else
		lastfull = nil
	end

	return percentage
end

const function reset()
	const old_char = State.Character
	State.Humanoid.Health = 0
	const deadline = os.clock() + 10
	while State.Character == old_char and os.clock() < deadline do
		RunService.Heartbeat:Wait()
	end
	if State.Humanoid.Health > 0 then
		task.wait(0.5)
	end
end

const function whirligig(times: Types.CacheNumberMap): boolean
	const spawn_pos = Player.SpawnPos.Value.Position
	const root = State.Root

	const now = workspace:GetServerTimeNow()
	const last = times["Whirligig"]

	if (not last or now - last > 180) and (spawn_pos - root.Position).Magnitude > 9 then
		Remotes.Event.PlayerActivesCommand({
			Name = "Whirligig",
		})

		const function fn()
			if Context.Cancelled or Context.Cancelled2 then
				return false
			end

			const dx = spawn_pos.X - root.Position.X
			const dz = spawn_pos.Z - root.Position.Z
			const distance = dx * dx + dz * dz
			return distance >= 81
		end

		if not WaitWhile(fn, 4) or Context.Cancelled or Context.Cancelled2 then
			return false
		end
	end

	return true
end

const function should_convert_balloon_with_bag(): boolean
	if not StateConfig.convert_balloon_bag then
		return false
	elseif not StateConfig.convert_balloon_bloat then
		return true
	end

	const tile = Remotes.GetBuffTile("Bubble Bloat")
	const bg = if tile and tile.Obj then tile.Obj:FindFirstChild("BG") else nil
	const bar = if bg then bg:FindFirstChild("Bar") else nil
	return bar ~= nil and bar:IsA("Frame") and bar.Size.Y.Scale > 0.8
end

const function try_field_converter(
	cache: Types.ClientStatCache,
	times: Types.CacheNumberMap,
	bag_percentage: number,
	now: number,
	root: BasePart
): boolean
	const field = State.FieldName
	if not field or Remotes.GetBuffInfo("Festive Blessing") then
		return false
	end

	const eggs = cache.Eggs

	const snowflake = Remotes.IsBeesmas ~= false
		and StateConfig.convert_snowflake
		and bag_percentage >= StateConfig.convert_snowflake_at
		and (eggs.Snowflake or 0) > 0
		and (not times["Snowflake"] or now - times["Snowflake"] > 3)
		and not Remotes.GetBuffInfo("Cool Breeze")

	const coconut = StateConfig.convert_coconut_stand
		and StateConfig.convert_coconut_use
		and bag_percentage >= StateConfig.convert_coconut_use_at
		and (eggs.Coconut or 0) > 0
		and (not times["Coconut"] or now - times["Coconut"] > 10)

	if not (snowflake or coconut) or FindField(root.Position) ~= field then
		return false
	end

	if snowflake then
		Remotes.Event.PlayerActivesCommand({ Name = "Snowflake" })
		times["Snowflake"] = now
		return true
	end

	if coconut then
		Remotes.Event.PlayerActivesCommand({ Name = "Coconut" })
		times["Coconut"] = now
		return true
	end

	return false
end

const function prepare_balloon(instant: boolean?, character: Model, times: Types.CacheNumberMap?): "balloon" | "restart"
	if
		instant
		and StateConfig.convert_honey_mask
		and not character:FindFirstChild("Honey Mask")
		and not Equip("Honey Mask")
	then
		return "restart"
	end

	if instant and StateConfig.convert_reset then
		reset()
		if State.Humanoid.Health <= 0 or Context.Cancelled then
			return "restart"
		end
	elseif instant and StateConfig.convert_instant and StateConfig.convert_allowed_instants.Whirligig then
		whirligig(times or Cache().PlayerActiveTimes)
	end

	return "balloon"
end

const function can_use_wreath(): boolean
	const current = State.Task1
	const prio = Manager.Priorities.wreath
	return current ~= nil and prio ~= nil and current.Priority > prio and not Context.Passive and WreathReady()
end

const function try_ticket_converter(cache: any): boolean
	if
		os.clock() < ticket_converter_retry_at
		or type(cache) ~= "table"
		or type(cache.Eggs) ~= "table"
		or Player.CoreStats.Pollen.Value <= 0
	then
		return false
	end

	const toys = workspace:FindFirstChild("Toys")
	if not toys then
		return false
	end

	const tickets = cache.Eggs.Ticket or 0
	const toy_times = if type(cache.ToyTimes) == "table" then cache.ToyTimes else nil
	const now = workspace:GetServerTimeNow()

	local best_name: string?
	local best_toy: Instance?
	local best_pos: Vector3?
	local best_cost = math.huge

	for _, name in TICKET_CONVERTERS do
		const toy = toys:FindFirstChild(name)
		const platform = if toy then toy:FindFirstChild("Platform") else nil
		const cost_val = if toy then toy:FindFirstChild("CostAmount") else nil
		const cd_val = if toy then toy:FindFirstChild("Cooldown") else nil
		if
			not toy
			or not platform
			or not platform:IsA("BasePart")
			or not cost_val
			or not cost_val:IsA("ValueBase")
		then
			continue
		end

		const cost = tonumber((cost_val :: any).Value)
		if not cost or cost < 0 or cost > tickets then
			continue
		end

		const cd = if cd_val and cd_val:IsA("NumberValue") then cd_val.Value else 0
		const last = if toy_times then toy_times[name] else nil
		if cd > 0 and type(last) == "number" and math.floor(now) - last < cd then
			continue
		end

		const text, color = Remotes.Button("Toys", true, Player, toy)
		if not text or color == "Red" then
			continue
		end

		if cost < best_cost then
			best_name = name
			best_toy = toy
			best_pos = platform.Position
			best_cost = cost
		end
	end

	if not best_name or not best_toy or not best_pos then
		return false
	end

	if State.Console then
		State.Console.Status(true, "Using", best_name)
	end

	if not Move(best_pos, best_name) then
		ticket_converter_retry_at = os.clock() + 15
		return false
	end

	const fresh = Cache()
	const fresh_eggs = if type(fresh) == "table" then fresh.Eggs else nil
	if
		Context.Cancelled
		or Context.Cancelled2
		or State.Active == false
		or not StateConfig.autofarm
		or not StateConfig.convert_instant
		or not StateConfig.convert_allowed_instants["Ticket Converters"]
		or State.Humanoid.Health <= 0
		or Player.CoreStats.Pollen.Value <= 0
		or type(fresh_eggs) ~= "table"
		or (fresh_eggs.Ticket or 0) < best_cost
	then
		return false
	end

	const _, color = Remotes.Button("Toys", true, Player, best_toy)
	if color == "Red" then
		ticket_converter_retry_at = os.clock() + 30
		return false
	end

	const before_pollen = Player.CoreStats.Pollen.Value
	Remotes.Button("Toys", false, Player, best_toy)
	const done = WaitWhile(function()
		if Context.Cancelled or Context.Cancelled2 then
			return false
		end
		const _, c = Remotes.Button("Toys", true, Player, best_toy)
		return c ~= "Red" and Player.CoreStats.Pollen.Value >= before_pollen
	end, 2.5)

	ticket_converter_retry_at = os.clock() + (if done then 10 else 30)
	return done
end

const function try_instant_convert(
	cache: any?,
	times: Types.CacheNumberMap?,
	now: number
): "wreath" | "used" | nil
	const allowed = StateConfig.convert_allowed_instants
	if not StateConfig.convert_instant or type(allowed) ~= "table" or Remotes.GetBuffInfo("Festive Blessing") then
		return nil
	end

	if allowed["Honey Wreath"] and can_use_wreath() then
		return "wreath"
	end

	if allowed["Micro Converter"] then
		const eggs = if type(cache) == "table" then cache.Eggs else nil
		const last_micro = if type(times) == "table" then times["Micro-Converter"] else nil
		if
			type(eggs) == "table"
			and (eggs["Micro-Converter"] or 0) > 0
			and (not last_micro or now - last_micro >= 5)
		then
			if
				Context.Cancelled
				or Context.Cancelled2
				or State.Active == false
				or not StateConfig.autofarm
				or State.Humanoid.Health <= 0
			then
				return nil
			end
			if State.Console then
				State.Console.Log("Using Micro-Converter")
			end
			Remotes.Event.PlayerActivesCommand({ Name = "Micro-Converter" })
			if type(times) == "table" then
				times["Micro-Converter"] = now
			end
			return "used"
		end
	end

	if allowed["Ticket Converters"] and try_ticket_converter(cache) then
		return "used"
	end

	return nil
end

const function get_hive_platform_part(platform: any): BasePart?
	if typeof(platform) == "Instance" then
		const part = platform:FindFirstChild("Platform")
		if part and part:IsA("BasePart") then
			return part
		end
		if platform:IsA("BasePart") then
			return platform
		end
	end
	return nil
end

const function get_hive_offset(platform: any): (number?, number?, BasePart?)
	const part = get_hive_platform_part(platform)
	const root = State.Root
	if not part or not root then
		return nil, nil, part
	end
	const pos = part.Position
	const rpos = root.Position
	const dx = rpos.X - pos.X
	const dz = rpos.Z - pos.Z
	return math.sqrt(dx * dx + dz * dz), rpos.Y - pos.Y, part
end

const function ensure_near_hive(platform: any, hive: any): boolean
	const horiz, dy, part = get_hive_offset(platform)
	if not part or not horiz or not dy then
		return true
	end
	if horiz <= 9.5 and dy >= 0 and dy < 40 then
		return true
	end

	const target = part.Position
	if horiz > 25 or dy >= 40 or dy < -6 then
		return Move(target, "Hive")
	end

	const root = State.Root
	const humanoid = State.Humanoid
	if not root or not humanoid or humanoid.Health <= 0 then
		return false
	end

	local moved = false
	local jumped = false
	const deadline = os.clock() + 1.0
	while
		not Context.Cancelled
		and not Context.Cancelled2
		and StateConfig.autofarm
		and State.Root == root
		and State.Humanoid == humanoid
		and humanoid.Health > 0
		and Player.Honeycomb.Value == hive
		and hive.Platform.Value == platform
		and os.clock() < deadline
	do
		const dx = target.X - root.Position.X
		const dz = target.Z - root.Position.Z
		const dist = math.sqrt(dx * dx + dz * dz)
		const cur_dy = root.Position.Y - target.Y
		if dist <= 5.5 and cur_dy >= 0 and cur_dy < 40 then
			break
		end
		if cur_dy < 0 and not jumped then
			jumped = true
			humanoid.Jump = true
		end
		if dist > 0.5 then
			moved = true
			humanoid:Move(Vector3.new(dx / dist, 0, dz / dist), false)
		else
			humanoid:Move(Vector3.zero, false)
		end
		RunService.Heartbeat:Wait()
	end
	if moved and State.Root == root and State.Humanoid == humanoid and humanoid.Health > 0 then
		humanoid:Move(Vector3.zero, false)
	end
	return true
end

const function try_collect_festive_gift(): boolean
	const collectibles = workspace:FindFirstChild("Collectibles")
	if not collectibles then
		return false
	end

	const spawn_pos = Player.SpawnPos.Value.Position
	const now = os.clock()
	for inst, expiry in festive_skip do
		if now >= expiry or not inst.Parent then
			festive_skip[inst] = nil
		end
	end
	local best: BasePart?
	local best_dist = math.huge

	for _, item in collectibles:GetChildren() do
		if not item:IsA("BasePart") or item.Transparency >= 0.7 then
			continue
		end
		const skip_until = festive_skip[item]
		if skip_until and now < skip_until then
			continue
		end
		const delta = item.Position - spawn_pos
		if math.abs(delta.Y) > 8 then
			continue
		end
		const horiz_sq = delta.X * delta.X + delta.Z * delta.Z
		if horiz_sq > 40 * 40 or horiz_sq >= best_dist then
			continue
		end

		local decal = if item.FindFirstChildOfClass then item:FindFirstChildOfClass("Decal") else nil
		if decal then
			if type(decal.Texture) == "string" then
				const tex_id = string.match(decal.Texture, "%d+")
				if tex_id and HIVE_GIFT_IDS[tex_id] then
					best = item
					best_dist = horiz_sq
				end
			end
		elseif not item.FindFirstChildOfClass then
			for _, child in item:GetChildren() do
				if child:IsA("Decal") and type(child.Texture) == "string" then
					const tex_id = string.match(child.Texture, "%d+")
					if tex_id and HIVE_GIFT_IDS[tex_id] then
						best = item
						best_dist = horiz_sq
						break
					end
				end
			end
		end
	end

	if not best then
		return false
	end

	festive_skip[best] = now + 2
	if not Move(best.Position, "Festive Gift") then
		return false
	end

	-- Move() succeeds within 9 studs, while token pickup requires < 5 studs.
	const root = State.Root
	const humanoid = State.Humanoid
	if root and humanoid and humanoid.Health > 0 then
		local moved = false
		const deadline = os.clock() + 0.6
		while
			best.Parent
			and best.Transparency < 0.7
			and not Context.Cancelled
			and not Context.Cancelled2
			and StateConfig.autofarm
			and humanoid.Health > 0
			and os.clock() < deadline
		do
			const dx = best.Position.X - root.Position.X
			const dz = best.Position.Z - root.Position.Z
			const dist = math.sqrt(dx * dx + dz * dz)
			if dist < 3.5 then
				break
			end
			moved = true
			humanoid:Move(Vector3.new(dx / dist, 0, dz / dist), false)
			RunService.Heartbeat:Wait()
		end
		if moved and State.Root == root and State.Humanoid == humanoid and humanoid.Health > 0 then
			humanoid:Move(Vector3.zero, false)
		end
	end
	return true
end

const function should_convert(instant: boolean?, converting: boolean?): ("honey" | "balloon" | "wreath" | "restart")?
	if Context.Cancelled or Context.Cancelled2 then
		return nil
	end

	const bag_percentage = get_bag_percentage()
	const cache = if instant then Cache() else nil
	const times = if cache then cache.PlayerActiveTimes else nil
	const now = workspace:GetServerTimeNow()

	if times then
		const micro = times["Micro-Converter"]
		const coconut = times["Coconut"]

		if micro and now - micro < 5 or coconut and now - coconut < 10 then
			return nil
		end
	end

	const character = State.Character
	const root = State.Root

	if cache and times and try_field_converter(cache, times, bag_percentage, now, root) then
		return nil
	end

	if
		instant
		and (
			StateConfig.pop_star and (Remotes.GetBuffInfo("Pop Star Aura") or Remotes.GetBuffInfo("Tidal Surge"))
			or StateConfig.scorching and Remotes.GetBuffInfo("Scorching Star Aura")
			or StateConfig.gummy_star and Remotes.GetBuffInfo("Gummy Star Aura")
			or Remotes.GetBuffInfo("Festive Blessing")
		)
	then
		return nil
	end

	--[[ if instant and config.honey and config.instant and config.instants and
		not boosts.FestiveBlessing and bag_percentage >= config.honeyat and
		(not timers.Materials.coconut or now - timers.Materials.coconut > 10) and
		(not timers.Materials.microconverter or now - timers.Materials.microconverter > 5)
	then
		local instantconvert = instantConvert()
		if instantconvert then return shouldConvert(true)
		elseif instantconvert == "continue" then return end
	end ]]

	if converting and bag_percentage > 0 then
		return "honey"
	end

	const balloon = if StateConfig.convert_balloon then Cache().HiveBalloon else nil

	if converting and balloon and should_convert_balloon_with_bag() then
		return "balloon"
	end

	if balloon then
		const start = Remotes.GetBuffInfo("Balloon Blessing")
		if not start or 3600 - (now - start) <= StateConfig.convert_balloon_at * 60 then
			return prepare_balloon(instant, character, times)
		end
	end

	if StateConfig.convert_wait and (not lastfull or os.clock() - lastfull < StateConfig.convert_wait_time) then
		return nil
	end

	if
		(balloon or StateConfig.convert_honey)
		and bag_percentage >= StateConfig.convert_honey_at
		and (
			not StateConfig.convert_field
			or State.FieldName and FindField(root.Position) == State.FieldName
			or (root.Position - Shops.MasterRoomShop).Magnitude < 20
		)
	then
		if instant then
			const instant_result = try_instant_convert(cache, times, now)
			if instant_result == "wreath" then
				return "wreath"
			elseif instant_result == "used" then
				return nil
			end
		end

		if balloon and should_convert_balloon_with_bag() then
			return prepare_balloon(instant, character, times)
		end

		if StateConfig.convert_honey and not Remotes.GetBuffInfo("Festive Blessing") then
			if StateConfig.convert_reset then
				reset()
				if State.Humanoid.Health <= 0 or Context.Cancelled then
					return "restart"
				end
			elseif instant and StateConfig.convert_instant and StateConfig.convert_allowed_instants.Whirligig then
				whirligig(times or Cache().PlayerActiveTimes)
			end

			return "honey"
		end
	end

	return nil
end

Manager.Add("convert", function(context, rbc: boolean?)
	const hive = Player.Honeycomb.Value

	if
		not rbc
		and convert_retry_at > 0
		and (convert_retry_profile ~= State.ActiveConfig or (hive ~= nil and convert_retry_hive ~= hive))
	then
		clear_convert_retry()
	end

	if not rbc and os.clock() < convert_retry_at then
		return true
	end

	if not hive or (not rbc and not StateConfig.convert_honey and not StateConfig.convert_balloon) then
		return true
	end

	const init_phase = hive.Phase
	const init_platform = hive.Platform.Value
	const profile = State.ActiveConfig
	const profile_version = if Config.GetProfileVersion then Config.GetProfileVersion() else nil
	const function same_profile(): boolean
		return State.ActiveConfig == profile and (profile_version == nil or Config.GetProfileVersion() == profile_version)
	end
	const item = should_convert(true, init_phase.Value ~= "Idle")

	if not item and not rbc then
		return true
	elseif item == "restart" then
		return false
	elseif item == "wreath" and not rbc then
		Manager.EnabledTasks.wreath = true
		return false
	end

	const console = assert(State.Console)
	if not init_platform then
		console.Warn("Convert paused: hive platform missing")
		convert_retry_at = os.clock() + 30
		convert_retry_profile = State.ActiveConfig
		convert_retry_hive = hive
		return true
	end

	console.Status(true, "Converting", if rbc then "honey for rbc" else item)

	local arrived = false
	local min_bag_pollen = Player.CoreStats.Pollen.Value
	local max_honey = get_honey_value()
	local last_progress = os.clock()
	local previous_balloon: number? = nil
	local net_low_balloon: number? = nil
	local falling = false
	local refill_bounces = 0
	local last_hive_press = -math.huge
	local hive_press_failures = 0
	local last_press_log_at = -math.huge
	local last_press_detail: string? = nil

	while RunService.Heartbeat:Wait() do
		if Context.Cancelled or Context.Cancelled2 or not StateConfig.autofarm or State.Humanoid.Health <= 0 then
			return false
		end
		if not rbc and not StateConfig.convert_honey and not StateConfig.convert_balloon then
			return true
		end

		if not Player.Honeycomb.Value then
			console.Warn("Convert paused: hive lost")
			convert_retry_at = os.clock() + 30
			convert_retry_profile = State.ActiveConfig
			convert_retry_hive = nil
			return true
		end

		if not same_profile() then return false end
		if Player.Honeycomb.Value ~= hive or not hive.Platform.Value then return true end
		if not should_convert(nil, true) then break end
		if not rbc and State.X4BreakConvert and State.X4BreakConvert(arrived) then return false end
		if not Move(Player.SpawnPos.Value.Position, "Hive") then
			return false
		end

		if Context.Cancelled or Context.Cancelled2 or not StateConfig.autofarm or State.Humanoid.Health <= 0 then
			return false
		end
		if not rbc and not StateConfig.convert_honey and not StateConfig.convert_balloon then
			return true
		end

		-- Re-read hive, phase, platform, and convert condition AFTER Move (may have changed en route)
		if not same_profile() then return false end
		if not Player.Honeycomb.Value then
			console.Warn("Convert paused: hive lost")
			convert_retry_at = os.clock() + 30
			convert_retry_profile = State.ActiveConfig
			convert_retry_hive = nil
			return true
		end

		if Player.Honeycomb.Value ~= hive then return true end
		const cur_phase = hive.Phase
		const cur_platform = hive.Platform.Value
		if not cur_platform then return true end
		if not should_convert(nil, true) then
			break
		end

		const cur_pollen = Player.CoreStats.Pollen.Value
		const cur_cache = if StateConfig.convert_balloon then Cache() else nil
		const cur_balloon = if cur_cache then cur_cache.HiveBalloon else nil
		const cur_balloon_pollen = get_balloon_pollen(cur_balloon)
		const cur_honey = get_honey_value(cur_cache)

		if not arrived then
			arrived = true
			min_bag_pollen = cur_pollen
			max_honey = cur_honey
			previous_balloon = cur_balloon_pollen
			net_low_balloon = cur_balloon_pollen
			falling = false
			refill_bounces = 0
			last_progress = os.clock()
		else
			local made_progress = false
			if cur_pollen < min_bag_pollen then
				min_bag_pollen = cur_pollen
				refill_bounces = 0
				made_progress = true
			end
			if cur_honey ~= nil then
				if max_honey == nil then
					max_honey = cur_honey
				elseif cur_honey > max_honey then
					max_honey = cur_honey
					if cur_phase.Value ~= "Idle" then
						refill_bounces = 0
						made_progress = true
					end
				end
			end
			if cur_balloon_pollen ~= nil then
				if net_low_balloon == nil then
					-- First observed balloon after arriving with none; anchor without resetting on nil flicker.
					net_low_balloon = cur_balloon_pollen
					previous_balloon = cur_balloon_pollen
					falling = false
				elseif cur_balloon_pollen < net_low_balloon then
					-- Strict net reduction resets refill allowance regardless of cycle pattern.
					net_low_balloon = cur_balloon_pollen
					refill_bounces = 0
					falling = true
					previous_balloon = cur_balloon_pollen
					made_progress = true
				else
					const rose = previous_balloon ~= nil and cur_balloon_pollen > previous_balloon
					const dropping = previous_balloon ~= nil and cur_balloon_pollen < previous_balloon
					if rose then
						refill_bounces += 1
						falling = false
					elseif dropping then
						-- Allow sustained downward drainage after a single refill, not repeated bounces with zero net progress.
						if falling and refill_bounces <= 1 then
							made_progress = true
						end
						falling = true
					end
					previous_balloon = cur_balloon_pollen
				end
			end

			if made_progress then
				last_progress = os.clock()
			elseif os.clock() - last_progress >= 15 then
				console.Warn("Convert paused 30s: no progress at hive")
				convert_retry_at = os.clock() + 30
				convert_retry_profile = State.ActiveConfig
				convert_retry_hive = hive
				return true
			end
		end

		--[[ if webhook.hourstart and webhook.laststatus ~= 2 and (atlas.webhook.graph or atlas.webhook.dashboard) then
			webhook.graph.status_changes[tostring(os.time() - webhook.hourstart)] = 2
			webhook.laststatus = 2
		end ]]

		if StateConfig.convert_balloon and StateConfig.convert_enzymes and Cache().HiveBalloon then
			Materials(context, { Skip = true, Enzymes = true })
		end

		if not same_profile() or Context.Cancelled or Context.Cancelled2 then return false end
		if Player.Honeycomb.Value ~= hive or hive.Platform.Value ~= cur_platform then return true end
		if Remotes.IsBeesmas ~= false and StateConfig.convert_cool_breeze and not Remotes.GetBuffInfo("Cool Breeze") then
			const cache = Cache()
			const times = if type(cache) == "table" then cache.PlayerActiveTimes else nil
			const eggs = if type(cache) == "table" then cache.Eggs else nil
			const now = workspace:GetServerTimeNow()

			if
				type(eggs) == "table"
				and type(times) == "table"
				and (eggs.Snowflake or 0) > 0
				and (not times["Snowflake"] or now - times["Snowflake"] > 3)
			then
				Remotes.Event.PlayerActivesCommand({ Name = "Snowflake" })
				times["Snowflake"] = now
			end
		end

		if Context.Cancelled or Context.Cancelled2 or not StateConfig.autofarm or State.Humanoid.Health <= 0 then
			return false
		end

		if not same_profile() then return false end
		if Player.Honeycomb.Value ~= hive or hive.Platform.Value ~= cur_platform then return true end
		if cur_phase.Value == "Idle" then
			if os.clock() - last_hive_press >= 3.5 then
				if not ensure_near_hive(cur_platform, hive) then
					return false
				end
				if Context.Cancelled or Context.Cancelled2 or not StateConfig.autofarm or State.Humanoid.Health <= 0 then
					return false
				end
				if not same_profile() then return false end
				if Player.Honeycomb.Value ~= hive or hive.Platform.Value ~= cur_platform then return true end

				if cur_phase.Value == "Idle" then
					const text, color, disabled = Remotes.Button("Hives", true, Player, cur_platform)
					const horiz, dy = get_hive_offset(cur_platform)
					const now_clock = os.clock()
					last_hive_press = now_clock

					const function format_press_detail(prefix: string): string
						const dist_str = if horiz then string.format("%.1f", horiz) else "n/a"
						const dy_str = if dy then string.format("%.1f", dy) else "n/a"
						const balloon_str = if cur_balloon_pollen ~= nil then tostring(math.floor(cur_balloon_pollen)) else "n/a"
						return `{prefix} (text={tostring(text)}, color={tostring(color)}, disabled={tostring(disabled)}, dist={dist_str}, dy={dy_str}, pollen={math.floor(cur_pollen)}, balloon={balloon_str})`
					end

					const function log_press_failure(detail: string)
						hive_press_failures += 1
						if detail ~= last_press_detail or now_clock - last_press_log_at >= 10 then
							last_press_detail = detail
							last_press_log_at = now_clock
							console.Error(detail)
						end
					end

					if text ~= "Make Honey" or color == "Red" or disabled == true then
						log_press_failure(format_press_detail("Convert button unavailable"))
					else
						Remotes.Button("Hives", nil, Player, cur_platform)

						WaitWhile(function()
							return not Context.Cancelled and not Context.Cancelled2 and cur_phase.Value == "Idle"
						end, 2)

						if not Context.Cancelled and not Context.Cancelled2 and cur_phase.Value == "Idle" then
							log_press_failure(format_press_detail("Failed to press convert button"))
						else
							hive_press_failures = 0
							last_press_detail = nil
						end
					end
				end
			end
		else
			last_hive_press = -math.huge
			hive_press_failures = 0
			last_press_detail = nil
		end

		local collected_gift = false
		if StateConfig.convert_festive_gift then
			collected_gift = try_collect_festive_gift()
			if collected_gift and hive_press_failures == 0 then
				-- Stepping away for a hive gift stops converting; allow an immediate re-press upon return.
				last_hive_press = -math.huge
			end
		end

		WaitWhile(function()
			return not Context.Cancelled and not Context.Cancelled2
		end, if collected_gift then 0.05 elseif cur_phase.Value == "Idle" and hive_press_failures == 0 then 0.25 else 1)
	end

	WaitWhile(function()
		return not Context.Cancelled and not Context.Cancelled2
	end, 5)

	-- A planter may have ripened during conversion. End this farm pass before
	-- movetofield so the main queue can recheck x4 and planters from the hive.
	const owner = State.Task1
	if not rbc and Manager.EnabledTasks.planters and owner
		and (owner.Name == "x4" or owner.Name == "set_field") then
		return false
	end
	return not Context.Cancelled and not Context.Cancelled2
end, true, { "ComboField", "NoField", "SkipConvert" })

Manager.EnabledTasks.convert = true
return nil
