-- lune run tests/x4
local fs, luau = require("@lune/fs"), require("@lune/luau")
local V = require("@lune/roblox").Vector3
local target = "Pine Tree Forest"
local function world()
	local w = { now = 10000, calls = {}, log = {}, real = target, ready = true, presses = 0 }
	local state = { Active = true, Context = {}, Root = {Position=V.zero}, Character = {}, Humanoid = { Health = 100 } }
	local data = { Eggs = { Glitter=10, LoadedDice=25, SmoothDice=40, FieldDice=100 }, PlayerActiveTimes={}, ToyTimes={} }
	local machine = { Platform = { Position=V.zero, IsA=function() return true end } }
	function machine:FindFirstChild(n) return self[n] end
	local field = {
		FieldNames = {[target]=true, ["Rose Field"]=true, ["Coconut Field"]=true, ["Spider Field"]=true},
		List = function() return {} end,
		Set = function(name)
			state.FieldName, state.FarmingFieldName = name,name
			state.Field = { Position=V.zero,Size=V.new(80,4,80) }
		end,
		Find = function() return w.real end,
	}
	local mods = {
		["@s/types"]={}, ["@s/state"]=state, ["@s/movement/field"]=field,
		["@s/utils/constants/planters/nectars"]={}, ["@s/services"]={ HttpService={} },
		["@s/features/field_available"]=function() return w.ready end,
		["@s/remotes"]={
			Cache=function() if w.cache then w.cache() end return data end,
			GetBuffTile=function(tag) assert(tag==w.cfg.x4_field.." Boost") return w.tile end,
			IsPlayerFrozen=function() return w.frozen end,
			Event={PlayerActivesCommand=function(req)
				table.insert(w.calls,req.Name)
				if w.send then return w.send(req.Name) end
			end},
		},
		["@s/features/toys"]={
			GetCooldown=function() return w.cool or 0 end,
			DoToy=function(name,_,_,guard)
				if w.walk then w.walk() end
				if guard() then w.presses+=1 w.toy=name end
			end,
		},
		["@s/features/stickers"]={
			Stack=function() w.stackCalls=(w.stackCalls or 0)+1 if w.onStack then return w.onStack() end return false end,
			Discard=function() w.discardCalls=(w.discardCalls or 0)+1 if w.onDiscard then return w.onDiscard() end return false end,
		},
	}
	local env = {
		task={delay=function()return {}end,cancel=function()end},
		workspace={GetServerTimeNow=function()return w.now end,
			Toys={FindFirstChild=function()return machine end}},
		warn=function(msg)error(msg)end,
	}
	local function load(k)
		if mods[k] then return mods[k] end
		local path="src/"..k:sub(4)..".luau"
		local src=fs.readFile(path):gsub("%f[%w_]const%s+", "local ")
		mods[k]=luau.load(src,{debugName=k,environment=env})()
		return mods[k]
	end
	env.require=load
	local config=load("@s/core/config")
	local manager=load("@s/core/manager")
	config.GenerateDefaults({load("@s/ui_schema/6.toys")})
	for _,k in {"x4_status","x4_used"} do config.GetEvents(k).Update=function(v)w.log[k]=v end end
	local cfg=config.State
	w.cfg,w.config,w.state,w.data,w.manager,w.x=cfg,config,state,data,manager,load("@s/features/x4")
	w.defaults={field=cfg.x4_field, sources=cfg.x4_sources}
	cfg.autofarm=true cfg.x4_field=target cfg.x4_sources={["Loaded Dice"]=true,Glitter=true}
	load("@s/tasks/main/10.x4")
	function w.start()config.RunAction("x4_start")end
	function w.stop()config.RunAction("x4_stop")end
	function w.tick(dt)
		w.now+=dt or .5
		if manager.EnabledTasks.x4 then return manager.Queue[1].FN(state.Context) end
	end
	function w.boost(n,sec) w.tile={TimerStart=w.now-900+sec,TimerDur=900,Combo=n} end
	function w.begin() w.start() w.tick(1.1) w.tick(3.1) end
	return w
