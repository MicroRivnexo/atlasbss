-- lune run tests/quest_routing
local fs, luau = require("@lune/fs"), require("@lune/luau")
local V = require("@lune/roblox").Vector3
local function world()
	local w = { now = 5, profile = 0, calls = 0, moves = {}, phase = "Start", dialog = {}, tasks = {}, changes = {} }
	local cfg = { autofarm = true, quest_claim = { Bear = true }, toys_enabled = true, quest_enabled = true,
		quest_toys = true, quest_memory_match = true, wealth_clock = true, memorymatch_basic = true, honeystorm = true }
	local state = { Bees = 40, Context = {}, Character = {}, Root = { Position = V.zero }, Console = { Status = function() end, Error = function() end } }
	local function node(t)
		t.FindFirstChild = function(self, key) return self[key] end
		return t
	end
	local function toy(x)
		return node({ Platform = { Position = V.new(x,0,0), IsA = function() return true end },
			Cooldown = { Value = 60, IsA = function() return true end } })
	end
	local toys = node({ ["Wealth Clock"] = toy(1), ["Memory Match"] = toy(5), Honeystorm = toy(8) })
	local npc = { Model = toy(2), Name = "Bear", Events = { { Type = "Single Quest", Quest = "First" } } }
	local q = { State = { Priority = {} }, Refresh = function() end }
	local remotes = {
		Cache = function() return { ToyTimes = {} } end, NPCData = { Bear = npc },
		GetNextEventPhase = function() return w.index or 1, w.phase end, ResolveOverrideEvent = function() return w.override, "Start" end,
		QuestData = { First = { DisplayName = "Shared" }, Second = { DisplayName = "Shared" } },
		Button = function(_, check) if check then return "Ready", "Green" end w.calls += 1 w.dialog.Visible = true end,
	}
	local mods = {
		["@s/types"] = {}, ["@s/state"] = state, ["@s/services"] = { LocalPlayer = {}, WaitWhile = function() end, RunService = {} },
		["@s/core/manager"] = { Add = function(k, fn) w.tasks[k] = fn end, Cancel = function() end },
		["@s/core/config"] = { State = cfg, Values = cfg, OnChange = function(k,f) w.changes[k] = f end,
			OnProfileChange = function(f)
				local previous = w.profileChanged
				w.profileChanged = function() if previous then previous() end f() end
			end, GetProfileVersion = function() return w.profile end },
		["@s/tasks/main/2.menus"] = { Dialog = w.dialog }, ["@s/remotes"] = remotes,
		["@s/movement"] = { Move = function(_, name)
			table.insert(w.moves, name)
			if w.move then w.move() end
			return not w.fail
		end },
		["@s/movement/pathfinding"] = {}, ["@s/movement/shops"] = { GummyBearShop = V.new(900,0,0) },
		["@s/features/toys"] = { GetCooldown = function(name) return if name == w.busy then 30 else 0 end,
			DoToy = function(name) table.insert(w.moves,name) return true end },
		["@s/features/quests"] = q, ["@s/features/wind_shrine"] = {}, ["@s/features/gingerbread_house"] = {},
		["@s/listeners/state"] = { Items = {} }, ["@s/movement/field"] = {}, ["@s/tasks"] = {},
	}
	local function load(path)
		local src = fs.readFile("src/" .. path .. ".luau"):gsub("%f[%w_]const%s+", "local ")
		return luau.load(src, { debugName = path, environment = {
			require = function(k) return assert(mods[k],k) end, os = { clock = function() return w.now end },
			task = { wait = function() end }, workspace = { Toys = toys, GetServerTimeNow = function() return 100 end },
		} })()
	end
	load("tasks/main/18.claim_quests")
	load("tasks/main/23.toys")
	w.cfg,w.state,w.npc,w.q = cfg,state,npc,q.State
	w.claim = function() w.tasks.claim_quests(state.Context) end
	w.route = function(rbc) w.tasks.toys(state.Context,rbc) end
	w.actual = function()
		local api = load("features/toys")
		mods["@s/features/toys"].DoToy = api.DoToy
	end
	return w
end

local total, failed = 0,0
local function test(name, fn)
	total += 1
	local ok, err = pcall(fn,world())
	if not ok then failed += 1 print("FAIL", name, err) end
end
test("start", function(w) w.claim() assert(w.calls == 1) end)
test("repeat finish", function(w) w.phase = "Finish" w.npc.Events[1].Type = "Repeat Quest" w.claim() assert(w.calls == 1) end)
test("override only", function(w) w.override = w.npc.Events[1] w.npc.Events = nil w.claim() assert(w.calls == 1) end)
test("false selection", function(w) w.cfg.quest_claim.Bear = false w.claim() assert(#w.moves == 0) end)
test("existing dialogue", function(w) w.dialog.Visible = true w.claim() assert(#w.moves == 0) end)
for name, mutate in {
	cancel = function(w) w.state.Context.Cancelled = true end,
	deselect = function(w) w.cfg.quest_claim.Bear = nil end,
	stop = function(w) w.cfg.autofarm = false end,
	profile = function(w) w.profile += 1 end,
	character = function(w) w.state.Character = {} end,
	dialog = function(w) w.dialog.Visible = true end,
	model = function(w) w.npc.Model = nil end,
	platform = function(w) w.npc.Model.Platform = nil end,
	sameTitle = function(w) w.npc.Events[1].Quest = "Second" end,
	phase = function(w) w.phase = "Finish" end,
} do
	test(name, function(w)
		w.move = function() mutate(w) end
		w.claim() assert(w.calls == 0)
		if name == "phase" then w.now += 2 w.move = nil w.claim() assert(w.calls == 1) end
	end)
end
test("real failure backs off", function(w) w.fail = true w.claim() w.now += 2 w.claim() assert(#w.moves == 1) end)
test("repeat event changed during walk", function(w)
	w.npc.Events = { { Type = "Repeat Quest" }, { Type = "Repeat Quest" } }
	w.move = function() w.index = 2 end
	w.claim() assert(w.calls == 0)
end)
test("new profile clears failure", function(w)
	w.fail = true w.claim() w.fail = false w.profileChanged() w.claim() assert(w.calls == 1)
end)
for name, expected in { toy = "Honeystorm", match = "Memory Match", disabled = "Wealth Clock",
	off = "Wealth Clock", busy = "Wealth Clock", rbc = "Wealth Clock" } do
	test(name, function(w)
		w.q.Priority = { { Type = if name == "match" then "Match" else "Toy", Toy = "Honeystorm" } }
		if name == "disabled" then w.cfg.honeystorm = false end
		if name == "off" then w.cfg.quest_enabled = false end
		if name == "busy" then w.busy = "Honeystorm" end
		w.route(name == "rbc")
		assert(w.moves[1] == expected)
		if name == "rbc" then assert(#w.moves == 1) end
		if name == "disabled" or name == "busy" then assert(not table.find(w.moves, "Honeystorm")) end
	end)
end
test("enabled toys really activate", function(w) w.actual() w.route() assert(w.calls == 3) end)
for _, key in { "toys_enabled", "wealth_clock", "profile", "cancel" } do
	test("stop toy after move " .. key, function(w)
		w.actual()
		w.move = function()
			if key == "profile" then w.profile += 1 elseif key == "cancel" then w.state.Context.Cancelled = true else w.cfg[key] = false end
		end
		w.route() assert(w.calls == 0 and #w.moves == 1)
	end)
end
print("TOTAL", total, "FAIL", failed)
assert(failed == 0)
