-- lune run tests/materials
local fs, luau = require("@lune/fs"), require("@lune/luau")

local function create_world()
	local w = {
		now = 1000,
		isBeesmas = true,
		isHiveHub = false,
		tiles = {} :: { [string]: any },
		used = {} :: { string },
		cache = {
			Eggs = { Snowflake = 10 },
			PlayerActiveTimes = {},
			Abilities = {},
		},
		cfg = {
			autofarm = true,
			materials = true,
			materials_snowflake = true,
			materials_snowflake_interval = 3,
			materials_snowflake_after_interval = true,
			materials_snowflake_pop = false,
			materials_snowflake_scorch = false,
			materials_snowflake_gummy = false,
		},
	}

	local placeInfoMod = { __mockPlaceInfo = true }
	local env: { [string]: any } = {
		os = { clock = function() return w.now end },
		workspace = { GetServerTimeNow = function() return w.now end },
		game = {
			GetService = function(_, name)
				if name == "ReplicatedFirst" then
					return {
						FindFirstChild = function(_, child)
							if child == "PlaceInfo" then
								return placeInfoMod
							end
							return nil
						end,
					}
				end
				return {}
			end,
		},
	}

	local mods: { [string]: any } = {
		["@s/types"] = {},
		["@s/state"] = {
			Active = true,
			Console = { Log = function() end },
		},
		["@s/core/config"] = { Values = w.cfg, State = w.cfg },
		["@s/remotes"] = setmetatable({
			GetBuffInfo = function(name)
				local t = w.tiles[name]
				return if t then t.TimerStart else nil, if t then t.Combo else nil
			end,
			GetBuffTile = function(name)
				return w.tiles[name]
			end,
			Cache = function()
				return w.cache
			end,
			Event = {
				PlayerActivesCommand = function(payload)
					table.insert(w.used, payload.Name)
				end,
			},
		}, {
			__index = function(_, key)
				if key == "IsBeesmas" then
					return w.isBeesmas
				end
				return nil
			end,
		}),
	}

	local function load(k)
		if k == placeInfoMod then
			return { IsHiveHub = w.isHiveHub }
		end
		if mods[k] then
			return mods[k]
		end
		local path = "src/" .. k:sub(4) .. ".luau"
		local src = fs.readFile(path):gsub("%f[%w_]const%s+", "local ")
		mods[k] = luau.load(src, { debugName = k, environment = env })()
		return mods[k]
	end

	env.require = load
	w.Run = load("@s/features/materials").Run
	return w
end

-- 1. Active low Cool Breeze (10s left) must NOT block Snowflake stacking.
do
	local w = create_world()
	w.tiles["Cool Breeze"] = { TimerStart = 995, TimerDur = 15 }
	assert(w.Run(nil, nil, w.cache) == true)
	assert(#w.used == 1 and w.used[1] == "Snowflake", "expected Snowflake to stack with 10s Cool Breeze left")
end

-- 2. Active mid Cool Breeze (300s left) must still stack.
do
	local w = create_world()
	w.tiles["Cool Breeze"] = { TimerStart = 900, TimerDur = 400 }
	w.Run(nil, nil, w.cache)
	assert(#w.used == 1 and w.used[1] == "Snowflake", "expected Snowflake to stack with 300s Cool Breeze left")
end

-- 3. Nearly maxed Cool Breeze (895s left) must pause to avoid wasting Snowflakes.
do
	local w = create_world()
	w.tiles["Cool Breeze"] = { TimerStart = 995, TimerDur = 900 }
	w.Run(nil, nil, w.cache)
	assert(#w.used == 0, "expected Snowflake to pause near 900s Cool Breeze cap")
end

-- 4. Outside Beesmas must skip so Snowflakes don't melt immediately.
do
	local w = create_world()
	w.isBeesmas = false
	w.Run(nil, nil, w.cache)
	assert(#w.used == 0, "expected Snowflake to skip outside Beesmas")
end

-- 5. Inside Hive Hub must skip.
do
	local w = create_world()
	w.isHiveHub = true
	w.Run(nil, nil, w.cache)
	assert(#w.used == 0, "expected Snowflake to skip in Hive Hub")
end

-- 6. Interval < 3s is clamped to BSS's 3s UseCooldown.
do
	local w = create_world()
	w.cfg.materials_snowflake_interval = 1
	w.cache.PlayerActiveTimes.Snowflake = 998
	w.Run(nil, nil, w.cache)
	assert(#w.used == 0, "expected 3s server cooldown clamp")
	w.cache.PlayerActiveTimes.Snowflake = 997
	w.Run(nil, nil, w.cache)
	assert(#w.used == 1 and w.used[1] == "Snowflake", "expected Snowflake ready at 3s elapsed")
end

-- 7. Pop Star trigger stacks when Cool Breeze is below cap.
do
	local w = create_world()
	w.cfg.materials_snowflake_after_interval = false
	w.cfg.materials_snowflake_pop = true
	w.tiles["Pop Star Aura"] = { TimerStart = 995, TimerDur = 45 }
	w.tiles["Cool Breeze"] = { TimerStart = 950, TimerDur = 200 }
	w.Run(nil, nil, w.cache)
	assert(#w.used == 1 and w.used[1] == "Snowflake", "expected Snowflake during Pop Star below cap")
end

print("materials snowflake tests passed")
