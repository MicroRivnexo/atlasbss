-- Offline regression tests for the real conversion task. No game/network calls.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local V = require("@lune/roblox").Vector3
local source = fs.readFile(process.args[1] or "src/tasks/farm/1.convert.luau"):gsub("%f[%w_]const%s+", "local ")
local warning = "Convert paused 30s: no progress at hive"
local function noop() end
local function run(mode)
    local t, moves, warnings = 0, 0, {}
    local context, callback = {}, nil
    local cfg = {autofarm=true,convert_honey=true,convert_honey_at=100,convert_balloon=mode=="balloon"}
    local hive = {Phase={Value=if mode=="idle" then "Idle" else "Converting"},Platform={Value={}}}
    local player = {CoreStats={Pollen={Value=100},Capacity={Value=100},Honey={Value=1000}},Honeycomb={Value=hive},SpawnPos={Value={Position=V.zero}}}
    local data = {Eggs={},PlayerActiveTimes={}}
    if mode=="balloon" then data.HiveBalloon={Pollen=5000} end
    local state = {ActiveConfig="test",Context=context,Root={Position=V.zero},Humanoid={Health=100},Character={FindFirstChild=noop},Console={Warn=function(s) table.insert(warnings,s) end,Status=noop,Error=noop}}
    local function move()
        moves+=1
        if mode=="active" or mode=="idle" or mode=="balloon" or mode=="swap" then player.CoreStats.Honey.Value+=500 end
        if mode=="balloon" then data.HiveBalloon.Pollen=if moves%2==0 then 10000 else 5000 end
        if mode=="drain" then player.CoreStats.Pollen.Value-=1 end
        if mode=="swap" then player.Honeycomb.Value={Phase={Value="Converting"},Platform={Value={}}} end
        if moves>=40 then context.Cancelled=true end
        return true
    end
    local mods = {
        ["@s/types"]={},["@s/state"]=state,["@s/core/config"]={State=cfg,OnChange=noop},
        ["@s/core/manager"]={Add=function(_,fn) callback=fn end,EnabledTasks={},Priorities={}},
        ["@s/remotes"]={Cache=function() return data end,GetBuffInfo=noop,GetBuffTile=noop,Button=noop,Event={}},
        ["@s/movement/shops"]={},["@s/features/materials"]={Run=noop},["@s/movement/field"]={Find=noop},
        ["@s/features/equipment"]={Equip=function() return true end},["@s/movement"]={Move=move},["@s/tasks/main/25.wreath"]={Ready=function() return false end},
        ["@s/services"]={LocalPlayer=player,RunService={Heartbeat={Wait=function()t+=1;return 1 end}},WaitWhile=function(_,sec)t+=sec;return false end},
    }
    luau.load(source,{environment={require=function(p)return assert(mods[p],p)end,workspace={GetServerTimeNow=function()return t end},os={clock=function()return t end},task={wait=noop}}})()
    assert(callback)
    callback(context)
    return table.find(warnings,warning)~=nil,moves
end
local failed=0
for _,case in {{"active",false},{"balloon",false},{"drain",false},{"stall",true},{"idle",true},{"swap",true}} do
    local ok,err=pcall(function()
        local stalled,moves=run(case[1])
        assert(stalled==case[2],`expected stall={case[2]}, got {stalled} after {moves} samples`)
        assert(if stalled then moves<40 else moves==40)
    end)
    if ok then print("PASS",case[1]) else failed+=1; print("FAIL",case[1],err) end
end
print(`TOTAL {6-failed}/6`)
if failed>0 then process.exit(1) end
