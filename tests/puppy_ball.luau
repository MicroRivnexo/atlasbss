-- Simulate default controls clearing movement before the physics step.
local fs, luau = require("@lune/fs"), require("@lune/luau")
local V = require("@lune/roblox").Vector3
local function world(name, x, combo, left)
	local w = { now = 100, dir = V.zero, balls = {}, cfg = {puppy_ball = true} }
	local items = {PuppyBall = w.balls, TaskPrioTokens = {}, Field = {Rose = {Sticker = {}}}}
	local state = {
		Root = {Position = V.zero}, FieldName = "Rose", Context = {},
		Humanoid = {Health = 100, WalkSpeed = 30, Move = function(_, dir) w.dir = dir end},
	}
	local workspace = {
		GetChildren = function() return {} end, GetServerTimeNow = function() return w.now end,
		ChildAdded = {Connect = function(_, fn) w.added = fn return {} end},
		ChildRemoved = {Connect = function(_, fn) w.removed = fn return {} end},
	}
	local mods = {
		["@s/types"] = {}, ["@s/state"] = state, ["@s/core/config"] = {State = w.cfg},
		["@s/listeners/state"] = {Items = items}, ["@s/utils/hit"] = function() return false end,
		["@s/movement/field"] = {Find = function(p) if p.X ~= 0 then return "Rose" end end},
		["@s/remotes"] = {GetBuffTile = function()
			if combo then return {Combo = combo, TimerDur = left, TimerStart = 100} end
		end},
		["@s/services"] = {
			LocalPlayer = {GetNetworkPing = function() return .2 end},
			RunService = {
				Heartbeat = {Wait = function() return coroutine.yield("Heartbeat") end},
				PreSimulation = {Wait = function() return coroutine.yield("PreSimulation") end},
			},
		},
	}
	local function step(thread)
		local ok, phase = coroutine.resume(thread, 1/60)
		assert(ok, phase)
		return phase
	end
	local env = {
		Vector3 = V, workspace = workspace, os = {clock = function() return w.now end},
		task = {spawn = function(fn, arg)
			w.listener = coroutine.create(function() fn(arg) end)
			step(w.listener)
		end},
	}
	local function load(k)
		if mods[k] then return mods[k] end
		local code = fs.readFile("src/" .. k:sub(4) .. ".luau"):gsub("%f[%w_]const%s+", "local ")
		mods[k] = luau.load(code, {debugName = k, environment = env})() or true
		return mods[k]
	end
	env.require = load
	local manager = load("@s/core/manager")
	load("@s/tasks/farm/plane/16b.puppy_ball_focus")
	load("@s/tasks/farm/plane/26b.puppy_ball")
	w.toggle = load("@s/listeners/events/puppy_ball")
	w.toggle()
	w.ball = {Name = name, Position = V.new(x,0,0), Parent = workspace,
		IsA = function(_, k) return k == "BasePart" end, AssemblyLinearVelocity = V.zero}
	w.added(w.ball)
	function w.watch()
		w.now += 1/60
		step(w.listener)
	end
	function w.run(index, blocked)
		local entry = manager.Fallback[index]
		assert(manager.EnabledTasks[entry.Name])
		local thread = coroutine.create(function() return entry.FN(state.Context) end)
		local phase = step(thread)
		for i = 1, 300 do
			if coroutine.status(thread) == "dead" then return state.Root.Position.X, phase end
			w.dir = V.zero
			if phase == "PreSimulation" then phase = step(thread) end
			assert(w.dir.X >= 0, "unexpected reversal")
			if not blocked then state.Root.Position += w.dir * .5 end
			w.watch()
			if phase == "Heartbeat" then phase = step(thread) end
		end
		error("chase never ended")
	end
	return w
end
for _, name in {"TennisBall", "ReindeerBall"} do
	local w = world(name,16)
	local distance, done = w.run(if name == "ReindeerBall" then 1 else 2)
	assert(done and distance >= 16 and distance < 30 and w.dir == V.zero)
	assert(w.balls[w.ball].CooldownUntil > w.now)
end
assert(world("TennisBall",16).run(1) == 0)
assert(world("ReindeerBall",16,10,120).run(1) == 0)
assert(world("ReindeerBall",16,10,89).run(1) >= 16)
assert(world("ReindeerBall",16,9,120).run(1) >= 16)
assert(not world("OtherBall",4).listener)
local w = world("ReindeerBall",0)
w.now += .7
w.ball.Position = V.new(4,0,0)
w.watch()
w.ball.AssemblyLinearVelocity = V.new(-18,0,0)
w.watch()
w.ball.AssemblyLinearVelocity = V.zero
w.watch()
assert(w.balls[w.ball].KickCount == 0)
w.ball.AssemblyLinearVelocity = V.new(18,0,0)
for _ = 1,8 do w.watch() end
assert(w.balls[w.ball].KickCount == 1)
for _, mode in {"off","renamed","moved"} do
	local a = world("TennisBall",0)
	if mode == "off" then a.cfg.puppy_ball = false a.toggle()
	elseif mode == "renamed" then a.ball.Name = "Other"
	else a.ball.Parent = {} end
	a.ball.Position = V.new(3,0,0)
	a.watch()
	assert(not a.balls[a.ball])
end
local stuck = world("TennisBall",16)
local _, done = stuck.run(2,true)
assert(done and not stuck.balls[stuck.ball].Ready and stuck.dir == V.zero)
print("PASS puppy movement, focus, stopping, delayed spawn, cancellation and timeout")