end
local total,failed=0,0
local function test(name,f)
	total+=1
	local ok,err=pcall(function()f(world())end)
	if not ok then failed+=1 print("FAIL",name,err) end
end
test("private defaults off",function(w)
	assert(not w.manager.EnabledTasks.x4 and w.cfg.x4_enabled==false and w.defaults.field=="None" and not next(w.defaults.sources))
	for _,k in {"enabled","field","sources","window","loaded","smooth","normal","glitter"} do
		assert(w.config.IsPrivate("x4_"..k) and not w.config.IsPublicSafe("x4_"..k))
	end
end)
test("choose one field",function(w)w.begin()assert(w.state.FarmingFieldName==target and w.calls[1]=="Loaded Dice")end)
test("empty sources",function(w)w.cfg.x4_sources={} w.begin()assert(not w.manager.EnabledTasks.x4)end)
test("requires autofarm",function(w)w.cfg.autofarm=false w.begin()assert(not w.manager.EnabledTasks.x4)end)
test("invalid field",function(w)w.cfg.x4_field="Ant Field" w.begin()assert(not w.manager.EnabledTasks.x4)end)
test("x4 stable",function(w)w.boost(4,900) w.begin() for _=1,1500 do w.tick() end assert(#w.calls==0)end)
test("x3 to x4",function(w)w.boost(3,700) w.begin()assert(w.calls[1]=="Glitter" and #w.calls==1)end)
test("glitter just before expiry",function(w)w.boost(4,25) w.begin() assert(#w.calls==0) w.tick(7) assert(w.calls[1]=="Glitter")end)
test("glitter cooldown gap",function(w)w.data.PlayerActiveTimes.Glitter=w.now-815 w.boost(4,85) w.begin()assert(w.calls[1]=="Loaded Dice")end)
test("save dice when glitter will be ready",function(w)w.data.PlayerActiveTimes.Glitter=w.now-880 w.boost(4,85) w.begin()assert(#w.calls==0)end)
test("prefer ordinary for renewal",function(w)w.cfg.x4_sources={["Field Dice"]=true,["Loaded Dice"]=true} w.boost(4,80) w.begin()assert(w.calls[1]=="Field Dice")end)
test("urgent loaded",function(w)w.cfg.x4_sources={["Field Dice"]=true,["Loaded Dice"]=true} w.boost(4,18) w.begin()assert(w.calls[1]=="Loaded Dice")end)
test("no refresh too early",function(w)w.cfg.x4_sources={["Field Dice"]=true} w.boost(2,500) w.begin()assert(#w.calls==0)end)
test("stale expired tile",function(w)w.boost(4,-1) w.begin()assert(w.calls[1]=="Loaded Dice")end)
test("no duplicate on nil response",function(w)w.begin()for _=1,35 do w.tick() end assert(#w.calls==1 and w.manager.EnabledTasks.x4)end)
test("timeout backs off without stopping",function(w)w.begin()for _=1,42 do w.tick() end assert(#w.calls==1 and w.manager.EnabledTasks.x4) w.tick(16) assert(#w.calls==2)end)
test("confirmed miss backs off",function(w)
	w.begin()w.data.Eggs.LoadedDice-=1 w.tick() assert(#w.calls==1) w.tick(5)assert(#w.calls==2)
end)
test("timing confirmation",function(w)
	w.begin() w.data.PlayerActiveTimes["Loaded Dice"]=w.now w.boost(3,900) w.tick() w.tick(5)
	assert(#w.calls==2 and w.calls[2]=="Glitter")
	w.data.PlayerActiveTimes.Glitter=w.now w.boost(4,900) w.tick(6)assert(#w.calls==2)
end)
test("limit survives restart and profile",function(w)
	w.cfg.x4_sources={["Loaded Dice"]=true} w.cfg.x4_loaded=1 w.begin() w.data.Eggs.LoadedDice-=1
	w.config.NotifyProfileChange() w.begin() w.tick(25) w.stop()w.begin()assert(#w.calls==1)
end)
test("zero cap",function(w)w.cfg.x4_loaded=0 w.begin()assert(w.calls[1]=="Glitter")end)
test("delayed initial buff",function(w)
	w.start() w.tick(1.1) w.boost(4,700) w.tick(2) assert(#w.calls==0)
end)
test("temporary missing tile after x4",function(w)
	w.boost(4,700) w.begin() w.tile=nil w.tick() w.tick(1) w.boost(4,693) w.tick() assert(#w.calls==0)
end)
test("wait for imminent glitter on x3",function(w)
	w.boost(3,80) w.data.PlayerActiveTimes.Glitter=w.now-900 w.begin()
	assert(#w.calls==0) w.tick(2) assert(w.calls[1]=="Glitter")
end)
test("no waste if x4 server timer just changed",function(w)
	w.boost(4,10) local n=0
	w.cache=function() n+=1 if n==2 then w.boost(4,890) end end
	w.begin() assert(n>=2 and #w.calls==0)
end)
test("resources vanish before dispatch",function(w)
	w.boost(3,100) local n=0
	w.cache=function() n+=1 if n==2 then w.data.Eggs={} end end
	w.begin() assert(n>=2 and #w.calls==0)
end)
test("stop during final cache read",function(w)
	w.boost(3,100) local n=0
	w.cache=function() n+=1 if n==2 then w.stop() end end
	w.begin() assert(n==2 and #w.calls==0)
end)
test("confirmed consumption without Glitter buff cannot drain stack",function(w)
	w.cfg.x4_sources={Glitter=true} w.boost(3,400) w.begin()
	w.data.Eggs.Glitter-=1 w.tick(6) w.tick(10) assert(#w.calls==1)
end)
test("no drift when timer invalid",function(w)
	w.boost(4,800) w.tile.TimerDur=math.huge w.begin()assert(#w.calls==0)
end)
test("white machine",function(w)
	w.cfg.x4_field="Spider Field" w.cfg.x4_sources={["Field Booster"]=true}
	w.real="Spider Field"
	w.begin() assert(w.presses==1 and w.toy=="Field Booster" and #w.calls==0)
end)
test("start cannot reset pending",function(w) w.begin() w.stop() w.begin()w.tick(2)assert(#w.calls==1)end)
test("event error",function(w)w.send=function()error("failed")end w.begin()assert(#w.calls==1 and w.manager.EnabledTasks.x4) w.tick(1) assert(#w.calls==1)end)
test("negative acknowledgement",function(w)w.send=function()return false end w.begin()assert(#w.calls==1 and w.manager.EnabledTasks.x4) w.tick(1) assert(#w.calls==1)end)
test("reenter",function(w)w.send=function()w.tick(1)end w.begin()assert(#w.calls==1)end)
test("no budget for disabled glitter",function(w)w.cfg.x4_sources.Glitter=false w.boost(3,500)w.begin()assert(#w.calls==0)end)
test("change target switches live",function(w)w.start()w.config.Set("x4_field","Rose Field") w.tick(6)assert(w.manager.EnabledTasks.x4 and w.state.FarmingFieldName=="Rose Field")end)
test("change window keeps running",function(w)w.start()w.config.Set("x4_window",120) w.tick(1)assert(w.manager.EnabledTasks.x4)end)
test("autofarm pause and resume",function(w)w.start()assert(w.manager.EnabledTasks.x4) w.config.Set("autofarm",false) assert(not w.manager.EnabledTasks.x4) w.config.Set("autofarm",true) assert(w.manager.EnabledTasks.x4)end)
for name,modify in {
	offField=function(w)w.real="Rose Field"end, tooHigh=function(w)w.state.Root.Position=V.new(0,40,0)end,
	edge=function(w)w.state.Root.Position=V.new(42,0,0)end, unavailable=function(w)w.ready=false end,
	dead=function(w)w.state.Humanoid.Health=0 end, frozen=function(w)w.frozen=true end,
	rbc=function(w)w.data.RoboChallenges={ActiveChallenge={}}end, stopped=function(w)w.state.Active=false end,
	cancel=function(w)w.state.Context.Cancelled=true end, noInventory=function(w)w.data.Eggs=nil end,
	noTimes=function(w)w.data.PlayerActiveTimes=nil end, noStock=function(w)w.data.Eggs={}end,
	manualDice=function(w)w.data.PlayerActiveTimes["Field Dice"]=w.now end,
	nan=function(w)w.boost(0/0,800)end, invalidCombo=function(w)w.boost(5,800)end,
	future=function(w)w.boost(4,920)end, missingDuration=function(w)w.boost(4,100)w.tile.TimerDur=nil end,
} do test(name,function(w)modify(w)w.begin()assert(#w.calls==0)end) end
for _,name in {"Field Dice","Loaded Dice","Smooth Dice","Glitter"} do
	test(name.." only",function(w)w.cfg.x4_sources={[name]=true}w.begin()assert(#w.calls==1 and w.calls[1]==name)end)
end
for targetName,source in {["Rose Field"]="Red Field Booster", ["Pine Tree Forest"]="Blue Field Booster"} do
	test(source,function(w)
		w.cfg.x4_field=targetName w.cfg.x4_sources={[source]=true}w.begin()assert(w.presses==1 and w.toy==source and #w.calls==0)
	end)
end
test("incompatible machine",function(w)w.cfg.x4_sources={["Red Field Booster"]=true} w.begin()assert(w.presses==0 and not w.manager.EnabledTasks.x4)end)
for name,change in {
	cancel=function(w)w.stop()end, profile=function(w)w.config.NotifyProfileChange()end,
	boosted=function(w)w.boost(4,900)end, respawn=function(w)w.state.Character={}end,
	rbc=function(w)w.data.RoboChallenges={ActiveChallenge={}}end,
} do test("toy walk "..name,function(w)
	w.cfg.x4_sources={["Blue Field Booster"]=true} w.walk=function()change(w)end w.begin()
	assert(w.presses==0)
end)end
test("six hours of farming, misses, conversions and delayed replication",function(w)
	local counts, last, pending, hits = {}, -math.huge, nil, 0
	w.cfg.x4_sources = { ["Loaded Dice"]=true, ["Field Dice"]=true, ["Smooth Dice"]=true, Glitter=true }
	w.cfg.x4_loaded=25 w.cfg.x4_smooth=35 w.cfg.x4_normal=80 w.cfg.x4_glitter=8
	w.send = function(name)
		assert(not pending and w.now-last>=1 and (w.real==target or name=="Field Dice"))
		local info=w.x.Sources[name]
		assert(w.cfg.x4_sources[name] and w.data.Eggs[info.egg]>0)
		assert(not w.data.PlayerActiveTimes[name] or w.now-w.data.PlayerActiveTimes[name]>=info.cooldown)
		counts[name]=(counts[name] or 0)+1
		assert(counts[name]<=w.cfg[info.limit])
		last=w.now pending={at=w.now+2,name=name}
	end
	w.start()
	for i=1,21600 do
		w.real=if i%179<9 then "Hive" else target
		if pending and w.now>=pending.at then
			local name=pending.name
			w.data.Eggs[w.x.Sources[name].egg]-=1
			w.data.PlayerActiveTimes[name]=last
			local n=w.x.Read(w.tile,w.now)
			if name=="Glitter" or name=="Loaded Dice" or #w.calls%4==0 then
				w.boost(math.min(4,n+(if name=="Loaded Dice" then 3 else 1)),900)
				if w.tile.Combo==4 then hits+=1 end
			end
			pending=nil
		end
		assert(w.tick(1)=="farm")
	end
	assert(hits>10 and counts.Glitter and counts["Field Dice"] and counts["Loaded Dice"])
end)
test("out of stock and exhausted caps never spin requests",function(w)
	w.cfg.x4_sources={["Smooth Dice"]=true} w.cfg.x4_smooth=2
	w.send=function() w.data.Eggs.SmoothDice-=1 end
	w.start() for _=1,3600 do w.tick(1) end
	assert(#w.calls==2)
end)
test("no toy trip when Glitter can renew x4",function(w)
	w.cfg.x4_sources={["Blue Field Booster"]=true, Glitter=true}
	w.boost(4,75) w.begin() assert(w.presses==0 and #w.calls==0)
end)
test("target expires during machine walk",function(w)
	w.cfg.x4_sources={["Blue Field Booster"]=true}
	w.boost(4,65) w.walk=function() w.now+=55 end w.begin() assert(w.presses==0)
end)
test("field dice can be used from hive during x4 renewal window",function(w)
	w.cfg.x4_sources={["Field Dice"]=true, ["Loaded Dice"]=true, Glitter=true}
	w.cfg.x4_window=180
	w.data.PlayerActiveTimes.Glitter=w.now-100
	w.real="Hive"
	w.boost(4,120)
	w.begin()
	assert(w.calls[1]=="Field Dice" and #w.calls==1)
end)
local function converting(w)
	w.cfg.x4_sources={["Field Dice"]=true, ["Loaded Dice"]=true, Glitter=true}
	w.cfg.x4_window=180
	w.real="Hive"
	w.boost(4,177)
	w.data.PlayerActiveTimes.Glitter=w.now-100
	w.data.PlayerActiveTimes["Field Dice"]=w.now
	w.start()
	return function(dt)
		w.now+=dt
		return w.state.X4BreakConvert(true)
	end
end
test("hive conversion renews x4 after cooldown and waits for confirmation",function(w)
	local tick=converting(w)
	assert(not tick(1) and #w.calls==0)
	assert(not tick(1) and w.calls[1]=="Field Dice")
	assert(not tick(3) and #w.calls==1)
	w.data.Eggs.FieldDice-=1
	assert(not tick(1) and #w.calls==1)
	assert(not tick(1) and w.calls[2]=="Field Dice")
	assert(not w.state.Context.SkipConvert and not w.state.FieldName)
	w.data.Eggs.FieldDice-=1
	w.boost(4,900)
	assert(not tick(1) and not tick(32) and #w.calls==2)
end)
test("hive respects Glitter, disabled dice, caps and RBC",function(w)
	local tick=converting(w)
	w.data.PlayerActiveTimes.Glitter=nil
	assert(not tick(3) and #w.calls==0)
	w.data.PlayerActiveTimes.Glitter=w.now
	w.cfg.x4_sources["Field Dice"]=false
	assert(not tick(3) and #w.calls==0)
	w.cfg.x4_sources["Field Dice"]=true
	w.cfg.x4_normal=0
	assert(not tick(3) and #w.calls==0)
	w.cfg.x4_normal=10
	w.data.RoboChallenges={ActiveChallenge=true}
	assert(not tick(3) and #w.calls==0)
end)
test("hive respects renewal window and urgent return",function(w)
	local tick=converting(w)
	w.cfg.x4_window=90
	assert(not tick(33) and #w.calls==0 and w.log.x4_status:find("144s"))
	w.cfg.x4_window=180
	assert(not tick(1) and w.calls[1]=="Field Dice")
	w.boost(4,55)
	assert(tick(1) and #w.calls==1)
end)
test("hive rechecks cancellation before rolling",function(w)
	local tick=converting(w)
	local calls=0
	w.cache=function()
		calls+=1
		if calls==2 then w.state.Context.Cancelled2=true end
	end
	assert(not tick(2) and #w.calls==0 and calls==2)
end)
test("loaded dice and glitter stay strictly on-field",function(w)
	w.cfg.x4_sources={["Loaded Dice"]=true, Glitter=true}
	w.cfg.x4_window=180
	w.real="Hive"
	w.boost(4,30)
	w.begin()
	assert(#w.calls==0)
end)
test("x4 runs sticker stacker when safe and pauses it during renewal",function(w)
	w.cfg.stacker=true
	w.boost(4,600)
	w.onStack=function() return true end
	w.begin()
	assert((w.stackCalls or 0)>=1)
	local before=w.stackCalls
	w.boost(4,40)
	w.tick(1)
	assert(w.stackCalls==before)
end)
test("x4 skips sticker stacker during active passive aura",function(w)
	w.cfg.stacker=true
	w.boost(4,600)
	w.state.Context.Passive=true
	w.begin()
	assert((w.stackCalls or 0)==0)
end)
print("TOTAL",total,"FAIL",failed)
assert(failed==0)
