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

const function pct(key: string, label: string, needle: string, max_val: number, def_min: number): AmuletStat
	return {
		Key = key,
		Label = label,
		Needle = needle,
		Min = 0,
		Max = max_val,
		DefaultMin = def_min,
		DefaultMax = max_val,
	}
end

const function flat(key: string, label: string, needle: string, max_val: number, def_min: number): AmuletStat
	return {
		Key = key,
		Label = label,
		Needle = needle,
		Min = 0,
		Max = max_val,
		DefaultMin = def_min,
		DefaultMax = max_val,
	}
end

const Amulets: { AmuletDef } = {
	{
		Id = "kb",
		Title = "King Beetle Amulet",
		Stats = {
			pct("blue_pollen", "Blue Pollen %", "blue pollen", 150, 50),
			pct("red_pollen", "Red Pollen %", "red pollen", 150, 50),
			pct("pollen", "Pollen %", "pollen", 50, 10),
			pct("convert_rate", "Convert Rate %", "convert rate", 150, 50),
			flat("attack", "Bee Attack", "attack", 5, 1),
			pct("instant_conv", "Instant Conversion %", "instant", 20, 5),
			pct("bamboo", "Bamboo Field Pollen %", "bamboo field", 150, 50),
			pct("clover", "Clover Field Pollen %", "clover field", 150, 50),
			pct("strawberry", "Strawberry Field Pollen %", "strawberry field", 150, 50),
			pct("mushroom", "Mushroom Field Pollen %", "mushroom field", 150, 50),
			pct("blue_flower", "Blue Flower Pollen %", "blue flower", 150, 50),
			pct("sunflower", "Sunflower Field Pollen %", "sunflower field", 150, 50),
			pct("dandelion", "Dandelion Field Pollen %", "dandelion field", 150, 50),
		},
	},
	{
		Id = "snail",
		Title = "Shell Amulet",
		Stats = {
			pct("blue_pollen", "Blue Pollen %", "blue pollen", 100, 15),
			pct("red_pollen", "Red Pollen %", "red pollen", 100, 15),
			pct("white_pollen", "White Pollen %", "white pollen", 100, 15),
			pct("pollen", "Pollen %", "pollen", 50, 10),
			pct("goo", "Goo %", "goo", 50, 10),
			pct("convert_amount", "Convert Amount %", "convert amount", 100, 20),
			pct("pollen_tools", "Pollen From Tools %", "pollen from tools", 100, 20),
			pct("ability_pollen", "Bee Ability Pollen %", "bee ability pollen", 50, 10),
			pct("instant_conv", "Instant Conversion %", "instant", 20, 5),
			pct("stump", "Stump Field Pollen %", "stump field", 100, 20),
			pct("pineapple", "Pineapple Patch Pollen %", "pineapple", 100, 20),
			pct("coconut", "Coconut Field Pollen %", "coconut field", 100, 20),
		},
	},
	{
		Id = "ant",
		Title = "Ant Amulet",
		Stats = {
			pct("blue_pollen", "Blue Pollen %", "blue pollen", 50, 15),
			pct("red_pollen", "Red Pollen %", "red pollen", 50, 15),
			pct("white_pollen", "White Pollen %", "white pollen", 50, 15),
			pct("pollen", "Pollen %", "pollen", 50, 10),
			pct("crit_chance", "Critical Chance %", "critical chance", 10, 2),
			pct("crit_power", "Critical Power %", "critical power", 100, 30),
			pct("convert_rate", "Convert Rate %", "convert rate", 150, 50),
			flat("attack", "Bee Attack", "attack", 5, 1),
			flat("movespeed", "Player Movespeed", "movespeed", 10, 2),
			pct("pollen_tools", "Pollen From Tools %", "pollen from tools", 100, 20),
		},
	},
	{
		Id = "cog",
		Title = "Cog Amulet",
		Stats = {
			pct("blue_pollen", "Blue Pollen %", "blue pollen", 100, 15),
			pct("red_pollen", "Red Pollen %", "red pollen", 100, 15),
			pct("white_pollen", "White Pollen %", "white pollen", 100, 15),
			pct("pollen", "Pollen %", "pollen", 50, 10),
			pct("convert_rate", "Convert Rate %", "convert rate", 150, 50),
			pct("instant_conv", "Instant Conversion %", "instant", 20, 5),
			pct("crit_chance", "Critical Chance %", "critical chance", 10, 2),
			pct("crit_power", "Critical Power %", "critical power", 100, 30),
			pct("ability_pollen", "Bee Ability Pollen %", "bee ability pollen", 50, 10),
			pct("ability_rate", "Bee Ability Rate %", "ability rate", 20, 5),
			flat("attack", "Bee Attack", "attack", 5, 1),
			flat("blue_attack", "Blue Bee Attack", "blue bee attack", 5, 1),
			flat("red_attack", "Red Bee Attack", "red bee attack", 5, 1),
			flat("white_attack", "Colorless Bee Attack", "colorless bee attack", 5, 1),
		},
	},
}

return Amulets
