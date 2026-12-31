export type AmuletStat = {
	Key: string,
	Label: string,
	Needle: string,
	Group: string,
	Min: number,
	Max: number,
	DefaultMin: number,
	DefaultMax: number,
}

export type AmuletPresetRule = {
	Key: string,
	AnyOf: { string }?, -- require at least one stat key from this group
}

export type AmuletDef = {
	Id: "kb" | "snail" | "ant" | "cog",
	Title: string,
	Presets: { string },
	PresetRules: { [string]: { AmuletPresetRule } },
	Stats: { AmuletStat },
	ByKey: { [string]: AmuletStat },
}

const function stat(
	key: string,
	label: string,
	needle: string,
	group: string,
	min_val: number,
	max_val: number,
	def_min: number,
	def_max: number?
): AmuletStat
	return {
		Key = key,
		Label = label,
		Needle = needle,
		Group = group,
		Min = min_val,
		Max = max_val,
		DefaultMin = def_min,
		DefaultMax = def_max or max_val,
	}
end

const QUALITY_RATIOS: { [string]: number } = {
	Any = 0,
	Good = 0.7,
	Godroll = 0.9,
}

const function Threshold(s: AmuletStat, quality: string): number
	const ratio = QUALITY_RATIOS[quality] or 0.7
	if ratio == 0 then
		return s.Min
	end
	return math.floor(s.Min + (s.Max - s.Min) * ratio + 0.5)
end

const function build_def(
	id: "kb" | "snail" | "ant" | "cog",
	title: string,
	presets: { string },
	preset_rules: { [string]: { AmuletPresetRule } },
	stats: { AmuletStat }
): AmuletDef
	const by_key: { [string]: AmuletStat } = {}
	for _, s in stats do
		by_key[s.Key] = s
	end
	return {
		Id = id,
		Title = title,
		Presets = presets,
		PresetRules = preset_rules,
		Stats = stats,
		ByKey = by_key,
	}
end

const KB_FIELDS = {
	"Any",
	"Mushroom Field",
	"Blue Flower Field",
	"Clover Field",
	"Strawberry Field",
	"Bamboo Field",
}

const KB_ATTACKS = {
	"Any",
	"Bee Attack",
	"Blue Bee Attack",
	"Red Bee Attack",
}

