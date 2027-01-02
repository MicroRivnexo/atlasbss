const Types = require("@s/types")
const State = require("@s/state")
const StateConfig = require("@s/core/config").Values

const Remotes = require("@s/remotes")
const GetBuffInfo = Remotes.GetBuffInfo

export type Material =
	"Gumdrops"
	| "Stinger"
	| "Enzymes"
	| "Glue"
	| "Oil"
	| "Snowflake"
	| "Blue Extract"
	| "Red Extract"
	| "Jelly Beans"
	| "Cloud Vial"
	| "Tropical Drink"
	| "Purple Potion"
	| "Super Smoothie"

type MaterialData = {
	Name: Material,
	DefaultInterval: number, --minutes
	Seconds: number?, --seconds interval
}

const List: { MaterialData } = {
	{ Name = "Gumdrops", DefaultInterval = 2, Seconds = 2 },
	{ Name = "Stinger", DefaultInterval = 30, Seconds = 10 },
	{ Name = "Enzymes", DefaultInterval = 10 },
	{ Name = "Glue", DefaultInterval = 10 },
	{ Name = "Oil", DefaultInterval = 10 },
	{ Name = "Snowflake", DefaultInterval = 3, Seconds = 3 },
	{ Name = "Blue Extract", DefaultInterval = 10 },
	{ Name = "Red Extract", DefaultInterval = 10 },
	{ Name = "Jelly Beans", DefaultInterval = 1 },
	{ Name = "Cloud Vial", DefaultInterval = 3 },
	{ Name = "Tropical Drink", DefaultInterval = 10 },
	{ Name = "Purple Potion", DefaultInterval = 15 },
	{ Name = "Super Smoothie", DefaultInterval = 20 },
}

const function EggType(name: Material): string
	return (string.gsub(name, " ", ""))
end

const function ConfigPrefix(name: Material): string
	return "materials_" .. string.lower(EggType(name))
end

const materials = {}
for i, material in List do
	const prefix = ConfigPrefix(material.Name)

	materials[i] = {
		Name = material.Name,
		EggType = EggType(material.Name),
		Seconds = if material.Seconds then 1 else 60,
		DefaultInterval = material.DefaultInterval,

		Enabled = prefix,
		Interval = prefix .. "_interval",
		UseAfterInterval = prefix .. "_after_interval",

		StarSaw = prefix .. "_star_saw",
		Pop = prefix .. "_pop",
		Scorch = prefix .. "_scorch",
		Gummy = prefix .. "_gummy",
	}
end

const OVERRIDDEN_BY: { [string]: { string }? } = {
	["Red Extract"] = { "Purple Potion", "Super Smoothie" },
	["Blue Extract"] = { "Purple Potion", "Super Smoothie" },
	Glue = { "Purple Potion", "Super Smoothie" },
	Oil = { "Super Smoothie" },
	Enzymes = { "Super Smoothie" },
	["Tropical Drink"] = { "Super Smoothie" },
	["Purple Potion"] = { "Super Smoothie" },
}

const function is_buff_active(name: string, now: number): boolean
	const tile = if Remotes.GetBuffTile then Remotes.GetBuffTile(name) else nil
	if tile ~= nil then
		const start = tile.TimerStart
		const dur = tile.TimerDur
		if
			type(start) == "number"
			and start == start
			and type(dur) == "number"
			and dur == dur
			and dur > 0
			and now >= start
		then
			return now - start < dur
		end
		return true
	end
	return GetBuffInfo(name) ~= nil
end

const SKIP_SELF_BUFF_ON_INTERVAL: { [Material]: boolean? } = {
	Gumdrops = true,
	Stinger = true,
	["Jelly Beans"] = true,
}

const STAR_SAW_DURATION = 30
const STAR_SAW_REFRESH_AT = 2.5
const STAR_SAW_CHAIN_COOLDOWN = 1.5
const COOL_BREEZE_FULL_THRESHOLD = 890
const SNOWFLAKE_COOLDOWN = 3

const function is_cool_breeze_full(now: number): boolean
	const tile = if Remotes.GetBuffTile then Remotes.GetBuffTile("Cool Breeze") else nil
	if tile == nil then
		return false
	end
	const start = tile.TimerStart
	const dur = tile.TimerDur
	if
		type(start) == "number"
		and start == start
		and type(dur) == "number"
		and dur == dur
		and dur > 0
		and now >= start
	then
		return dur - (now - start) >= COOL_BREEZE_FULL_THRESHOLD
	end
	return false
end

const function is_hive_hub(): boolean
	const rf = game:GetService("ReplicatedFirst")
	const mod = rf:FindFirstChild("PlaceInfo")
	if not mod then
		return false
	end
	const ok, info = pcall(require, mod)
	return ok and type(info) == "table" and info.IsHiveHub == true
end

