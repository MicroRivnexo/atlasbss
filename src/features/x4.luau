-- Field Boost decisions only. Times use the server clock. Counters live for
-- the whole script session, including profile changes and manual restarts.
local sources = {
	["Loaded Dice"] = { egg = "LoadedDice", limit = "x4_loaded", max = 100, cooldown = 3 },
	["Smooth Dice"] = { egg = "SmoothDice", limit = "x4_smooth", max = 250, cooldown = 2 },
	["Field Dice"] = { egg = "FieldDice", limit = "x4_normal", max = 500, cooldown = 1 },
	Glitter = { egg = "Glitter", limit = "x4_glitter", max = 25, cooldown = 905 },
}

local machines = {}
for color, fields in {
	Blue = { "Blue Flower Field", "Bamboo Field", "Pine Tree Forest", "Stump Field" },
	Red = { "Mushroom Field", "Strawberry Field", "Rose Field", "Pepper Patch" },
	White = { "Clover Field", "Spider Field", "Dandelion Field", "Sunflower Field", "Pineapple Patch", "Pumpkin Patch", "Cactus Field" },
} do
	for _, field in fields do
		machines[field] = if color == "White" then "Field Booster" else color .. " Field Booster"
	end
end

local function finite(n)
	return type(n) == "number" and n >= 0 and n < math.huge
end

local function read(tile, now)
	if not finite(now) then return nil end
	if not tile then return 0, 0 end
	local start, duration, stacks = tile.TimerStart, tile.TimerDur, tile.Combo
	if not finite(start) or start > now or not finite(duration) or duration <= 0
		or not finite(stacks) or stacks < 1 or stacks > 4 or stacks % 1 ~= 0 then return nil end
	local left = duration - (now - start)
	if left <= 0 then return 0, 0 end
	return stacks, left
end

local function window(cfg)
	local n = cfg.x4_window
	return if finite(n) and n >= 30 and n <= 180 then n else 90
end

local function available(cfg, cache, used, name, now, sourceRetry)
	if type(cache.Eggs) ~= "table" or type(cache.PlayerActiveTimes) ~= "table"
		or type(cfg.x4_sources) ~= "table" then return math.huge end
	local info = sources[name]
	local count = cache.Eggs[info.egg]
	if cfg.x4_sources[name] ~= true or not finite(count) or count < 1 or count % 1 ~= 0 then return math.huge end
	if cfg.x4_no_limit ~= true then
		local limit = cfg[info.limit]
		if not finite(limit) or limit % 1 ~= 0 or limit > info.max or (used[name] or 0) >= limit then return math.huge end
	end
	local retryWait = if sourceRetry and sourceRetry[name] then math.max(0, sourceRetry[name] - now) else 0
	local last = cache.PlayerActiveTimes[name]
	if last == nil then return retryWait end
	if not finite(last) or last > now then return math.huge end
	return math.max(retryWait, last + info.cooldown + 0.5 - now)
end

local function glitterWait(cfg, cache, used, now, glitterUntil, sourceRetry)
	return math.max(available(cfg, cache, used, "Glitter", now, sourceRetry), (glitterUntil or 0) - now)
end

local function canTravel(cfg, cache, used, stacks, left, now, glitterUntil, sourceRetry, loadedStreak)
	if stacks == 0 then return (loadedStreak or 0) == 0 or available(cfg, cache, used, "Loaded Dice", now, sourceRetry) == math.huge end
	-- Leaving the field resets Loaded Dice bias (25% -> 50% -> 75% -> 100%).
	if (loadedStreak or 0) > 0 and stacks < 3 and available(cfg, cache, used, "Loaded Dice", now, sourceRetry) < math.huge then
		return false
	end
	if left < 45 or left > window(cfg) then return false end
	return stacks < 3 or glitterWait(cfg, cache, used, now, glitterUntil, sourceRetry) + 6 >= left
end

local function choose(cfg, cache, used, stacks, left, now, glitterUntil, sourceRetry)
	if type(cache.Eggs) ~= "table" or type(cache.PlayerActiveTimes) ~= "table"
		or type(cfg.x4_sources) ~= "table" then return nil, "Waiting for inventory" end
	local times = cache.PlayerActiveTimes
	local glitter = glitterWait(cfg, cache, used, now, glitterUntil, sourceRetry)
	if stacks == 4 then
		if left > window(cfg) then return nil, "Holding" end
		if glitter == 0 and left <= 15 then return "Glitter" end
		if glitter + 6 < left then return nil, "Saving Glitter" end
	elseif stacks == 3 then
		if glitter == 0 then return "Glitter" end
		if glitter + 6 < left then return nil, "Waiting for Glitter" end
	end

	-- Dice can miss. Do not chase an existing boost with weaker dice
	-- outside the renewal window. Respect manually rolled dice too.
	local minGap = if stacks == 4 and left > 45 then 1.5 else 5
	for name, info in sources do
		local last = times[name]
		if name ~= "Glitter" and last ~= nil and (not finite(last) or now - last < math.max(minGap, info.cooldown + 0.5)) then
			return nil, "Dice cooldown"
		end
	end
	-- On x4 renewal, use Field/Smooth while plenty of time remains, then switch to
	-- Loaded Dice by 45s left so bias (25/50/75/100%) has time to guarantee a hit.
	local order = if stacks == 4 and left > 45 then { "Field Dice", "Smooth Dice", "Loaded Dice" }
		else { "Loaded Dice", "Smooth Dice", "Field Dice" }
	for _, name in order do
		local power = if name == "Loaded Dice" then 3 elseif name == "Smooth Dice" then 2 else 1
		if (power > stacks or left <= window(cfg)) and available(cfg, cache, used, name, now, sourceRetry) == 0 then return name end
	end
	if stacks < 3 and glitter == 0 and (stacks == 0 or left <= 15) then return "Glitter" end
	return nil, "Waiting for renewal or supplies"
end

local function confirmed(pending, cache)
	local times, eggs = cache.PlayerActiveTimes, cache.Eggs
	if type(times) ~= "table" or type(eggs) ~= "table" then return false end
	local last = times[pending.name]
	local count = eggs[sources[pending.name].egg]
	return (finite(last) and last > pending.last and last >= pending.at - 1)
		or (finite(count) and count < pending.count)
end

local function hasSource(cfg, cache, used, now, sourceRetry)
	for name in sources do
		if available(cfg, cache, used, name, now, sourceRetry) < math.huge then
			return true
		end
	end
	return false
end

return {
	Read = read,
	Choose = choose,
	Confirmed = confirmed,
	Sources = sources,
	Machines = machines,
	CanTravel = canTravel,
	GlitterWait = glitterWait,
	HasSource = hasSource,
	Available = available,
}
