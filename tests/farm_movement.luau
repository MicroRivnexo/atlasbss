-- Offline tests. Run from the repository root with lune run tests/farm_movement.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local V = require("@lune/roblox").Vector3

local function fixture()
	local w = { time = 0, calls = 0, frames = 0 }
	local state = {
		Context = {}, Root = { Position = V.zero }, Character = {},
		Humanoid = { Health = 100, Move = function() end },
		FieldName = "Rose Field", FieldPosition = V.zero,
	}
	w.state = state
	local mods = {
		["@s/types"] = {}, ["@s/listeners/state"] = { Items = {} },
		["@s/state"] = state, ["@s/movement/shops"] = {}, ["@s/movement/pathfinding"] = {},
		["@s/tasks/main/2.menus"] = {}, ["@s/features/follow"] = {},
		["@s/core/manager"] = { Add = function(_, fn) w.place = fn end },
		["@s/core/config"] = { State = { follow = "None", autofarm = true } },
		["@s/movement/walk"] = { WaitUntilLanded = function() return w.land() end },
		["@s/remotes"] = {
			Cache = function() return { EquippedSprinkler = "Basic Sprinkler" } end,
			Event = { PlayerActivesCommand = function() w.calls += 1 end },
		},
		["@s/services"] = { RunService = { PreRender = { Wait = function()
			w.frames += 1
			assert(w.frames < 200, "unbounded walk")
			local dt = w.frame(w.frames)
			w.time += dt
			return dt
		end } } },
		["@s/utils/hit"] = function() return false end,
	}
	local env = {
		require = function(name) return assert(mods[name], name) end,
		workspace = {}, RaycastParams = { new = function() return {} end }, Vector3 = V,
		os = { clock = function() return w.time end }, task = { wait = function(dt) w.time += dt end },
	}
	local function loadModule(path)
		local src = fs.readFile("src/" .. path .. ".luau"):gsub("%f[%w_]const%s+", "local ")
		return luau.load(src, { environment = env, debugName = path })()
	end
	mods["@s/movement"] = loadModule("movement/init")
	w.walk = mods["@s/movement"].FarmParticle
	loadModule("tasks/farm/11.sprinklers")
	return w
end

local total, failed = 0, 0
local function test(name, fn)
	total += 1
	local ok, err = pcall(function() fn(fixture()) end)
	if not ok then failed += 1 end
	print(if ok then "PASS" else "FAIL", name, err or "")
end

test("one slow frame does not abandon the target", function(w)
	local target = V.new(15, 0, 0)
	w.frame = function(n)
		if n == 1 then return 0.9 end
		w.state.Root.Position = target
		return 0.02
	end
	assert(w.walk(target, 2))
end)

test("blocked movement still stops promptly", function(w)
	w.frame = function() return 0.05 end
	assert(not w.walk(V.new(15, 0, 0), 2) and w.time < 1.2)
end)

test("arrival after cancellation does not collect", function(w)
	local target = V.new(15, 0, 0)
	local items = { token = true }
	w.frame = function()
		w.state.Root.Position = target
		w.state.Context.Cancelled2 = true
		return 0.05
	end
	assert(not w.walk(target, 2, items, "token", true) and items.token)
end)

test("landing timeout does not send or consume the retry", function(w)
	w.land = function() return false end
	w.place({})
	assert(w.calls == 0)
	w.land = function() return true end
	w.place({})
	w.place({})
	assert(w.calls == 1)
end)

test("character replacement during landing cancels placement", function(w)
	w.land = function() w.state.Character = {} return true end
	w.place({})
	assert(w.calls == 0)
end)

test("root replacement during landing cancels placement", function(w)
	w.land = function() w.state.Root = { Position = V.zero } return true end
	w.place({})
	assert(w.calls == 0)
end)

test("bounce invalidates old target without deleting its replacement", function(w)
	local items = { lob = true }
	w.frame = function() return 0.02 end
	assert(not w.walk(V.new(12, 0, 0), 2, items, "lob", true, false, false, false, function()
		return w.frames < 1
	end))
	assert(items.lob and w.frames == 1)
end)

print("TOTAL", total, "FAIL", failed)
assert(failed == 0)
