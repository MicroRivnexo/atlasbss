-- Run from project root with lune run tests/red_farm
-- Actual listeners, task ordering and movement. A frame advances a fake
-- humanoid, with Touch/Collect delivered independently of movement.
local fs, luau, rbx = require("@lune/fs"), require("@lune/luau"), require("@lune/roblox")
local V, CF = rbx.Vector3, rbx.CFrame
local ROSE, PINE = "Rose Field", "Pine Tree Forest"
local function world()
	local w = { now = 100, dt = 1/60, frames = 0, speed = 30, velocity = V.zero,
		buffs = {}, warnings = {}, camera = {}, gyros = {}, originals = {}, paths = 0 }
	local player = { UserId = 32, CoreStats = { Pollen = {Value=0}, Capacity = {Value=100} } }
	local root = { Position=V.zero, CFrame=CF.new(), Parent={}, GetChildren=function() return {} end }
	local hum = { Health=100, WalkSpeed=w.speed, AutoRotate=true, Parent={},
		Move=function(_,dir) w.velocity=dir end }
	local state = { Active=true, Root=root, Humanoid=hum, Character={}, FieldName=ROSE, Status="farm",
		FieldSize=V.new(80,4,80), FieldPosition=V.zero, Context={},
		Console={ Warn=function(msg) table.insert(w.warnings,msg) end } }
	local cfg = { autofarm=true, precise=true, precise_mark=true, scorching=true, scorching_score=250,
		xflame_tokens=20, priority_tokens={}, face_fires=true, face_refresh=true, face_method="BodyGyro",
		convert_precise_stand_at=75, hide_particles_bl={} }
	local function bucket()
		return { Token={}, ItemToken={}, TreatToken={}, BuffToken={}, TokenLink={}, Sticker={}, PriorityToken={}, Petal={} }
	end
	local items = { Field={[ROSE]=bucket(),[PINE]=bucket()}, Flame={}, Mark={}, PreciseMark={}, Precise={},
		PreciseCollected={}, PreciseGroup={}, TokensIdMap={}, TaskPrioTokens={}, Bubble={}, Balloon={}, Bloom={} }
	local function step()
		w.frames+=1
		assert(w.frames<1200,"movement never ended")
		local elapsed=w.dt
		w.now+=elapsed
		if not w.blocked then root.Position+=w.velocity*hum.WalkSpeed*elapsed end
		if w.frame then w.frame() end
		return elapsed
	end
	local heartbeat = { Wait=function()
		if w.facing then
			if w.left==0 then return false end
			w.left-=1
		end
		return step()
	end }
	local services = { LocalPlayer=player, RunService={Heartbeat=heartbeat, PreRender={Wait=step}},
		UserInputService={MouseBehavior="Default"},
		ReplicatedStorage={ FindFirstChild=function()return nil end, EggTypes={GetChildren=function()return {}end} },
		WaitWhile=function(fn,seconds)
			local deadline=w.now+seconds
			while fn() and w.now<deadline do step() end
			return w.now<deadline
		end }
	local field = { FieldNames={[ROSE]=true,[PINE]=true}, Find=function(pos) return if pos.X>=60 then PINE else ROSE end }
	local events = {}
	for _,name in {"LocalFX","StationEvent","CollectibleEvent"} do events[name]={OnClientEvent=name} end
	local mods = {
		["@s/types"]={}, ["@s/state"]=state, ["@s/core/config"]={State=cfg,Values=cfg},
		["@s/core/tasks"]={Get=function() return nil end,Add=function(k,fn) w[k]=fn end,Cancel=function()end},
		["@s/services"]=services, ["@s/listeners/state"]={Items=items,List={}},
		["@s/remotes"]={ Events=events, GetBuffInfo=function(name)
			local b=w.buffs[name] if b then return b.TimerStart,b.Combo end
		end, GetBuffTile=function(name) return w.buffs[name] end },
		["@s/movement/face"]={ShiftLock=function(value)
			services.UserInputService.MouseBehavior=if value then "LockCenter" else "Default"
			if w.shift then w.shift(value) end
			return true
		end},
		["@s/movement/field"]=field, ["@s/movement/shops"]={}, ["@s/movement/walk"]={},
		["@s/movement/pathfinding/paths"]={}, ["@s/movement/pathfinding/glide"]={},
		["@s/movement/pathfinding/route_rules"]={},
		["@s/tasks/main/2.menus"]={}, ["@s/features/follow"]={}, ["@s/features/lobs"]={},
		["@s/features/puffshrooms"]={}, ["@s/features/quests"]={State={TokenGoals={}}},
		["@s/utils/constants/bear_morph"]={}, ["@s/utils/constants/priority/duped"]={{Name="Target Practice",Icon="8173559749"}},
		["@s/utils/constants/priority/tokens"]={Ability={},Loot={},Treats={}},
	}
	local env = {
		os={clock=function()return w.now end}, Vector3=V, CFrame=CF, RaycastParams={new=function()return {}end},
		workspace={GetServerTimeNow=function()return w.now end, CurrentCamera=w.camera,
			FindFirstChild=function(_,name)if name=="ServerTick" then return w.serverTick end end, Raycast=function()return nil end,
			Decorations={GetDescendants=function()return {}end}},
		getthreadidentity=function()return 2 end,setthreadidentity=function()end,
		warn=function(...)error(table.concat({...}," "))end,
		Enum={MouseBehavior={LockCenter="LockCenter"}},
		Instance={new=function(cls)
			local g={IsA=function(_,c)return cls==c end,Destroy=function(self) self.Parent=nil end}
			table.insert(w.gyros,g) return g
		end},
		getconnections=function(ev)return {{Function=ev}} end, newcclosure=function(f)return f end,
		hookfunction=function(ev,fn)
			w[ev]=fn return function()w.originals[ev]=(w.originals[ev] or 0)+1 end
		end, isfunctionhooked=function(ev)return w[ev]~=nil end,
		restorefunction=function(ev)w[ev]=nil end,
		task={spawn=function(fn,...) fn(...) end,wait=step},
	}
	local function load(k)
		if mods[k] then return mods[k] end
		local path="src/"..k:sub(4)
		if fs.isDir(path) then path..="/init" end
		local text=fs.readFile(path..".luau"):gsub("%f[%w_]const%s+", "local ")
		mods[k]=luau.load(text,{debugName=k,environment=env})() or true
		return mods[k]
	end
	env.require=load
	for _,name in {"waypoints","connections","edge_rules","node_rules","cannonlinks","jumplinks"} do
		mods["@s/movement/pathfinding/mesh_data/"..name]={}
	end
	local nav=load("@s/movement/pathfinding")
	local getPath=nav.GetPath
	nav.GetPath=function(start,goal,...)
		w.paths+=1
		if w.route then return w.route(start,goal,...) end
		return getPath(start,goal,...)
	end
	local manager=load("@s/core/manager")
	load("@s/listeners/functions/particles")
	load("@s/listeners/functions/tokens")
	w.toggleMarks=load("@s/listeners/functions/marks")
	w.toggleFace=load("@s/features/face")
	w.toggleFace(true)
	for _,path in {"red/13.xflame","red/14.xflamelineup","red/15.preciseavoid","red/16.precisemaintain","falling/17.showers",
		"red/18.precise","tokens/25.tokenlink","tokens/26.prioritytoken","red/31.flames","avoid/32.overlap","tokens/33.token"} do
		load("@s/tasks/farm/"..path)
	end
	w.cfg,w.state,w.items,w.player,w.root,w.hum=cfg,state,items,player,root,hum
	w.ctx,w.manager,w.field,w.services,w.load=state.Context,manager,items.Field[ROSE],services,load
	w.farm=load("@s/tasks").Farm
	function w.ui()
		local actions={}
		mods["@s/core/config"].OnChange=function(key,fn) actions[key]=fn end
		for _,k in {"events/alerts","events/balloons","events/clouds","events/flowers","events/passives",
			"events/puffshrooms","events/sprouts","functions/blooms","functions/duped"} do
			mods["@s/listeners/"..k]=function()end
		end
		load("@s/ui_config_actions/2.farming")
		return function(key,value)
			local old=cfg[key]
			cfg[key]=value
			assert(actions[key],key)(value,old)
		end
	end
	function w.run(name)
		for _,t in manager.Fallback do
			if t.Name==name then
				local priority=state.Context.Priority
				state.Task2=t
				local result=t.FN(state.Context)
				state.Task2=nil
				state.Context.Priority=priority
				return result
			end
		end
		error("missing "..name)
	end
	function w.aim(n)
		w.left=n or 1 w.facing=true w.face() w.facing=false
		assert(#w.warnings==0,w.warnings[1])
		return state.Gyro and state.Gyro.CFrame.LookVector
	end
	-- Lune's Vector3 is userdata. Intern keys as Roblox does by value.
	local positions={}
	function w.key(x,z)
		local k=tostring(x)..","..tostring(z)
		positions[k]=positions[k] or V.new(x,0,z)
		return positions[k]
	end
	function w.flame(id,x,z,ttl,dark)
		w.LocalFX("LocalFlames",{A="N",PID=player.UserId,P=w.key(x,z),T=ttl,D=dark,FID=id})
	end
	function w.target(id,x,z,mark,bee)
		w.LocalFX("LocalTargetPracticeBeam",{Action="Make",ID=id,Player=player,FEID=bee or 1,Pos=V.new(x,0,z),Mark=mark})
	end
	function w.touch(id) w.LocalFX("LocalTargetPracticeBeam",{Action="Touch",ID=id}) end
	function w.precision(combo,age)w.buffs.Precision={TimerStart=w.now-age,TimerDur=60,Combo=combo}end
	function w.token(id,x,icon,dur)
		w.CollectibleEvent("Spawn",{ID=id,Dur=dur or 6,Pos=V.new(x,0,0),Icon="rbxassetid://"..(icon or "111")})
	end
	function w.collect(id)w.CollectibleEvent("Collect",{ID=id})end
	return w
end

local total,failed=0,0
local function test(name,fn)
	total+=1
	local ok,err=pcall(function()fn(world())end)
	if not ok then failed+=1 print("FAIL",name,err) end
end

test("close the gap before accepting a beam",function(w)
	w.target(1,5.9,0)
	w.frame=function()
		if w.root.Position.X>=3 then w.touch(1) end
	end
	w.run("preciseavoid") w.run("precise")
	assert(w.items.Precise[1].Touched and w.items.PreciseCollected[1] and w.root.Position.X>=3)
end)
test("a missed beam is not a collected beam",function(w)
	w.target(1,12,0) w.run("preciseavoid")w.run("precise")
	assert(not w.items.PreciseCollected[1] and w.now<101)
end)
test("one dispatch per fallback pass",function(w)
	w.target(1,10,0) w.run("preciseavoid")w.run("precisemaintain")
	assert(w.ctx.Precise==nil)
end)
test("new flame cannot interrupt Precise",function(w)
	w.buffs["Scorching Star Aura"]={TimerStart=80,Combo=10}
	w.target(1,14,0)
	w.frame=function()
		w.flame(w.frames,w.frames,10,6)
		if w.root.Position.X>=11 then w.touch(1) end
	end
	w.run("preciseavoid") w.run("precise")
	assert(w.items.Precise[1].Touched and not w.ctx.Cancelled2)
end)
test("new beam does not cancel the beam in flight",function(w)
	w.target(1,14,0)
	w.frame=function()
		if w.frames==3 then w.target(2,-5,0) end
		if w.root.Position.X>=11 then w.touch(1) end
	end
	w.run("preciseavoid") w.run("precise")
	assert(w.items.Precise[1].Touched and not w.ctx.Cancelled2)
end)
test("range applies even outside X-flame",function(w)
	w.ctx.Origin=V.zero w.ctx.Range=10 w.target(1,14,0) w.run("preciseavoid") assert(not w.ctx.Precise)
end)
test("expired crosshairs do not become hazards",function(w)
	w.precision(10,1) w.target(1,12,0) w.now+=4 w.run("preciseavoid") assert(not w.ctx.Avoid)
end)
test("wave with no gifted mark remains collectable",function(w)
	w.precision(10,1) for i=1,3 do w.target(i,9*i,0) end
	w.run("preciseavoid") assert(w.ctx.Precise and w.ctx.Precise.Action=="Collect")
end)
test("purple protected even when scorch lineup active",function(w)
	w.precision(10,1) w.items.XFlame=22 w.items.Scorching=25 w.cfg.xflame=true
	w.target(1,-8,0) w.target(2,0,12) w.target(3,14,0,true)
	w.run("xflamelineup") w.run("preciseavoid")
	assert(w.root.Position==V.zero and w.ctx.Precise and w.ctx.Precise.ID==3)
end)
test("mark on another field cannot force collect-all",function(w)
	w.buffs["Scorching Star Aura"]={TimerStart=90,Combo=8}
	for i=1,3 do w.items.PreciseMark[i]=true w.items.Mark[i]={Field=PINE,Position=V.new(65,0,0),Radius=10} end
	w.precision(10,1) w.target(1,6,0) w.target(2,0,15,true) w.run("preciseavoid")
	assert(w.ctx.Precise and w.ctx.Precise.Action=="Purple")
end)
test("mark route must never erase a hazard",function(w)
	w.precision(10,1) w.target(1,14,0,true) w.ctx.Avoid={[V.new(14,0,0)]=8}
	w.route=function()return nil end
	w.run("preciseavoid") w.run("precise")
	assert(w.paths<=1 and not w.items.PreciseCollected[1] and not w.ctx.Cancelled2)
end)
test("Touch from a reused ID must not poison next wave",function(w)
	w.target(1,2,0) w.items.PreciseCollected[1]=true w.target(1,9,0,true,9)
	assert(not w.items.PreciseCollected[1])
end)
test("purple animation alone does not extend the beam",function(w)
	w.target(1,2,0,true) local ends=w.items.Precise[1].End w.now+=1
	w.LocalFX("LocalTargetPracticeBeam",{Action="TurnPurple",ID=1})
	assert(w.items.Precise[1].End==ends)
end)
test("stop when the target expires while blocked",function(w)
	w.target(1,6,0) w.items.Precise[1].End=w.now+.45 w.blocked=true
	w.run("preciseavoid") w.run("precise") assert(w.now<100.55)
end)

for _,p in {{"token","111"},{"tokenlink","1629547638"},{"prioritytoken","1442859163"}} do
	test(p[1].." waits for Collect",function(w)
		w.token(1,13,p[2])
		w.frame=function() if w.root.Position.X>=10 and w.frames>=23 then w.collect(1) end end
		w.run(p[1])
		assert(not w.items.TokensIdMap[1] and w.ctx.SkipFlower)
	end)
end
test("unconfirmed token stays tracked",function(w)
	w.token(1,12)w.run("token")
	assert(w.field.Token[1] and w.items.TokensIdMap[1] and w.now<101)
end)
test("replaced ID cancels old walk and leaves the new token",function(w)
	w.token(1,14)
	w.frame=function()if w.frames==2 then w.token(1,-20)end end
	w.run("token")assert(w.field.Token[1] and w.field.Token[1].X==-20 and w.root.Position.X<5)
end)
test("ID reuse drops former category",function(w)
	w.token(1,6,"1629547638")w.token(1,4)assert(not w.field.TokenLink[1] and w.field.Token[1])
end)
test("approaching token survives low priority flame spam",function(w)
	w.buffs["Scorching Star Aura"]={TimerStart=90,Combo=4}
	w.token(1,12)
	w.frame=function()
		w.flame(w.frames,10,w.frames,5)
		if w.root.Position.X>=10 then w.collect(1) end
	end
	w.run("token") assert(not w.items.TokensIdMap[1] and not w.ctx.Cancelled2)
end)
test("late pickup does not pull the player back",function(w)
	w.token(1,11) w.token(2,16)
	w.run("token") w.ctx.SkipFlower=nil w.run("token")
	assert(w.root.Position.X>=13)
end)

test("old destroy event cannot delete a new flame at the same point",function(w)
	w.flame(1,10,0,4)w.flame(2,10,0,8,true)
	w.LocalFX("LocalFlames",{A="D",FID=1})
	assert(w.items.Flame[w.key(10,0)].Dark)
	w.LocalFX("LocalFlames",{A="D",FID=2})
	assert(not next(w.items.Flame))
end)
test("dark in reach wins over distant normal",function(w)
	w.flame(1,28,0,5) w.flame(2,0,11,1.3,true) assert(w.aim().Z>.95)
end)
test("normal conversion hops within the next frame",function(w)
	w.flame(1,10,0,4) w.flame(2,0,10,8)
	w.frame=function() if w.frames==2 then w.flame(3,10,0,9,true) end end
	assert(w.aim(2).Z>.95 and not w.state.StopDig)
end)
test("hold within swing, then rotate after missing a swing",function(w)
	w.flame(1,10,0,4)w.flame(2,0,10,6)
	local first
	w.frame=function()
		if w.frames==2 then w.items.Flame[w.key(0,10)].End=102 end
		if w.frames==6 then first=w.state.Gyro.CFrame.LookVector.X end
	end
	local dir=w.aim(35)
	assert(first>.95 and dir.Z>.95)
end)
test("healthy dark does not pause dig in another field",function(w)
	w.flame(1,10,0,9,true)w.aim()assert(w.state.StopDig)
	w.state.FieldName=PINE w.aim()assert(not w.state.StopDig)
end)
test("farming cleanup releases rotation",function(w)
	w.flame(1,10,0,4)w.aim()w.state.Status=nil w.aim()
	assert(not w.state.Gyro and w.hum.AutoRotate and not w.state.StopDig)
end)
test("stand in active precise mark only when selected",function(w)
	w.cfg.precise_mark_stand=true
	w.items.PreciseMark[1]=true w.items.Mark[1]={Field=ROSE,Position=V.new(13,0,0),Radius=7}
	w.run("overlap")
	assert(w.root.Position.X>7 and w.ctx.SkipFlower)
end)
test("expired and inactive fires don't pull the player",function(w)
	w.cfg.flames=true w.buffs["Flame Heat"]={TimerStart=90,Combo=1}
	w.flame(1,24,0,8)w.items.Flame[w.key(24,0)].Active=false
	w.flame(2,17,0,1)w.now+=1.2 w.run("flames")
	assert(w.frames==0)
end)

test("approaching critical X-flame shot stops at Touch",function(w)
	w.cfg.xflame=true w.items.XFlame=22 w.items.Scorching=25 w.target(3,14,0)
	w.frame=function() if w.root.Position.X>=10 then w.touch(3) end end
	w.run("xflamelineup")
	assert(w.items.Precise[3].Touched and w.now<100.7 and w.velocity==V.zero)
end)
test("normal shot never escapes X-flame radius",function(w)
	w.cfg.xflame=true w.items.XFlame=22 w.items.Scorching=25 w.target(3,32,0)
	w.run("xflamelineup") w.run("preciseavoid") assert(w.frames==0 and not w.ctx.Precise)
end)
test("Scorching skips flame walk when a mark is due",function(w)
	w.precision(10,4) w.buffs["Scorching Star Aura"]={TimerStart=99,Combo=10}
	w.flame(1,-25,0,9) w.target(1,7,0) w.target(2,14,0,true)
	w.run("xflame") assert(w.frames==0)
end)
test("Scorching respects normal disk retry window",function(w)
	w.precision(10,45) w.buffs["Scorching Star Aura"]={TimerStart=99,Combo=10}
	w.target(1,7,0) w.items.Precise[1].RetryAt=101
	w.run("xflame") assert(w.frames==0)
end)
test("Target Practice token helps build to ten even with time left",function(w)
	w.precision(6,4) w.token(1,13,"8173559749")
	w.frame=function() if w.root.Position.X>=10 then w.collect(1) end end
	w.run("prioritytoken") assert(not w.items.TokensIdMap[1] and w.ctx.SkipFlower)
end)
test("Target Practice explicitly prioritized during Scorching",function(w)
	w.buffs["Scorching Star Aura"]={TimerStart=99,Combo=10}
	w.precision(10,38) w.cfg.priority_tokens["Target Practice"]=true w.token(1,13,"8173559749")
	assert(w.field.PriorityToken[1])
	w.frame=function() if w.root.Position.X>=10 then w.collect(1) end end
	w.run("xflame") assert(not w.items.TokensIdMap[1])
end)
test("first Flame Heat without a previous buff",function(w)
	w.cfg.flames=true w.flame(1,24,0,8) w.run("flames")
	assert(w.frames>0 and w.root.Position.X>=9 and w.root.Position.X<30)
end)
test("Fire walk aborts as soon as the last fire dies",function(w)
	w.cfg.flames=true w.buffs["Flame Heat"]={TimerStart=90,Combo=1}
	w.flame(1,28,0,8)
	w.frame=function() if w.frames==3 then w.LocalFX("LocalFlames",{A="D",FID=1}) end end
	w.run("flames") assert(w.frames==3 and w.velocity==V.zero)
end)
test("already covering all flames does not pull toward a centroid",function(w)
	w.cfg.flames=true w.buffs["Flame Heat"]={TimerStart=90,Combo=1}
	w.flame(1,12,0,8) w.flame(2,13,0,8) w.run("flames") assert(w.frames==0)
end)
test("no chasing out-of-range fires",function(w)
	w.cfg.flames=true w.buffs["Flame Heat"]={TimerStart=90,Combo=1}
	w.ctx.Origin=V.zero w.ctx.Range=10 w.flame(1,21,0,8) w.run("flames") assert(w.frames==0)
end)
test("no overshoot on fast token at low FPS",function(w)
	w.dt=0.11 w.hum.WalkSpeed=100 w.token(1,16)
	w.frame=function()if math.abs(w.root.Position.X-16)<2 then w.collect(1) end end
	w.run("token") assert(w.now<100.7 and not w.items.TokensIdMap[1] and w.velocity==V.zero)
end)
test("unconfirmed disk retries while still in range",function(w)
	w.target(1,10,0) w.run("preciseavoid") w.run("precise")
	assert(w.items.Precise[1].RetryAt>w.now and not w.items.PreciseCollected[1])
	w.now+=.16 w.frame=function() w.touch(1) end
	w.run("preciseavoid") w.run("precise") assert(w.items.PreciseCollected[1] and w.frames<40)
end)
test("late beam does not abort last few steps of the token",function(w)
	w.token(1,11)
	w.frame=function()
		if w.frames==16 then w.target(2,-15,0) end
		if w.root.Position.X>=10 then w.collect(1) end
	end
	w.run("token") assert(not w.items.TokensIdMap[1] and not w.ctx.Cancelled2)
end)
test("far token may yield to a new beam",function(w)
	w.token(1,30)
	w.frame=function() if w.frames==2 then w.target(2,-9,0) end end
	w.run("token") assert(w.ctx.Cancelled2 and w.frames==2 and w.items.TokensIdMap[1])
end)

local function station(w,id,x,texture,targets)
	local base={Position=V.new(x,0,0),IsA=function(_,cls) return cls=="Part" end}
	local decal={Texture=texture or "rbxassetid://8173559749",IsA=function(_,cls) return cls=="Decal" end}
	local sign={WaitForChild=function()return decal end}
	local model={Parent={}}
	model.Destroying={Once=function(_,fn)model.onDestroy=fn end}
	model.Destroy=function() model.Parent=nil if model.onDestroy then model.onDestroy() end end
	model.WaitForChild=function(_,name)
		if w.waitMark then w.waitMark(id,name) end
		return if name=="Base" then base else sign
	end
	w.StationEvent({Id=id,Radius=8,Model=model,Targets=targets},"Spawn")
	return model
end
test("track own mark with only Precise enabled",function(w)
	w.cfg.scorching=false w.toggleMarks() assert(w.StationEvent)
	station(w,1,7,nil,{w.player}) station(w,2,9,nil,{{}})
	assert(w.items.PreciseMark[1] and not w.items.Mark[2])
end)
test("mark removed by direct Destroy and by AnimDestroy",function(w)
	w.toggleMarks() station(w,1,7) station(w,2,11)
	w.StationEvent({Id=1},"Destroy") w.StationEvent({Id=2},"AnimDestroy")
	assert(not next(w.items.Mark) and not next(w.items.PreciseMark))
end)
test("late base cannot resurrect a removed mark",function(w)
	w.toggleMarks()
	w.waitMark=function(id,n) if n=="Base" then w.StationEvent({Id=id},"AnimDestroy") end end
	station(w,1,7) assert(not next(w.items.Mark) and not next(w.items.PreciseMark))
end)
test("old decal callback cannot reclassify a reused mark ID",function(w)
	w.toggleMarks()
	w.waitMark=function(id,n)
		if n=="Sign" then w.waitMark=nil station(w,id,3,"rbxassetid://311") end
	end
	local prev=station(w,1,7) prev:Destroy()
	assert(w.items.Mark[1].Position.X==3 and not w.items.PreciseMark[1])
end)
test("hide toggle keeps live mark until destroy arrives",function(w)
	w.toggleMarks() station(w,1,7) w.cfg.hide_marks=true w.toggleMarks()
	assert(w.items.PreciseMark[1] and w.items.Mark[1] and not w.items.Mark[1].Model)
	w.StationEvent({Id=1},"AnimDestroy") assert(not next(w.items.PreciseMark))
end)
test("stand in mark stops walking on destruction",function(w)
	w.cfg.precise_mark_stand=true w.toggleMarks() local model=station(w,1,24)
	w.frame=function() if w.frames==3 then model:Destroy() end end
	w.run("overlap") assert(w.frames==3 and not w.items.PreciseMark[1] and w.velocity==V.zero)
end)
test("stand does not pull away from a priority token",function(w)
	w.cfg.precise_mark_stand=true w.ctx.SkipFlower=true w.toggleMarks() station(w,1,24)
	w.run("overlap") assert(w.frames==0)
end)
test("stand in mark rejects hazards, other fields and active Scorching",function(w)
	w.cfg.precise_mark_stand=true w.toggleMarks() station(w,1,28) station(w,2,65)
	w.ctx.Avoid={[V.new(17,0,0)]=7}
	w.run("overlap") assert(w.frames==0)
	w.ctx.Avoid=nil w.buffs["Scorching Star Aura"]={TimerStart=92,Combo=35}
	w.run("overlap") assert(w.frames==0)
end)
test("stay inside mark for ordinary loot and keep existing range",function(w)
	w.cfg.precise_mark_stand=true w.toggleMarks() station(w,1,12)
	w.ctx.Range=15 w.ctx.Origin=V.zero
	w.run("overlap") w.token(1,20) w.token(2,-3) w.run("token")
	assert(w.root.Position.X>8 and w.root.Position.X<=15 and w.items.TokensIdMap[1] and w.items.TokensIdMap[2])
end)

test("Destroy cancels stale token, both categories, without confirming collection",function(w)
	w.CollectibleEvent("Spawn",{ID=1,Dur=6,Pos=V.new(16,0,0),Icon="rbxassetid://314",Rainbow=true})
	local entry=w.items.TokensIdMap[1]
	w.frame=function() if w.frames==3 then w.CollectibleEvent("Destroy",1) end end
	w.run("prioritytoken")
	assert(w.frames==3 and w.velocity==V.zero and not entry.Collected and not w.ctx.SkipFlower)
	assert(not w.field.Sticker[1] and not w.field.PriorityToken[1] and not w.items.TokensIdMap[1])
end)
test("stale spawn time on a replay cannot revive a token",function(w)
	w.serverTick={Value=1500}
	w.CollectibleEvent("Spawn",{ID=1,SpawnTime=1491,Dur=8,Pos=V.new(14,0,0),Icon="rbxassetid://222"})
	w.CollectibleEvent("Spawn",{ID=2,SpawnTime=1497,Dur=8,Pos=V.new(15,0,0),Icon="rbxassetid://333"})
	w.CollectibleEvent("Spawn",{ID=3,SpawnTime=1501,Dur=8,Pos=V.new(16,0,0),Icon="rbxassetid://333"})
	assert(not w.items.TokensIdMap[1] and w.items.TokensIdMap[2].End==105 and w.items.TokensIdMap[3].End==108)
end)
test("one long render frame cannot discard a valid token",function(w)
	w.token(1,12) w.blocked=true w.dt=0.8
	w.frame=function()
		w.dt=1/60 w.blocked=false
		if w.root.Position.X>9 then w.collect(1) end
	end
	w.run("token") assert(not w.items.TokensIdMap[1])
end)
test("move callback on mid-approach respawn does not touch new humanoid",function(w)
	w.token(1,14)
	w.frame=function()
		if w.frames==3 then
			w.state.Humanoid={Health=100,Move=function()error("new humanoid moved") end}
			w.state.Root={Position=V.zero}
		end
	end
	assert(not w.run("token") and w.frames==3 and w.field.Token[1])
end)
test("new burst after partial wave of same bee has no stale touches",function(w)
	w.precision(10,4) w.target(1,3,0) w.touch(1)
	w.now+=3 w.target(2,7,0)w.target(3,10,0)w.target(4,16,0,true)
	assert(w.items.PreciseGroup[1]~=w.items.PreciseGroup[2] and w.items.PreciseGroup[2]==w.items.PreciseGroup[4])
end)
test("waiting for the gifted disk cannot start a long walk away",function(w)
	w.precision(10,4) w.target(1,8,0) w.token(1,-37)
	w.farm()
	assert(w.frames==0 and w.root.Position==V.zero)
end)
test("whole scheduler respects early collection, mark hold and field limit",function(w)
	w.precision(10,3) w.target(1,5,12)w.target(2,-7,9)w.target(3,16,0,true)
	w.token(1,-17)
	w.frame=function() if w.root.Position.X>=13 and not w.items.Precise[3].Touched then w.touch(3) end end
	w.farm({Range=24,Origin=V.zero})
	assert(w.now>=102.95 and w.now<103.2 and w.root.Position.X>=13 and w.velocity==V.zero)
	assert(w.items.PreciseCollected[3] and w.items.TokensIdMap[1] and w.state.Task2==nil)
end)
for _,h in {0,4,8} do
	test("real field path around the normal disk, root height "..h,function(w)
		w.root.Position=V.new(0,h,0)
		w.precision(10,4) w.target(1,10,0) w.target(2,0,-12) w.target(3,20,0,true)
		local minDist=math.huge
		w.frame=function()
			local p=w.root.Position
			local r=math.sqrt((p.X-10)^2+p.Z^2)
			minDist=math.min(r,minDist)
			if (p.X-20)^2+p.Z^2<4.2^2 and not w.items.Precise[3].Touched then w.touch(3) end
		end
		w.farm()
		assert(w.items.Precise[3].Touched and minDist>=4.25 and w.paths==1,
			"closest="..minDist.." paths="..w.paths.." pos="..tostring(w.root.Position))
	end)
end

test("Face Fires stays on between two instant farming passes",function(w)
	w.manager.Priorities.movetofield=0
	w.flame(1,12,0,5) w.farm()
	assert(w.aim() and w.state.Gyro and not w.hum.AutoRotate)
	local gyro=w.state.Gyro
	w.farm() w.aim()
	assert(w.state.Gyro==gyro and #w.gyros==1)
	w.state.Task1={Name="convert"} w.aim()
	assert(not w.state.Gyro and w.hum.AutoRotate)
end)
test("actual dig cooldown releases a missed flame sooner",function(w)
	w.state.DigCooldown=.18 w.flame(1,10,0,4) w.flame(2,0,10,8)
	assert(w.aim(18).Z>.95)
end)
test("cleanup respects pre-existing disabled autorotation",function(w)
	w.hum.AutoRotate=false w.flame(1,10,0,4) w.aim()
	w.state.Status="convert" w.aim() assert(not w.hum.AutoRotate and not w.state.Gyro)
end)
test("disabled refresh and field change cannot pause the collector",function(w)
	w.flame(1,10,0,9,true) w.aim() assert(w.state.StopDig)
	w.cfg.face_refresh=false w.aim() assert(not w.state.StopDig)
	w.cfg.face_refresh=true w.state.FieldPosition=nil w.aim()
	assert(not w.state.StopDig and not w.state.Gyro)
end)
test("Shift Lock after yielding cannot overwrite the camera in another field",function(w)
	w.cfg.face_method="Shift Lock" w.flame(1,10,0,6)
	w.shift=function(enabled)if enabled then w.state.FieldName=PINE end end
	w.aim() assert(not w.camera.CFrame)
end)
test("Face Fires never steals the user's Shift Lock while idle",function(w)
	w.services.UserInputService.MouseBehavior="LockCenter"
	w.state.Status="idle" w.aim()
	assert(w.services.UserInputService.MouseBehavior=="LockCenter")
end)
test("active mark and distant flame do not alternate each farm pass",function(w)
	w.cfg.flames=true w.cfg.precise_mark_stand=true w.toggleMarks() station(w,1,16)
	w.flame(1,-24,0,10) w.manager.EnabledTasks.overlap=true
	for i=1,5 do w.farm() end
	assert(w.root.Position.X>8 and w.frames<44,"x="..w.root.Position.X.." frames="..w.frames)
end)
test("normal shots collected in sequence with no detour to nearby random loot",function(w)
	w.target(1,9,0) w.target(2,18,0) w.target(3,27,0,true) w.token(1,-15)
	local seen={}
	w.frame=function()
		for id,d in w.items.Precise do
			if math.abs(w.root.Position.X-d.Position.X)<3 and not d.Touched then
				w.touch(id) table.insert(seen,id)
			end
		end
	end
	w.farm() w.farm() w.farm()
	assert(table.concat(seen,",")=="1,2,3" and w.root.Position.X>22 and w.now<101.4)
end)
test("Scorching does not walk outside X-flame range for an early disk",function(w)
	w.cfg.xflame=true w.items.XFlame=22 w.items.Scorching=25 w.manager.EnabledTasks.xflamelineup=true
	w.manager.EnabledTasks.xflame=true w.buffs["Scorching Star Aura"]={TimerStart=98,Combo=10}
	w.target(1,34,0) w.farm() assert(w.frames==0)
end)

test("own early Touch on a purple disk holds position through shot",function(w)
	w.precision(10,1) w.target(1,11,0) w.target(2,7,-9) w.target(3,2,0,true) w.touch(3)
	w.token(1,-16)
	w.farm()
	assert(w.root.Position==V.zero and w.now>=102.95 and w.now<103.15 and w.items.TokensIdMap[1])
end)
test("never chase a previously touched distant mark",function(w)
	w.precision(10,1) w.target(1,14,0,true) w.touch(1)
	w.farm() assert(w.frames==0)
end)
test("touching a normal disk affects only the matching wave",function(w)
	w.precision(10,1)
	w.target(1,-6,4,false,1) w.target(2,9,0,true,1) w.touch(1)
	w.target(3,-22,0,true,2)
	w.run("preciseavoid") assert(w.ctx.Precise.ID==3 and w.ctx.Precise.Action=="Purple")
end)
test("foreign Touch cannot make our disk collected",function(w)
	w.target(1,8,0) w.LocalFX("LocalTargetPracticeBeam",{Action="Touch",Player={},ID=1})
	assert(not w.items.PreciseCollected[1] and not w.items.Precise[1].Touched)
end)
test("unreachable mark does not waste all other disks in range",function(w)
	w.precision(10,1) w.target(1,8,0) w.target(2,-7,4) w.target(3,35,0,true)
	w.ctx.Origin=V.zero w.ctx.Range=15 w.run("preciseavoid")
	assert(w.ctx.Precise and w.ctx.Precise.Action=="Collect" and w.ctx.Precise.ID~=3)
end)
test("holding a third verified disk releases promptly on conversion",function(w)
	w.cfg.convert_precise_stand=true w.player.CoreStats.Pollen.Value=90
	w.target(1,10,9)w.target(2,5,-12)w.target(3,8,0) w.touch(1) w.touch(2)
	w.frame=function()
		if w.root.Position.X>5 then w.touch(3) end
		if w.frames==32 then w.player.CoreStats.Pollen.Value=1 end
	end
	w.farm() assert(w.frames==32 and w.velocity==V.zero)
end)
for _,stage in {"xflame","xflamelineup"} do
	test(stage.." must not bypass last disk conversion",function(w)
		w.cfg.convert_precise_stand=true w.player.CoreStats.Pollen.Value=90
		w.buffs["Scorching Star Aura"]={TimerStart=98,Combo=10}
		if stage=="xflamelineup" then w.cfg.xflame=true w.items.XFlame=22 w.items.Scorching=25 end
		w.manager.EnabledTasks[stage]=true
		w.target(1,10,9)w.target(2,5,-12)w.target(3,8,0) w.touch(1) w.touch(2)
		w.frame=function()
			if w.root.Position.X>5 then w.touch(3) end
			if w.frames==30 then w.player.CoreStats.Pollen.Value=0 end
		end
		w.farm() assert(w.frames==30 and w.velocity==V.zero)
	end)
end
test("unconfirmed disk on retry cannot satisfy three-touch conversion",function(w)
	w.cfg.convert_precise_stand=true w.player.CoreStats.Pollen.Value=90
	w.target(1,10,9) w.target(2,5,-12) w.target(3,8,0) w.touch(1)
	w.items.Precise[2].RetryAt=w.now+.5
	w.frame=function() if w.root.Position.X>5 then w.touch(3) end end
	w.farm() assert(w.frames<29 and w.items.Precise[3].Touched and not w.items.Precise[2].Touched)
end)
test("prior wave cannot leak when bee ID is reused in another field",function(w)
	w.target(1,64,0) w.target(2,6,0)
	assert(w.items.PreciseGroup[1]~=w.items.PreciseGroup[2])
end)

test("late normal disk across planned purple route triggers a safe turn",function(w)
	w.precision(10,4) w.target(3,25,0,true)
	local closest=math.huge
	w.frame=function()
		if w.frames==3 then w.target(1,12,0) w.target(2,0,-12) end
		local p=w.root.Position
		closest=math.min(closest,math.sqrt((p.X-12)^2+p.Z^2))
		if (p.X-25)^2+p.Z^2<=4.2^2 then w.touch(3) end
	end
	for _=1,3 do if w.items.Precise[3].Touched then break end w.farm() end
	assert(closest>=4.25 and w.items.Precise[3].Touched,"closest="..closest)
end)
test("late normal off the route should not restart a purple approach",function(w)
	w.precision(10,4) w.target(3,25,0,true)
	w.frame=function()
		if w.frames==3 then w.target(1,12,12) end
		if w.root.Position.X>21 then w.touch(3) end
	end
	w.farm() assert(w.items.Precise[3].Touched and w.paths==0)
end)
test("unrelated obstacle does not keep a long token walk ahead of a new shot",function(w)
	w.ctx.Avoid={[V.new(6,0,14)]=3} w.token(1,32)
	w.frame=function() if w.frames==4 then w.target(1,-10,0) end end
	w.run("token") assert(w.frames==4 and w.ctx.Cancelled2 and w.velocity==V.zero)
end)
test("stand on a confirmed mark corrects a small slide near the edge",function(w)
	w.precision(10,1) w.target(1,12,0,true)
	local first
	w.frame=function()
		local x=w.root.Position.X
		if not first and x>=8 then first=w.frames w.touch(1)
		elseif first and w.frames==first+2 then w.root.Position=V.new(7.6,0,0) end
	end
	w.farm() assert(w.root.Position.X>=9 and w.now>102.9 and w.velocity==V.zero)
end)
test("late normal Touch cancels a spoiled mark hold",function(w)
	w.precision(10,1) w.target(1,9,10) w.target(2,12,0,true)
	w.frame=function()
		if w.root.Position.X>9 then w.touch(2) end
		if w.frames==25 then w.touch(1) end
	end
	w.farm() assert(w.frames>=25 and w.frames<30 and w.velocity==V.zero)
end)

-- Keep the real mesh + A* test deterministic. The frame callback schedules
-- the *next* render interval so the controller cannot see a future FPS dip.
for _,mode in {"steady","jitter","close"} do
	test("216 precise routes, "..mode,function(w)
		local attempts=0
		local function run(angle,offset,dt,height,speed)
			attempts+=1
			local ux,uz=math.cos(angle),math.sin(angle)
			local goal=if mode=="close" then 6 else 12
			local target=V.new(goal*ux,0,goal*uz)
			local normal=V.new(-uz*offset,0,ux*offset)
			local second=V.new(uz*14,0,-ux*14)
			local last=V.new(-12*ux,height,-12*uz)
			w.root.Position=last
			w.dt,w.hum.WalkSpeed=dt,speed
			w.velocity=V.zero
			w.frames,w.paths=0,0
			w.now+=5
			local t=w.now
			w.precision(10,4)
			w.target(1,normal.X,normal.Z,false,attempts)
			w.target(2,second.X,second.Z,false,attempts)
			w.target(3,target.X,target.Z,true,attempts)
			local closest,arrived,length=math.huge,nil,0
			w.frame=function()
				local p=w.root.Position
				if mode=="jitter" then
					if speed==36 then w.dt=if w.frames%8==6 then 1/15 else 1/60
					elseif speed==65 then w.dt=if w.frames%3==2 then 1/14 else 1/40
					else w.dt=if w.frames%4==0 then 1/10 else 1/30 end
				elseif mode=="close" then
					if speed==36 then w.dt=if w.frames%5==1 then 1/14 else 1/60
					elseif speed==65 then w.dt=if w.frames%3==1 then 1/14 else 1/40
					else w.dt=if w.frames%4==2 then 1/10 else 1/30 end
				end
				local dx,dz=p.X-last.X,p.Z-last.Z
				local n=dx^2+dz^2
				-- Inspect the entire step, not just the two sampled endpoints.
				for _,disk in {normal,second} do
					local f=if n>0 then math.clamp(((disk.X-last.X)*dx+(disk.Z-last.Z)*dz)/n,0,1) else 0
					closest=math.min(closest,math.sqrt((last.X+f*dx-disk.X)^2+(last.Z+f*dz-disk.Z)^2))
				end
				length+=math.sqrt(n)
				if (p.X-target.X)^2+(p.Z-target.Z)^2<=4.2^2 and not arrived then
					arrived=w.now-t w.touch(3)
				end
				last=p
			end
			w.farm()
			assert(arrived and arrived<1.5 and closest>=4.25 and length<40 and w.velocity==V.zero,
				string.format("angle %.1f offset %.2f speed %d min %.3f length %.2f",math.deg(angle),offset,speed,closest,length))
		end
		for i=0,23 do
			for _,off in {0,2.25,4.0} do
				run(math.pi*i/12,off,1/60,4,36)
				run(math.pi*i/12,off,1/14,9,65)
				run(math.pi*i/12,off,1/9,3,95)
			end
		end
		assert(attempts==216)
	end)
end

test("menu enables stand without generic marks or Scorching, then releases it",function(w)
	w.cfg.scorching=false w.cfg.marks=false w.cfg.precise_mark=false
	local set=w.ui()
	set("precise_mark_stand",true)
	assert(w.StationEvent and w.manager.EnabledTasks.overlap)
	station(w,1,16)
	w.frame=function() if w.frames==3 then set("precise",false) end end
	w.farm()
	assert(w.frames==3 and w.velocity==V.zero and not w.manager.EnabledTasks.overlap)
	assert(not w.StationEvent and not w.items.Mark[1] and not w.items.PreciseMark[1])
end)
test("disabling Face Fires from menu releases the gyro and StopDig immediately",function(w)
	local set=w.ui()
	w.flame(1,8,0,9,true) w.aim() assert(w.state.StopDig)
	set("face_fires",false)
	assert(not w.state.StopDig and not w.state.Gyro and w.hum.AutoRotate)
end)
test("switching from BodyGyro to Shift Lock respects original AutoRotate",function(w)
	local set=w.ui()
	w.hum.AutoRotate=false w.flame(1,10,0,4) w.aim()
	set("face_method","Shift Lock")
	assert(not w.state.Gyro and not w.hum.AutoRotate)
end)
for _,group in {{"token","111"},{"tokenlink","1629547638"},{"prioritytoken","1442859163"}} do
	test(group[1].." favors a fresh pickup over turning back to a missed one",function(w)
		local name,icon=group[1],group[2]
		w.token(1,8,icon) w.run(name) assert(w.items.TokensIdMap[1].Misses==1)
		w.token(2,22,icon) w.frame=function() if w.root.Position.X>=20 then w.collect(2) end end
		w.run(name) assert(not w.items.TokensIdMap[2] and w.items.TokensIdMap[1].RetryAt<w.now)
		local minX=w.root.Position.X
		w.token(3,37,icon)
		w.frame=function()
			minX=math.min(minX,w.root.Position.X)
			if w.root.Position.X>=35 then w.collect(3) end
		end
		w.run(name)
		assert(minX>=19 and not w.items.TokensIdMap[3] and w.items.TokensIdMap[1])
		w.frame=function()if w.root.Position.X<10 then w.collect(1) end end
		w.run(name) assert(not w.items.TokensIdMap[1],"an unconfirmed token still gets another chance")
	end)
end

test("new flame packets do not cancel a stand-in-mark approach",function(w)
	w.cfg.precise_mark_stand=true w.cfg.flames=true
	w.cfg.scorching=true w.manager.EnabledTasks.overlap=true
	w.toggleMarks() station(w,1,25)
	w.frame=function()
		if w.frames<12 then w.flame(w.frames,-8,w.frames,10) end
	end
	w.run("overlap")
	assert(not w.ctx.Cancelled2 and w.root.Position.X>18 and w.ctx.SkipFlower)
end)
test("no active Scorching or Farm Fires means no interruption of the flower walk",function(w)
	w.manager.Add("flower",function()return true end,true)
	w.state.Task2=w.manager.Fallback[#w.manager.Fallback]
	w.cfg.scorching=true w.cfg.flames=false w.flame(1,14,0,9)
	assert(not w.ctx.Cancelled2)
	w.buffs["Scorching Star Aura"]={TimerStart=98,Combo=10} w.flame(2,12,0,9)
	assert(w.ctx.Cancelled2)
end)
test("Farm Fires enabled after tracking fires for facing picks up a refresh",function(w)
	w.cfg.scorching=false w.cfg.flames=false w.flame(1,24,0,9)
	assert(not w.manager.EnabledTasks.flames)
	w.cfg.flames=true w.flame(2,24,0,10,true)
	w.farm()
	assert(w.manager.EnabledTasks.flames and w.root.Position.X>=9)
end)
test("cleanup releases only Shift Lock enabled by Face Fires",function(w)
	w.cfg.face_method="Shift Lock" w.flame(1,10,0,8) w.aim()
	assert(w.services.UserInputService.MouseBehavior=="LockCenter")
	w.state.Status=nil w.aim()
	assert(w.services.UserInputService.MouseBehavior=="Default")
end)

print("TOTAL",total,"FAIL",failed)
assert(failed==0)
