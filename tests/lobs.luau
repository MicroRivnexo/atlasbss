-- lune run tests/lobs
local fs,luau=require("@lune/fs"),require("@lune/luau")
local V=require("@lune/roblox").Vector3
local function world()
 local w={t=10,cancels=0,moves={},wait=0,originals=0}
 local items={Lob={}}
 local cfg={lobs=true,lobs_inspire=true,lobs_white_boost=true,lobs_focus=true}
 local state={Context={},Root={Position=V.zero},Humanoid={WalkSpeed=16},FieldName="Rose Field"}
 local manager={EnabledTasks={},CancelTask2=function()w.cancels+=1 end,Add=function(_,fn)w.run=fn end}
 local function node(t) t.FindFirstChild=function(self,k)return self[k]end return t end
 local bomb=node({Icon={Texture="rbxassetid://101"},IconPlus={Texture="rbxassetid://102"}})
 local storage=node({Collectibles=node({PollenBomb=bomb})})
 local mods={
  ["@s/types"]={},["@s/state"]=state,["@s/core/manager"]=manager,["@s/core/config"]={State=cfg,Values=cfg,OnChange=function()end},
  ["@s/remotes"]={Events={LocalFX={OnClientEvent={}}}},["@s/listeners/state"]={List={},Items=items},
  ["@s/features/puffshrooms"]={},["@s/movement/field"]={Find=function(p)return if p.Z>40 then "Other" else "Rose Field" end},
  ["@s/utils/hit"]=function()return w.hit end,
  ["@s/services"]={ReplicatedStorage=storage,WaitWhile=function(f,dt)
   local stop=w.t+dt
   while f() and w.t<stop do w.t+=.02 w.wait+=.02 if w.tick then w.tick() end end
  end},
  ["@s/movement"]={FarmParticle=function(pos,...)
   table.insert(w.moves,pos.X) if w.move then return w.move(...) end return true end},
 }
 local env={Vector3=V,os={clock=function()return w.t end},workspace={GetServerTimeNow=function()return w.t end},
  getconnections=function()return {{Function=function()end}} end,newcclosure=function(f)return f end,
  hookfunction=function(_,f)w.fire=f return function()w.originals+=1 end end}
 local function load(name)
  if mods[name] then return mods[name] end
  local code=fs.readFile("src/"..name:sub(4)..".luau"):gsub("%f[%w_]const%s+","local ")
  mods[name]=luau.load(code,{debugName=name,environment=env})() or true
  return mods[name]
 end
 env.require=load
 load("@s/listeners/functions/particles") load("@s/tasks/farm/check_range") load("@s/tasks/farm/particles/24.lobs")
 w.cfg,w.bucket,w.state=cfg,items.Lob,state
 function w.spawn(id,x,icon,life,color)
  w.fire("Lob",{ID=id,Start=V.new(0,3,0),Goal=V.new(x,0,0),Icon=icon or "rbxassetid://2000457501",FlightTime=life or 2,IconColor=color})
 end
 return w
end
local n,failed=0,0
local function test(name,fn)
 n+=1 local ok,e=pcall(function()fn(world())end)
 if not ok then failed+=1 end print(if ok then "PASS" else "FAIL",name,e or "")
end
test("unknown icon never interrupts",function(w)w.spawn(1,2,"") assert(w.cancels==0 and not next(w.bucket) and w.originals==1)end)
test("disabled type never interrupts",function(w)w.cfg.lobs_inspire=false w.spawn(1,2) assert(w.cancels==0)end)
test("global off drops queued lobs",function(w)w.spawn(1,2) w.cfg.lobs=false w.run({}) assert(#w.moves==0 and not next(w.bucket))end)
test("alias URL",function(w)w.spawn(1,5,"rbxassetid://3877732821") w.run({}) assert(w.moves[1]==5)end)
test("expired before receipt",function(w)w.spawn(1,3,nil,-1) assert(w.cancels==0 and not next(w.bucket))end)
test("unreachable cannot interrupt",function(w)w.spawn(1,50,nil,.4) w.run({}) assert(w.cancels==0 and #w.moves==0)end)
test("time bound on wait",function(w)w.spawn(1,1,nil,.2) w.run({}) assert(w.wait<=.23 and not next(w.bucket))end)
test("caught while moving permits next task",function(w)w.spawn(1,1) w.move=function()w.fire("Lob",{Caught=1})return false end assert(w.run({}) and w.wait==0)end)
test("new position after bounce",function(w)w.spawn(1,3) w.fire("Lob",{Bounce=1,Pos=V.zero,Velocity=V.new(7,5,0),Gravity=10,FloorY=0})w.run({})assert(w.moves[1]==7)end)
for _,mode in {"late","caught","expired","reused"} do
 test("post landing bounce "..mode,function(w)
  w.spawn(1,1,nil,.2) w.run({}) assert(not next(w.bucket))
  w.t+=if mode=="expired" then 1.5 else .1
  if mode=="caught" then w.fire("Lob",{Caught=1}) end
  if mode=="reused" then w.spawn(1,2,"unknown") end
  w.fire("Lob",{Bounce=1,Pos=V.zero,Velocity=V.new(7,5,0),Gravity=10,FloorY=0})
  assert((w.bucket[1]~=nil)==(mode=="late"))
 end)
end
test("priority before distance",function(w)w.cfg.lobs_focus_prio=3 w.spawn(1,1) w.spawn(2,7,"rbxassetid://1629649299") w.run({})assert(w.moves[1]==7)end)
test("range and danger",function(w)w.spawn(1,9)w.run({Origin=V.zero,Range=3})w.hit=true w.run({Avoid={}})assert(#w.moves==0)end)
test("same ID replaced while waiting",function(w)w.spawn(1,1) w.tick=function()w.tick=nil w.spawn(1,4)end w.run({})assert(w.wait<.1 and w.bucket[1].Pos.X==4)end)
for _,name in {"red","blue","buzz"} do
 for _,plus in {"","+"} do
  test(name.." bomb"..plus,function(w)
   w.cfg["lobs_"..name.."_bomb"..plus]=true
   local colors={red={R=.97,G=.28,B=.16},blue={R=.27,G=.49,B=.98},buzz={R=.98,G=.98,B=.98}}
   w.spawn(1,6,if plus=="" then "rbxassetid://101" else "rbxassetid://102",2,colors[name])
   w.run({})assert(w.moves[1]==6)
  end)
 end
end
print("TOTAL",n,"FAIL",failed)assert(failed==0)
