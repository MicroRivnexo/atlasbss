-- lune run tests/quest_tokens
local fs, luau = require("@lune/fs"), require("@lune/luau")
local V = require("@lune/roblox").Vector3
local cfg = {quest_enabled=true, quest_pollen=true, quest_blackbear=true, priority_tokens={}}
local field = {TreatToken={}, PriorityToken={}, Token={}, BuffToken={}, ItemToken={}}
local items = {TaskPrioTokens={}, Field={Rose=field}, TokensIdMap={}}
local goals = {}
local npc = {Name="Test",NPC="Black Bear",Tasks={}}
local mods = {
	["@s/types"]={}, ["@s/core/config"]={State=cfg}, ["@s/listeners/state"]={List={},Items=items},
	["@s/movement/field"]={FieldNames={},Find=function()return "Rose" end},
	["@s/remotes/secure_call"]={}, ["@s/services"]={ReplicatedStorage={
		EggTypes={GetChildren=function()return {} end},
		FindFirstChild=function(self,name) return self[name] end,
	}},
	["@s/remotes"]={Events={CollectibleEvent={}}, Cache=function()return {Quests={Active={{Name="Test"}}}} end,
		QuestData={Test=npc}, QuestProgress=function()return goals end},
	["@s/utils/constants/priority/duped"]={}, ["@s/utils/constants/priority/tokens"]={Ability={},Loot={},Treats={}},
	["@s/utils/constants/bear_morph"]={},
}
local fire
local function load(name)
	local src = fs.readFile("src/"..name..".luau"):gsub("%f[%w_]const%s+", "local ")
	return luau.load(src,{debugName=name, environment={
		require=function(k)return assert(mods[k],k) end,
		getconnections=function()return {{Function=function()end}} end,newcclosure=function(f)return f end,
		hookfunction=function(_,f)fire=f return function()end end,
	}})()
end
local quests = load("features/quests")
mods["@s/features/quests"]=quests
load("listeners/functions/tokens")
local total,failed=0,0
local function check(name, honey,treat)
	total+=1
	local ok,err=pcall(function()
		assert(#quests.State.List==0, "passive goal forced a field")
		for id,icon in {"1472135114","2028574353"} do
			fire("Spawn",{Dur=4,Pos=V.zero,ID=id,Icon="rbxassetid://"..icon})
			local wanted=if id==1 then honey else treat
			assert((field.PriorityToken[id]~=nil)==wanted)
			assert((field.TreatToken[id]~=nil)~=wanted)
			fire("Collect",{ID=id})
			assert(not field.PriorityToken[id] and not field.TreatToken[id])
		end
	end)
	if not ok then failed+=1 print("FAIL",name,err) end
end
npc.Tasks={{Type="Collect Tokens",Tag="Honey"},{Type="Collect Tokens",Tag="Treat"}}
goals={{0},{1}} quests.Refresh(true) check("honey",true,false)
goals={{1},{0}} quests.Refresh(true) check("treat",false,true)
goals={{0},{0}} quests.Refresh(true) check("mixed",true,true)
cfg.quest_enabled=false check("disabled",false,false)
cfg.quest_enabled=true npc.Hidden=true quests.Refresh(true) check("hidden",false,false)
npc.Hidden=false cfg.quest_blackbear=false quests.Refresh(true) check("bear off",false,false)
cfg.quest_blackbear=true quests.Refresh(true) quests.Reset() check("reset",false,false)
goals={{1},{1}} quests.Refresh(true) check("complete",false,false)
print("TOTAL",total,"FAIL",failed)
assert(failed==0)
