export type AmuletStat = {
	Key: string,
	Label: string,
	Needle: string,
	Min: number,
	Max: number,
	DefaultMin: number,
	DefaultMax: number,
}

export type AmuletDef = {
	Id: "kb" | "snail" | "ant" | "cog",
	Title: string,
	Stats: { AmuletStat },
}

const function stat(
	key: string,
	label: string,
	needle: string,
	min_val: number,
	max_val: number,
	def_min: number,
	def_max: number?
): AmuletStat
	return {
		Key = key,
		Label = label,
		Needle = needle,
		Min = min_val,
		Max = max_val,
		DefaultMin = def_min,
		DefaultMax = def_max or max_val,
	}
end

-- Exact stats and ranges verified against the Bee Swarm Simulator Fandom Wiki
const Amulets: { AmuletDef } = {
	{
		Id = "kb",
		Title = "King Beetle Amulet",
		Stats = {
			-- Guaranteed: +25% to +100% Convert Rate
			stat("convert_rate", "Convert Rate %", "convert rate", 25, 100, 75),
			-- Select 1: +0 to +1
			stat("bee_attack", "Bee Attack", "bee attack", 0, 1, 1),
			stat("blue_bee_attack", "Blue Bee Attack", "blue bee attack", 0, 1, 1),
			stat("red_bee_attack", "Red Bee Attack", "red bee attack", 0, 1, 1),
			-- Select 2: +20% to +100% Field Pollen
			stat("mushroom", "Mushroom Field Pollen %", "mushroom field pollen", 20, 100, 50),
			stat("blue_flower", "Blue Flower Field Pollen %", "blue flower field pollen", 20, 100, 50),
			stat("clover", "Clover Field Pollen %", "clover field pollen", 20, 100, 50),
			stat("strawberry", "Strawberry Field Pollen %", "strawberry field pollen", 20, 100, 50),
			stat("bamboo", "Bamboo Field Pollen %", "bamboo field pollen", 20, 100, 50),
		},
	},
	{
		Id = "snail",
		Title = "Shell Amulet",
		Stats = {
			-- Guaranteed
			stat("goo", "Goo %", "goo", 1, 20, 10),
			-- Randomized Supreme Shell Amulet stats
			stat("pollen", "Pollen %", "pollen", 1, 15, 10),
			stat("white_pollen", "White Pollen %", "white pollen", 1, 50, 30),
			stat("instant_goo_conv", "Instant Goo Conversion %", "instant goo conversion", 1, 20, 10),
			stat("honey_from_tokens", "Honey From Tokens %", "honey from tokens", 1, 70, 45),
			stat("bond_from_battle", "Bond From Battle %", "bond from battle", 1, 25, 15),
			stat("defense", "Defense %", "defense", 1, 10, 5),
			stat("pollen_tools", "Pollen From Tools %", "pollen from tools", 1, 25, 15),
			stat("convert_amount", "Convert Amount %", "convert amount", 1, 100, 50),
			stat("stump", "Stump Field Pollen %", "stump field pollen", 1, 100, 50),
			stat("pineapple", "Pineapple Patch Pollen %", "pineapple patch pollen", 1, 100, 50),
			stat("coconut", "Coconut Field Pollen %", "coconut field pollen", 1, 100, 50),
		},
	},
	{
		Id = "ant",
		Title = "Ant Amulet",
		Stats = {
			-- Guaranteed on Supreme: up to +90% to +110% Convert Rate
			stat("convert_rate", "Convert Rate %", "convert rate", 25, 110, 90),
			-- Supreme Ant Amulet pools
			stat("pollen", "Pollen %", "pollen", 1, 5, 3),
			stat("blue_pollen", "Blue Pollen %", "blue pollen", 1, 30, 20),
			stat("red_pollen", "Red Pollen %", "red pollen", 1, 30, 20),
			stat("white_pollen", "White Pollen %", "white pollen", 1, 30, 20),
			stat("movespeed", "Player Movespeed", "player movespeed", 1, 3, 2),
			stat("crit_chance", "Critical Chance %", "critical chance", 1, 3, 2),
			stat("crit_power", "Critical Power %", "critical power", 1, 50, 35),
			stat("bee_attack", "Bee Attack", "bee attack", 0, 1, 1),
		},
	},
	{
		Id = "cog",
		Title = "Cog Amulet",
		Stats = {
			-- Guaranteed on Supreme: +200,000 to +250,000 Capacity
			stat("capacity", "Capacity", "capacity", 200000, 250000, 200000),
			-- Randomized pools (percent + flat)
			stat("bee_attack_pct", "Bee Attack %", "bee attack", 1, 15, 10),
			stat("blue_bee_attack", "Blue Bee Attack", "blue bee attack", 0, 2, 1),
			stat("red_bee_attack", "Red Bee Attack", "red bee attack", 0, 2, 1),
			stat("white_bee_attack", "Colorless Bee Attack", "colorless bee attack", 0, 2, 1),
			stat("pollen", "Pollen %", "pollen", 1, 30, 10),
			stat("blue_pollen", "Blue Pollen %", "blue pollen", 1, 60, 20),
			stat("red_pollen", "Red Pollen %", "red pollen", 1, 60, 20),
			stat("white_pollen", "White Pollen %", "white pollen", 1, 60, 20),
			stat("convert_rate", "Convert Rate %", "convert rate", 1, 150, 50),
			stat("instant_conv", "Instant Conversion %", "instant conversion", 1, 20, 5),
			stat("crit_chance", "Critical Chance %", "critical chance", 1, 10, 2),
			stat("crit_power", "Critical Power %", "critical power", 1, 100, 30),
			stat("ability_pollen", "Bee Ability Pollen %", "bee ability pollen", 1, 50, 10),
			stat("ability_rate", "Bee Ability Rate %", "ability rate", 1, 20, 5),
		},
	},
}

return Amulets
