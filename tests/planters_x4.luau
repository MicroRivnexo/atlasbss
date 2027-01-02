-- Offline scheduler integration. One Heartbeat per tick, real x4 and Nectar tasks.
local fs, luau = require("@lune/fs"), require("@lune/luau")
local V = require("@lune/roblox").Vector3
local now, frames, loop = 10000, 0, nil
local boost = { TimerStart = now, TimerDur = 900, Combo = 4 }
local planter = { Type = "Tacky", ActorID = 7, Pos = V.zero, Active = true, GrowthPercent = 1 }
local cfg = {
	autofarm = true, x4_enabled = true, x4_field = "Rose", x4_sources = {Glitter = true}, x4_glitter = 5,
	planters_enabled = true, planters_method = "Nectar", planters_nectar_allowed_planters = {Tacky = true},
	planters_nectar_comforting = true, planters_nectar_harvest_after_time = true, planters_nectar_time_to_harvest = 2,
}
local state = {
	Active = true, Root = {Position = V.zero}, Character = {}, Humanoid = {Health = 100}, Context = {},
	Console = {Status = function() end, Warn = function() end},
	Notify = function(_, err) error(err) end,
}
local collects, farms, sends, saves = 0, 0, 0, 0
local cancel, reject = false, false
local heartbeat = {Wait = function()
	now += 1.1
	if state.Task1 then return true end
	frames -= 1
	return frames >= 0
end}
local field = {FieldNames = {Rose = true}, Find = function() return "Rose" end}
function field.Set(name)
	state.FieldName, state.FarmingFieldName = name, name
	state.Field = {Position = V.zero, Size = V.new(80,4,80)}
end
local noop = function() end
local yes = function() return true end
local no = function() return false end
local mods = {
	["@s/types"] = {}, ["@s/state"] = state, ["@s/movement/field"] = field,
	["@s/core/tasks"] = {Add = function(_,fn) loop = fn end},
	["@s/core/config"] = {State = cfg, Values = cfg, Defaults = {}, OnChange = noop, OnProfileChange = noop,
		GetProfileVersion = function() return 1 end, GetUpdateEvent = noop},
	["@s/services"] = {RunService = {Heartbeat = heartbeat}, WaitWhile = noop},
	["@s/listeners/state"] = {Items = {Field = {Rose = {Sticker = {}, ItemToken = {}}}}},
	["@s/features/planters"] = {State = {LastFields = {}, QuestFields = {}}, RetryAt = {}, GetNectar = noop,
		SaveState = function() saves += 1 end},
	["@s/features/planters/plant"] = {CanPlant = no},
	["@s/features/planters/quests"] = {Harvest = no, IsForQuests = no, Plant = yes},
	["@s/features/planters/manual"] = {}, ["@s/features/planters/cycles"] = {},
	["@s/features/quests"] = {}, ["@s/features/stickers"] = {}, ["@s/features/toys"] = {},
	["@s/features/field_available"] = yes, ["@s/utils/format"] = {FormatTime = tostring},
	["@s/utils/constants/planters/nectar_fields"] = {}, ["@s/utils/constants/planters/nectar_presets"] = {},
	["@s/utils/constants/planters/nectars"] = {"Comforting"},
	["@s/movement"] = {Move = function() state.Context.Cancelled = cancel return true end},
	["@s/remotes"] = {
		IsPlayerFrozen = no, GetBuffTile = function() return boost end,
		Cache = function() return {Eggs = {Glitter = 3}, PlayerActiveTimes = {}} end,
		GetPlanters = function() return {planter} end,
		PlanterTypes = {Tacky = {DisplayName = "Tacky", MaxGrowth = 14400}},
		Event = {
			PlanterModelCollect = function(id)
				assert(id == 7 and state.Task1.Name == "planters")
				collects += 1
				if reject then return false end
				planter.Active = nil
			end,
			PlayerActivesCommand = function() sends += 1 end,
		},
	},
}
local env = {
	workspace = {GetServerTimeNow = function() return now end}, os = {clock = function() return now end},
	getthreadidentity = noop, setthreadidentity = noop, warn = error,
}
local function load(k)
	if mods[k] then return mods[k] end
	local path = "src/" .. k:sub(4)
	if fs.isDir(path) then path ..= "/init" end
	local code = fs.readFile(path .. ".luau"):gsub("%f[%w_]const%s+", "local ")
	mods[k] = luau.load(code, {debugName = k, environment = env})() or true
	return mods[k]
end
env.require = load
local manager = load("@s/core/manager")
load("@s/tasks").Start()
load("@s/tasks/main/10.x4")
load("@s/tasks/main/17.planters")
local label = load("@s/features/planters/timer")
manager.Add("farmtest", function(ctx)
	if not ctx.LootOnly then farms += 1 end
	return true
end, true)
manager.EnabledTasks.farmtest = true
local function tick()
	frames = 1
	loop()
	assert(not state.Task1)
end
planter.GrowthPercent = 0.49
tick()
assert(collects == 0 and farms == 1 and label(planter):find("left"))
planter.GrowthPercent = 0.5
assert(label(planter):find("Ready"))
tick()
assert(collects == 1 and saves == 1 and farms == 1)
planter.Active, planter.Collected, planter.GrowthPercent = true, nil, 1
cancel = true
tick()
assert(collects == 1 and saves == 1)
cancel, reject = false, true
tick()
assert(collects == 2 and saves == 1 and not planter.Collected)
reject = false
tick()
assert(collects == 2)
now += 61
tick()
assert(collects == 3 and saves == 2)
planter.Active, planter.Collected = true, nil
boost.TimerStart = now - 888
tick()
assert(sends == 1 and collects == 3)
tick()
assert(sends == 1 and collects == 3)
print("PASS x4 planter timing, harvest, cancellation, retry, renewal and pending")