-- Exact stats and ranges verified against the Bee Swarm Simulator Fandom Wiki
const Amulets: { AmuletDef } = {
	build_def(
		"kb",
		"King Beetle Amulet",
		{ "Custom", "Blue Hive", "Red Hive", "White Hive", "Attack" },
		{
			["Blue Hive"] = {
				{ Key = "convert_rate" },
				{ Key = "blue_bee_attack" },
				{ Key = "blue_fields", AnyOf = { "blue_flower", "bamboo" } },
			},
			["Red Hive"] = {
				{ Key = "convert_rate" },
				{ Key = "red_bee_attack" },
				{ Key = "red_fields", AnyOf = { "mushroom", "strawberry" } },
			},
			["White Hive"] = {
				{ Key = "convert_rate" },
				{ Key = "bee_attack" },
				{ Key = "clover" },
			},
			Attack = {
				{ Key = "attack_any", AnyOf = { "bee_attack", "blue_bee_attack", "red_bee_attack" } },
			},
		},
		{
			-- Guaranteed: +25% to +100% Convert Rate
			stat("convert_rate", "Convert Rate %", "convert rate", "Guaranteed", 25, 100, 75),
			-- Select 1: +0 to +1
			stat("bee_attack", "Bee Attack", "bee attack", "Attack", 0, 1, 1),
			stat("blue_bee_attack", "Blue Bee Attack", "blue bee attack", "Attack", 0, 1, 1),
			stat("red_bee_attack", "Red Bee Attack", "red bee attack", "Attack", 0, 1, 1),
			-- Select 2: +20% to +100% Field Pollen
			stat("mushroom", "Mushroom Field", "mushroom field pollen", "Fields", 20, 100, 50),
			stat("blue_flower", "Blue Flower Field", "blue flower field pollen", "Fields", 20, 100, 50),
			stat("clover", "Clover Field", "clover field pollen", "Fields", 20, 100, 50),
			stat("strawberry", "Strawberry Field", "strawberry field pollen", "Fields", 20, 100, 50),
			stat("bamboo", "Bamboo Field", "bamboo field pollen", "Fields", 20, 100, 50),
		}
	),
	build_def(
		"snail",
		"Shell Amulet",
		{ "Custom", "Blue Hive", "Red Hive", "White Hive" },
		{
			["Blue Hive"] = {
				{ Key = "goo" },
				{ Key = "convert_amount" },
				{ Key = "honey_from_tokens" },
			},
			["Red Hive"] = {
				{ Key = "goo" },
				{ Key = "instant_goo_conv" },
				{ Key = "pollen" },
			},
			["White Hive"] = {
				{ Key = "goo" },
				{ Key = "white_pollen" },
				{ Key = "honey_from_tokens" },
			},
		},
		{
			-- Guaranteed
			stat("goo", "Goo %", "goo", "Guaranteed", 1, 20, 10),
			-- Pollen & Conversion
			stat("pollen", "Pollen %", "pollen", "Pollen & Conversion", 1, 15, 10),
			stat("white_pollen", "White Pollen %", "white pollen", "Pollen & Conversion", 1, 50, 30),
			stat("instant_goo_conv", "Instant Goo Conversion %", "instant goo conversion", "Pollen & Conversion", 1, 20, 10),
			stat("convert_amount", "Convert Amount %", "convert amount", "Pollen & Conversion", 1, 100, 50),
			stat("pollen_tools", "Pollen From Tools %", "pollen from tools", "Pollen & Conversion", 1, 25, 15),
			-- Other
			stat("honey_from_tokens", "Honey From Tokens %", "honey from tokens", "Other", 1, 70, 45),
			stat("bond_from_battle", "Bond From Battle %", "bond from battle", "Other", 1, 25, 15),
			stat("defense", "Defense %", "defense", "Other", 1, 10, 5),
			-- Field Pollen
			stat("stump", "Stump Field Pollen %", "stump field pollen", "Fields", 1, 100, 50),
			stat("pineapple", "Pineapple Patch Pollen %", "pineapple patch pollen", "Fields", 1, 100, 50),
			stat("coconut", "Coconut Field Pollen %", "coconut field pollen", "Fields", 1, 100, 50),
		}
	),
	build_def(
		"ant",
		"Ant Amulet",
		{ "Custom", "Blue Hive", "Red Hive", "White Hive", "Attack" },
		{
			["Blue Hive"] = {
				{ Key = "convert_rate" },
				{ Key = "blue_pollen" },
				{ Key = "crit_chance" },
				{ Key = "crit_power" },
			},
			["Red Hive"] = {
				{ Key = "convert_rate" },
				{ Key = "red_pollen" },
				{ Key = "crit_chance" },
				{ Key = "crit_power" },
			},
			["White Hive"] = {
				{ Key = "convert_rate" },
				{ Key = "white_pollen" },
				{ Key = "crit_chance" },
				{ Key = "crit_power" },
			},
			Attack = {
				{ Key = "bee_attack" },
				{ Key = "crit_chance" },
				{ Key = "crit_power" },
			},
		},
		{
			-- Guaranteed on Supreme: up to +90% to +110% Convert Rate
			stat("convert_rate", "Convert Rate %", "convert rate", "Guaranteed", 25, 110, 90),
			-- Color Pollen
			stat("pollen", "Pollen %", "pollen", "Color Pollen", 1, 5, 3),
			stat("blue_pollen", "Blue Pollen %", "blue pollen", "Color Pollen", 1, 30, 20),
			stat("red_pollen", "Red Pollen %", "red pollen", "Color Pollen", 1, 30, 20),
			stat("white_pollen", "White Pollen %", "white pollen", "Color Pollen", 1, 30, 20),
			-- Combat & Utility
			stat("crit_chance", "Critical Chance %", "critical chance", "Combat & Utility", 1, 3, 2),
			stat("crit_power", "Critical Power %", "critical power", "Combat & Utility", 1, 50, 35),
			stat("bee_attack", "Bee Attack", "bee attack", "Combat & Utility", 0, 1, 1),
			stat("movespeed", "Player Movespeed", "player movespeed", "Combat & Utility", 1, 3, 2),
		}
	),
	build_def(
		"cog",
		"Cog Amulet",
		{ "Custom", "Blue Hive", "Red Hive", "White Hive", "Attack" },
		{
			["Blue Hive"] = {
				{ Key = "capacity" },
				{ Key = "blue_pollen" },
				{ Key = "bubble_pollen" },
				{ Key = "convert_rate" },
			},
			["Red Hive"] = {
				{ Key = "capacity" },
				{ Key = "red_pollen" },
				{ Key = "flame_pollen" },
				{ Key = "super_crit_power" },
			},
			["White Hive"] = {
				{ Key = "capacity" },
				{ Key = "white_pollen" },
				{ Key = "mark_ability_pollen" },
				{ Key = "instant_white_conv" },
			},
			Attack = {
				{ Key = "capacity" },
				{ Key = "bee_attack_pct" },
				{ Key = "crit_chance" },
				{ Key = "super_crit_power" },
			},
		},
		{
			-- Guaranteed on Supreme: +200,000 to +250,000 Capacity
			stat("capacity", "Capacity", "capacity", "Guaranteed", 200000, 250000, 200000),
			-- Attack
			stat("bee_attack_pct", "Bee Attack %", "bee attack", "Attack", 1, 15, 10),
			stat("blue_bee_attack", "Blue Bee Attack", "blue bee attack", "Attack", 0, 2, 1),
			stat("red_bee_attack", "Red Bee Attack", "red bee attack", "Attack", 0, 2, 1),
			stat("white_bee_attack", "Colorless Bee Attack", "colorless bee attack", "Attack", 0, 2, 1),
			-- Hive Specialty (unique Cog Amulet rolls)
			stat("bubble_pollen", "Bubble Pollen %", "bubble pollen", "Hive Specialty", 1, 20, 12),
			stat("flame_pollen", "Flame Pollen %", "flame pollen", "Hive Specialty", 1, 20, 12),
			stat("bomb_pollen", "Bomb Pollen %", "bomb pollen", "Hive Specialty", 1, 20, 10),
			-- Pollen & Conversion
			stat("pollen", "Pollen %", "pollen", "Pollen & Conversion", 1, 30, 10),
			stat("blue_pollen", "Blue Pollen %", "blue pollen", "Pollen & Conversion", 1, 60, 20),
			stat("red_pollen", "Red Pollen %", "red pollen", "Pollen & Conversion", 1, 60, 20),
			stat("white_pollen", "White Pollen %", "white pollen", "Pollen & Conversion", 1, 60, 20),
			stat("convert_rate", "Convert Rate %", "convert rate", "Pollen & Conversion", 1, 150, 50),
			stat("instant_conv", "Instant Conversion %", "instant conversion", "Pollen & Conversion", 1, 20, 5),
			stat("instant_blue_conv", "Instant Blue Conversion %", "instant blue conversion", "Pollen & Conversion", 1, 5, 2),
			stat("instant_red_conv", "Instant Red Conversion %", "instant red conversion", "Pollen & Conversion", 1, 5, 2),
			stat("instant_white_conv", "Instant White Conversion %", "instant white conversion", "Pollen & Conversion", 1, 5, 2),
			-- Crit & Ability
			stat("crit_chance", "Critical Chance %", "critical chance", "Crit & Ability", 1, 10, 2),
			stat("crit_power", "Critical Power %", "critical power", "Crit & Ability", 1, 100, 30),
			stat("super_crit_power", "Super-Crit Power %", "super-crit power", "Crit & Ability", 1, 25, 15),
			stat("ability_pollen", "Bee Ability Pollen %", "bee ability pollen", "Crit & Ability", 1, 50, 10),
			stat("mark_ability_pollen", "Mark Ability Pollen %", "mark ability pollen", "Crit & Ability", 1, 15, 8),
			stat("event_ability_pollen", "Event Bee Ability Pollen %", "event bee ability pollen", "Crit & Ability", 1, 10, 6),
			stat("ability_rate", "Bee Ability Rate %", "ability rate", "Crit & Ability", 1, 20, 5),
		}
	),
}