const function is_buff_overridden(name: Material, now: number): boolean
	const overrides = OVERRIDDEN_BY[name]
	if not overrides then
		return false
	end
	for _, strong in overrides do
		if is_buff_active(strong, now) then
			return true
		end
	end
	return false
end

const function has_item_buff(name: Material, now: number): boolean
	if name == "Cloud Vial" then
		return is_buff_active("Cloud Boost", now) or is_buff_active("Cloud Boost+", now)
	elseif name == "Snowflake" then
		return is_cool_breeze_full(now)
	end

	return is_buff_active(name, now) or is_buff_overridden(name, now)
end

type Options = {
	Skip: boolean?,
	Gumdrops: boolean?,
	Stingers: boolean?,
	Enzymes: boolean?,
	Oil: boolean?,
	StarSaw: boolean?,
}

const function Run(
	_context: Types.Context?,
	options: Options?,
	cache: Types.ClientStatCache?,
	digital: boolean?
): boolean
	const data = cache or Remotes.Cache()
	if type(data) ~= "table" or type(data.Eggs) ~= "table" or type(data.PlayerActiveTimes) ~= "table" then
		return false
	end
	const times = data.PlayerActiveTimes

	const use_config = StateConfig.materials and not (options and options.Skip)
	const has_star_saw = data.Abilities and data.Abilities["Star Saw"] ~= nil

	const now = workspace:GetServerTimeNow()
	local pop: boolean?, scorch: boolean?, gummy: boolean?

	for _, material in materials do
		if (data.Eggs[material.EggType] or 0) <= 0 then
			continue
		end

		const name = material.Name
		if name == "Snowflake" and (Remotes.IsBeesmas == false or is_hive_hub()) then
			continue
		end
		const last = times[name]

		const elapsed = if last then now - last else math.huge
		local use = false

		if name == "Gumdrops" and elapsed > 2.5 then
			use = (options and options.Gumdrops) or is_buff_active("Unlimited Gumdrops", now)
		elseif name == "Stinger" and options then
			use = (options.Stingers and elapsed > 29) or (options.StarSaw and has_star_saw and elapsed > 10)
		elseif name == "Enzymes" and options then
			use = options.Enzymes and elapsed > 600 and not is_buff_overridden(name, now)
		elseif name == "Oil" and options then
			use = options.Oil and elapsed > 600 and not is_buff_overridden(name, now)
		end

		if not use and use_config and StateConfig[material.Enabled] then
			const saved = StateConfig[material.Interval]
			const interval = if type(saved) == "number" then saved else material.DefaultInterval

			const min_cooldown = if name == "Snowflake" then SNOWFLAKE_COOLDOWN else 0
			const interval_seconds = math.max(interval * material.Seconds, min_cooldown)
			use = if StateConfig[material.UseAfterInterval]
				then elapsed >= interval_seconds
					and (if SKIP_SELF_BUFF_ON_INTERVAL[name] then true else not has_item_buff(name, now))
				else nil

			-- stylua: ignore
			const star_saw = name == "Stinger" and has_star_saw
				and StateConfig[material.StarSaw] == true

			const when_pop = StateConfig[material.Pop] == true
			const when_scorch = StateConfig[material.Scorch] == true
			const when_gummy = StateConfig[material.Gummy] == true

			if
				not use
				and elapsed >= (if star_saw then STAR_SAW_CHAIN_COOLDOWN else interval_seconds)
				and (star_saw or when_pop or when_scorch or when_gummy)
			then
				if pop == nil then
					pop = is_buff_active("Pop Star Aura", now)
					scorch = is_buff_active("Scorching Star Aura", now)
					gummy = is_buff_active("Gummy Star Aura", now)
				end

				if star_saw then
					const clock_now = os.clock()
					const saw_left = if State.StarSawActiveUntil then State.StarSawActiveUntil - clock_now else 0
					use = (pop or scorch or gummy) and saw_left <= STAR_SAW_REFRESH_AT
				elseif (when_pop and pop) or (when_scorch and scorch) or (when_gummy and gummy) then
					use = not has_item_buff(name, now)
				end
			end
		end

		if use then
			if
				State.Active == false
				or StateConfig.autofarm == false
				or (_context and (_context.Cancelled or _context.Cancelled2))
			then
				return false
			end
			const console = assert(State.Console)
			console.Log("Using material:", name)

			Remotes.Event.PlayerActivesCommand({ Name = name })
			times[name] = now
			if name == "Stinger" and has_star_saw then
				const count = ((State.StarSawStingerCount or 0) + 1) % 3
				State.StarSawStingerCount = count
				if count == 0 then
					State.StarSawActiveUntil = os.clock() + STAR_SAW_DURATION
				end
			end
		end
	end

	return true
end

return {
	List = List,
	EggType = EggType,
	ConfigPrefix = ConfigPrefix,
	Run = Run,
}
