-- Run from the repository root with "lune run tests/dashboard". No network or Roblox required.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local json = require("@lune/serde")

local function make(both)
	local w = { now = 0, calls = {}, notices = {}, jobs = {}, responses = {} }
	local function spawn(fn, ...)
		local co = if type(fn) == "thread" then fn else coroutine.create(fn)
		local ok, err = coroutine.resume(co, ...)
		assert(ok, err)
		return co
	end
	local state = {
		Active = true, ActiveConfig = "test",
		Notify = function(a,b) table.insert(w.notices, a .. b) end,
	}
	local tasks = {
		Add = function(id, fn) w.jobs[id] = spawn(fn) end,
		Cancel = function(id) w.jobs[id] = nil end,
		Get = function(id) return w.jobs[id] end,
	}
	w.data = {
		Eggs = {Ticket=20, RoyalJelly=3, Internal=999, Zero=0},
		Honeycomb = {x2={y3={Type="Digital",Lvl=12,Traits={"Gifted"}}}},
		MiscInfo = {DBDrives={Counts={2,3,4,5}}},
		Stickers = {Stack={IDs={23}}},
		Quests = {Active={{Name="RoboBearXmas26", StartValues={0}}}},
		Totals = {QuestPoolCounts={["Brown Bear 2"]=10}},
		Secret = "DO_NOT_FORWARD_CACHE",
	}
	local player = {UserId=123, Name="Sample",CoreStats={Honey={Value=1200}}}
	local remotes = {
		Cache = function() return w.data end,
		SecureCall = function(fn,_,...) return fn(...) end,
		EggTypes = {Ticket={DisplayName="Ticket"},RoyalJelly={DisplayName="Royal Jelly"}, Zero={DisplayName="Empty"}},
		StickerTypes = {Barcode={Name="Barcode",ID=23,CosmeticType="Sticker"}, Blue={Name="Blue",ID=24,CosmeticType="Hive Skin"}},
		GetPlanters = function() return {{Type="Paper",Active=true,Pos=1,GrowthPercent=.75}} end,
		PlanterTypes = {Paper={DisplayName="Paper Planter"}},
		QuestData = {RoboBearXmas26={Name="RoboBearXmas26",DisplayName="Party Cake",NPC="Robo Bear",Theme="Xmas",Tasks={{Type="Collect Goo"}}}},
		QuestProgress = function() return {{.5,50,100}} end,
	}
	local modules = {
		["@s/types"]={}, ["@s/state"]=state, ["@s/remotes"]=remotes, ["@s/core/tasks"]=tasks,
		["@s/services"]={LocalPlayer=player, HttpService={JSONEncode=function(_,v) return json.encode("json",v) end,JSONDecode=function(_,v) return json.decode("json",v) end}},
		["@s/test_badges"]={
			GetSets=function() return {Goo={}} end,
			GetSetData=function(key) assert(key=="Goo") return {LastTier=2,CurrentAmount=125,GoalAmount=300} end,
		},
		["@s/utils/autoload"]={},["@s/movement/field"]={Find=function() return "Rose Field" end,FieldNames={}},
		["@s/features/planters"]={GetNectarHours=function(n) return if n=="Comforting" then 2 else 0 end},
	}
	modules["@s/services"].ReplicatedStorage={Badges="@s/test_badges"}
	local env = {
		os={clock=function() return w.now end,time=function() return math.floor(w.now) end},
		task={spawn=spawn,wait=coroutine.yield,delay=function() return coroutine.create(function()end) end,cancel=function() end},
		workspace={GetServerTimeNow=function() return w.now end},
		setclipboard=function(text) w.clip=text end,
		isfolder=function() return true end,
		writefile=function(_,body) w.saved=body end,
		request=function(r)
			assert(r.Url:sub(1,24)=="https://api.gumtune.net/", "unexpected host")
			table.insert(w.calls,r)
			if w.onSend then w.onSend(#w.calls) end
			local status = table.remove(w.responses,1) or 200
			if status == -1 then error("sensitive:"..r.Headers["X-API-Key"]) end
			return {StatusCode=status, Success=status>=200 and status<300, Body="sensitive:"..r.Headers["X-API-Key"]}
		end,
	}
	local function load(name)
		if modules[name] then return modules[name] end
		assert(name:sub(1,3)=="@s/",name)
		local path="src/"..name:sub(4)..".luau"
		if not fs.isFile(path) then path="src/"..name:sub(4).."/init.luau" end
		local src=fs.readFile(path):gsub("%f[%w_]const%s+", "local ")
		local result=luau.load(src,{environment=env,debugName=path})()
		modules[name]=result
		return result
	end
	env.require=load
	if both then
		env.http_request=env.request
		env.request=function() return {Success=false,StatusCode=401} end
	end
	w.c=load("@s/core/config")
	load("@s/ui_config_actions/8.webhook")
	w.dashboard=modules["@s/integrations/dashboard"]
	w.schema=load("@s/ui_schema/8.webhook")
	w.c.GenerateDefaults({w.schema})
	w.utils=load("@s/utils/config")
	w.c.GetEvents("dashboard_status").Update=function(text) w.status=text table.insert(w.notices,text) end
	w.state,w.player,w.remotes=state,player,remotes
	function w.start()
		w.c.Set("dashboard_key","local-test-key")
		w.c.Set("dashboard",true)
	end
	function w.step(t)
		w.now+=t
		local co=assert(w.jobs.dashboard)
		spawn(co)
	end
	function w.get(path)
		for _,req in w.calls do
			if req.Url=="https://api.gumtune.net/"..path then
				return if req.Body then json.decode("json",req.Body) else req
			end
		end
		error("missing "..path.." ("..#w.calls.." requests)")
	end
	return w
end

local total,failed=0,0
local function test(label,fn)
	total+=1
	local ok,err=pcall(function() fn(make()) end)
	if not ok then failed+=1 print("FAIL",label,err) else print("PASS",label) end
end

test("copy link without sending",function(w)
	w.c.RunAction("dashboard_copy")
	assert(w.clip=="https://gumtune.net/" and #w.calls==0)
end)
test("disabled or missing key never sends",function(w)
	w.c.RunAction("dashboard_sync")
	w.c.Set("dashboard",true)
	assert(not w.c.State.dashboard and #w.calls==0)
end)
test("header injection rejected",function(w)
	w.c.Set("dashboard_key","bad\r\nX-API-Key: extra")
	w.c.Set("dashboard",true)
	assert(not w.c.State.dashboard and #w.calls==0)
end)
test("explicit enable and account check",function(w)
	w.start()
	assert(w.get("accounts/123").Method=="GET" and #w.calls==5)
	for _,r in w.calls do
		assert(r.Headers["X-API-Key"]=="local-test-key")
		assert(not (r.Body or ""):find("local%-test%-key") and not (r.Body or ""):find("DO_NOT_FORWARD_CACHE"))
	end
	assert(w.status:find("Synced"))
end)
test("404 creates account exactly once and accepts 201 / 204",function(w)
	w.responses={404,201,204,204,204,204}
	w.start()
	assert(w.get("accounts").roblox_account_name=="Sample" and #w.calls==6 and w.status:find("Synced"))
end)
for _,code in {403,429,500,302,-1} do
	test("no registration on "..code,function(w)
		w.responses={code}
		w.start()
		assert(#w.calls==1 and w.status and not w.status:find("Synced"))
		assert(not table.concat(w.notices):find("local%-test%-key"))
	end)
end
test("macro stats and quest data",function(w)
	w.start()
	local s=w.get("macro-stats")
	assert(s.roblox_account_id=="123" and s.honey==1200 and s.honey_per_hour==0)
	assert(s.nectar_comforting_seconds==7200 and s.planter_states[1].percent_complete==75)
	assert(s.quests.quests_list[1].nodes[1].goal==100 and s.quests.quests_list[1].is_beesmas)
	assert(s.quests_completed["Brown Bear"]==10)
end)
test("inventory hive and stack",function(w)
	w.start()
	local i=w.get("inventory").inventory
	assert(i.Ticket==20 and i["Royal Jelly"]==3 and i.Internal==nil and i.Empty==nil)
	local b=w.get("hive-state").slots[1]
	assert(b.x==2 and b.y==3 and b.is_gifted and b.level==12 and b.drives[2].count==3)
	local stacked={}
	for _,s in w.get("sticker-index").stickers do stacked[s.name]=s.stacked end
	assert(stacked.Barcode==true and stacked.Blue==false)
end)
test("periodic refresh uses baseline and tracks spent inventory",function(w)
	w.start()
	w.player.CoreStats.Honey.Value+=240
	w.data.Eggs.Ticket=nil
	table.clear(w.calls)
	w.step(239)
	assert(#w.calls==0)
	w.step(1)
	assert(w.get("macro-stats").honey_per_hour==3600 and w.get("inventory").changes.Ticket==-20)
end)
test("manual refresh has cooldown",function(w)
	w.start()
	w.c.RunAction("dashboard_sync")
	assert(#w.calls==5)
	w.now=30
	w.c.RunAction("dashboard_sync")
	assert(#w.calls>5)
end)
test("disable during GET cancels follow-up HTTP",function(w)
	w.onSend=function() w.c.Set("dashboard",false) end
	w.start()
	assert(#w.calls==1 and not w.c.State.dashboard)
end)
test("key rotation or profile switch blocks stale sync",function(w)
	w.onSend=function() w.c.Set("dashboard_key","replacement") end
	w.start()
	assert(#w.calls==1 and not w.c.State.dashboard)
end)
test("load profile disables and does not auto-arm",function(w)
	w.start()
	assert(w.utils.ImportJSON('{"dashboard":true,"dashboard_key":"replaced"}',"new"))
	assert(not w.c.State.dashboard and not w.jobs.dashboard and #w.calls==5)
end)
test("public config cannot enable or export",function(w)
	w.c.Set("dashboard_key","local-test-key")
	assert(w.utils.ImportJSON('{"dashboard":true,"dashboard_key":"replaced"}'))
	assert(not w.c.State.dashboard and w.c.State.dashboard_key=="local-test-key" and #w.calls==0)
	assert(not w.c.Export():find("dashboard"))
end)
test("overlap ignored",function(w)
	w.onSend=function(n) if n==1 then w.now=30 w.c.RunAction("dashboard_sync") end end
	w.start()
	assert(#w.calls==5)
end)
test("rate limit blocks forced retries",function(w)
	w.responses={429}
	w.start()
	w.now=30
	w.c.RunAction("dashboard_sync")
	assert(#w.calls==1)
end)
test("no misleading success after partial failure",function(w)
	w.responses={200,200,500}
	w.start()
	assert(w.status:find("500") and not w.status:find("Synced"))
end)
test("no request after UI unload",function(w)
	w.start()
	w.state.Active=false
	w.step(240)
	assert(#w.calls==5)
end)
test("no destructive empty snapshots when cache is missing",function(w)
	w.data.Honeycomb=nil w.data.Stickers=nil w.data.Eggs=nil
	w.start()
	assert(#w.calls==2 and w.get("macro-stats"))
end)
test("disconnect sends only one generic status without raw game messages",function(w)
	w.start()
	local dashboard=w.dashboard
	dashboard.Disconnect()
	dashboard.Disconnect()
	assert(#w.calls==6 and w.get("logs/batch_new").logs[1].content=="Disconnected")
end)
test("authentication loss while posting disables immediately",function(w)
	w.responses={200,403}
	w.start()
	assert(not w.c.State.dashboard and #w.calls==2 and w.status:find("403"))
end)
test("profile stores key but never stores authorization",function(w)
	w.start()
	local saved=json.decode("json",w.c.Export(true))
	assert(saved.dashboard_key=="local-test-key" and saved.dashboard==false)
	assert(w.utils.ImportJSON(w.c.Export(true),"reloaded"))
	assert(not w.c.State.dashboard and not w.jobs.dashboard and #w.calls==5)
	assert(not w.c.Export():find("dashboard"))
end)
test("old profile never starts a connection when loaded",function(w)
	assert(w.utils.ImportJSON('{"dashboard":true,"dashboard_key":"profile-key"}',"legacy"))
	assert(#w.calls==0 and not w.c.State.dashboard and not w.jobs.dashboard)
	assert(w.c.State.dashboard_key=="profile-key")
end)
test("auto-enabled config cannot remove user consent",function(w)
	local found=false
	for _,folder in w.schema.Children do for _,item in folder.Children do
		if item.ID=="dashboard" then
			found=true
			assert(item.Default==false and item.Options.ConfirmOn=="Enable" and item.Options.Confirm:find("gumtune.net",1,true))
		end
	end end
	assert(found)
end)
test("badge tier and amount",function(w)
	w.start()
	local b=w.get("macro-stats").badges[1]
	assert(b.name=="Goo" and b.tier=="Hotshot" and b.value==125 and b.goal==300)
end)
test("old in-flight sync cannot send after a stop and restart",function(w)
	w.onSend=function(n)
		if n==1 then w.c.Set("dashboard",false) w.start() end
	end
	w.start()
	assert(#w.calls==6 and w.c.State.dashboard and w.status:find("Synced"))
end)
test("429 stays in effect across disable and re-enable",function(w)
	w.responses={429}
	w.start()
	w.c.Set("dashboard",false)
	w.start()
	assert(#w.calls==1)
	w.step(240)
	assert(#w.calls==6)
end)
test("error message survives a premature retry",function(w)
	w.responses={200,500}
	w.start()
	w.c.RunAction("dashboard_sync")
	assert(w.status:find("500") and #w.calls==2)
end)
test("503 at account creation cannot publish stats",function(w)
	w.responses={404,503}
	w.start()
	assert(#w.calls==2 and w.status:find("503"))
end)
test("prefer legacy HTTP function when both exist",function()
	local w=make(true)
	w.start()
	assert(#w.calls==5 and w.status:find("Synced"))
end)
test("legacy GET sends just API header and POST carries JSON",function(w)
	w.start()
	local r=w.calls[1]
	assert(r.Method=="GET" and r.Body==nil and r.Headers["Content-Type"]==nil)
	assert(r.Headers["X-API-Key"]=="local-test-key")
	assert(w.calls[2].Headers["Content-Type"]=="application/json")
end)
test("401 on lookup tries one authenticated registration and stops if refused",function(w)
	w.responses={401,401}
	w.start()
	assert(#w.calls==2 and not w.c.State.dashboard and w.status:find("POST accounts") and w.status:find("401"))
end)
test("401 on stats is distinct from lookup failure",function(w)
	w.responses={200,401}
	w.start()
	assert(#w.calls==2 and w.status:find("POST macro%-stats") and w.status:find("401"))
end)
test("401 on registration names the POST without exposing credentials",function(w)
	w.responses={404,401}
	w.start()
	assert(#w.calls==2 and w.status:find("POST accounts") and not w.status:find("local%-test%-key"))
end)
test("default connection registers once on 401 and syncs only after acceptance",function(w)
    w.responses={401,201,200,200,200,200}
    w.c.Set("dashboard_key","local-test-key")
    w.c.Set("dashboard",true)
    assert(#w.calls==6 and w.get("accounts").roblox_account_id=="123" and w.status:find("Synced"))
    assert(w.calls[2].Headers["X-API-Key"]=="local-test-key")
end)
test("default connection never sends stats after registration rejects authorization",function(w)
    w.responses={401,401}
    w.c.Set("dashboard_key","local-test-key")
    w.c.Set("dashboard",true)
    assert(#w.calls==2 and not w.c.State.dashboard and w.status:find("POST accounts"))
    w.c.RunAction("dashboard_sync")
    assert(#w.calls==2)
end)
test("default connection never tries registration on a forbidden lookup",function(w)
    w.responses={403}
    w.c.Set("dashboard_key","local-test-key")
    w.c.Set("dashboard",true)
    assert(#w.calls==1 and not w.c.State.dashboard and w.status:find("403"))
end)
test("profile load cannot authorize default registration",function(w)
    w.c.Set("dashboard_key","local-test-key")
    assert(w.utils.ImportJSON('{"dashboard":true}',"new"))
    assert(not w.c.State.dashboard and #w.calls==0)
end)
test("default registration cannot occur with missing key",function(w)
    w.c.Set("dashboard",true)
    assert(not w.c.State.dashboard and #w.calls==0)
end)
print("TOTAL",total,"FAIL",failed)
assert(failed==0)