const function format_num(n: number): string
	if n >= 1000 then
		const s = tostring(math.floor(n + 0.5))
		return (string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2"))
	end
	return tostring(n)
end

const function format_stat_val(s: AmuletStat, quality: string): string
	const val = Threshold(s, quality)
	const suffix = if string.find(s.Label, "%", 1, true) or s.Group == "Fields" then "%" else ""
	return `{format_num(val)}{suffix}`
end

const function FormatPreset(def: AmuletDef, preset: string, quality: string): string
	if preset == "Custom" then
		return "Mode: Custom — edit slots/stats below (wiki ranges shown in [min-max])."
	end

	const rules = def.PresetRules[preset]
	if not rules then
		return ""
	end

	const lines: { string } = { `Required for {preset} ({quality}):` }
	for _, rule in rules do
		if rule.AnyOf then
			const names: { string } = {}
			local sample: AmuletStat? = nil
			for _, key in rule.AnyOf do
				const s = def.ByKey[key]
				if s then
					sample = sample or s
					table.insert(names, s.Label)
				end
			end
			if sample then
				const suffix = if string.find(sample.Label, "%", 1, true) or sample.Group == "Fields" then "%" else ""
				table.insert(
					lines,
					`• Any of {table.concat(names, " / ")}: >= {format_stat_val(sample, quality)} (wiki: {format_num(sample.Min)}-{format_num(sample.Max)}{suffix})`
				)
			end
		else
			const s = def.ByKey[rule.Key]
			if s then
				const suffix = if string.find(s.Label, "%", 1, true) or s.Group == "Fields" then "%" else ""
				table.insert(
					lines,
					`• {s.Label}: >= {format_stat_val(s, quality)} (wiki: {format_num(s.Min)}-{format_num(s.Max)}{suffix})`
				)
			end
		end
	end

	return table.concat(lines, "\n")
end

return {
	List = Amulets,
	Threshold = Threshold,
	FormatPreset = FormatPreset,
	KBFields = KB_FIELDS,
	KBAttacks = KB_ATTACKS,
}
