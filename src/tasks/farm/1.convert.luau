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
	const bg = if tile then tile.Obj:FindFirstChild("BG") else nil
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

	const snowflake = StateConfig.convert_snowflake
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
		if balloon and should_convert_balloon_with_bag() then
			return prepare_balloon(instant, character, times)
		end

		if StateConfig.convert_honey and not Remotes.GetBuffInfo("Festive Blessing") then
			if instant and can_use_wreath() then
				return "wreath"
			end

			if StateConfig.convert_reset then
				reset()
				if State.Humanoid.Health <= 0 or Context.Cancelled then
					return "restart"
				end
			end

			return "honey"
		end
	end

	return nil
end

local hive: typeof(workspace.Honeycombs.Hive1)?

Manager.Add("convert", function(context, rbc: boolean?)
	hive = Player.Honeycomb.Value or hive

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
	local last_progress = os.clock()
	local previous_balloon: number? = nil
	local net_low_balloon: number? = nil
	local falling = false
	local refill_bounces = 0
	local previous_honey: number? = nil
	local previous_active_hive: any = nil

	while should_convert(nil, true) and RunService.Heartbeat:Wait() do
		if Context.Cancelled or Context.Cancelled2 or not StateConfig.autofarm or State.Humanoid.Health <= 0 then
			return false
		end
		if not rbc and not StateConfig.convert_honey and not StateConfig.convert_balloon then
			return true
		end

		hive = Player.Honeycomb.Value
		if not hive then
			console.Warn("Convert paused: hive lost")
			convert_retry_at = os.clock() + 30
			convert_retry_profile = State.ActiveConfig
			convert_retry_hive = nil
			return true
		end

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
		hive = Player.Honeycomb.Value
		if not hive then
			console.Warn("Convert paused: hive lost")
			convert_retry_at = os.clock() + 30
			convert_retry_profile = State.ActiveConfig
			convert_retry_hive = nil
			return true
		end

		const cur_phase = hive.Phase
		const cur_platform = hive.Platform.Value
		if not should_convert(nil, true) then
			break
		end

		const cur_pollen = Player.CoreStats.Pollen.Value
		const cur_balloon = if StateConfig.convert_balloon then Cache().HiveBalloon else nil
		const cur_balloon_pollen = get_balloon_pollen(cur_balloon)
		const honey_stat = Player.CoreStats.Honey
		const cur_honey = if honey_stat then honey_stat.Value else nil
		const active_hive = if cur_platform and cur_phase.Value ~= "Idle" then hive else nil

		if not arrived then
			arrived = true
			min_bag_pollen = cur_pollen
			previous_balloon = cur_balloon_pollen
			net_low_balloon = cur_balloon_pollen
			falling = false
			refill_bounces = 0
			last_progress = os.clock()
		else
			-- Honey can be credited while replicated bag/balloon pollen is stale or replenished.
			-- Count it only across consecutive active samples at this same hive, not during idle/transit.
			local made_progress = active_hive ~= nil and previous_active_hive == active_hive
				and cur_honey ~= nil and previous_honey ~= nil and cur_honey > previous_honey
			if cur_pollen < min_bag_pollen then
				min_bag_pollen = cur_pollen
				refill_bounces = 0
				made_progress = true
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

		previous_honey = cur_honey
		previous_active_hive = active_hive

		--[[ if webhook.hourstart and webhook.laststatus ~= 2 and (atlas.webhook.graph or atlas.webhook.dashboard) then
			webhook.graph.status_changes[tostring(os.time() - webhook.hourstart)] = 2
			webhook.laststatus = 2
		end ]]

		if StateConfig.convert_balloon and StateConfig.convert_enzymes and Cache().HiveBalloon then
			Materials(context, { Skip = true, Enzymes = true })
		end

		if StateConfig.convert_cool_breeze and not Remotes.GetBuffInfo("Cool Breeze") then
			const cache = Cache()
			const times = cache.PlayerActiveTimes
			const now = workspace:GetServerTimeNow()

			if (cache.Eggs.Snowflake or 0) > 0 and (not times["Snowflake"] or now - times["Snowflake"] > 3) then
				Remotes.Event.PlayerActivesCommand({ Name = "Snowflake" })
				times["Snowflake"] = now
			end
		end

		if Context.Cancelled or Context.Cancelled2 or not StateConfig.autofarm or State.Humanoid.Health <= 0 then
			return false
		end

		if cur_platform and cur_phase.Value == "Idle" then
			Remotes.Button("Hives", nil, Player, cur_platform)

			WaitWhile(function()
				return not Context.Cancelled and not Context.Cancelled2 and cur_phase.Value == "Idle"
			end, 2)

			if not Context.Cancelled and not Context.Cancelled2 and cur_phase.Value == "Idle" then
				console.Error("Failed to press convert button")
			end
		end

		if StateConfig.convert_festive_gift then
			--todo use raycasts to check if can collect token
		end

		WaitWhile(function()
			return not Context.Cancelled and not Context.Cancelled2
		end, 1)
	end

	WaitWhile(function()
		return not Context.Cancelled and not Context.Cancelled2
	end, 5)

	return not Context.Cancelled and not Context.Cancelled2
end, true, { "ComboField", "NoField", "SkipConvert" })

Manager.EnabledTasks.convert = true
return nil
