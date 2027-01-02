const Types = require("@s/types")
const Services = require("@s/services")
const SecureCall = require("@s/remotes/secure_call")

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const Activatables = ReplicatedStorage.Activatables

const Events = ReplicatedStorage.Events
const ClientCall = require(Events).ClientCall

const ClientStatCache = require(ReplicatedStorage.ClientStatCache)
const StatTools2 = require(ReplicatedStorage.StatTools)

const BuffTile = require(ReplicatedStorage.Gui.TileDisplay.BuffTile)
const ClientMonsterTools = require(ReplicatedStorage.ClientMonsterTools)
const LocalPlanters = require(ReplicatedStorage.LocalPlanters).CheckForNearbyHarvestablePlanters
const IsBeesmas = Services.ReplicatedFirst.IsBeesmas.Value

const CameraTools = require(ReplicatedStorage.CameraTools)
const LocalFlyingEntity = require(ReplicatedStorage.LocalFlyingEntity).new

const LocalAnimation = ReplicatedStorage.LocalAnimation
const LocalBees = require(LocalAnimation.LocalBees) :: any

const Quests = require(ReplicatedStorage.Quests)
const NPCs = require(ReplicatedStorage.NPCs)
const GateReqs = {}

const activatables_fns = {
	Hives = require(Activatables.Hives),
	NPCs = require(Activatables.NPCs),
	Runes = if Activatables:FindFirstChild("Runes") then require(Activatables.Runes) else nil,
	Shops = require(Activatables.Shops),
	Toys = require(Activatables.Toys),
}

const Button: Types.ButtonFn = function(kind: string, text: boolean?, ...: unknown): ...unknown
	const action = if text then "ButtonText" else "ButtonEffect"
	return SecureCall(activatables_fns[kind][action], Activatables, ...)
end :: any

const function Cache(): Types.ClientStatCache
	return debug.getupvalue(ClientStatCache.Get, 1)
end

const StatTools: Types.StatTools = setmetatable({}, {
	__index = function(_, name: string)
		return function(data: Types.ClientStatCache?, ...: unknown): ...unknown
			const fn = (StatTools2 :: any)[name]
			return SecureCall(fn, ReplicatedStorage.ClientStatCache, data or Cache(), ...)
		end
	end,
}) :: any

const Event: Types.Events = setmetatable({}, {
	__index = function(_, name: string)
		return function(...: unknown): ...unknown
			return SecureCall(ClientCall, ReplicatedStorage.ClientStatTools, name, ...)
		end
	end,
}) :: any

const buffs = debug.getupvalue(BuffTile.GetBuffTile, 1).TilesByTag
const buffs_permanent = debug.getupvalue(BuffTile.GetBuffTile, 2).TilesByTag

const function GetBuffInfo(name: string, permanent: boolean?): (number?, number?)
	if permanent then
		const tile = buffs_permanent[name]
		if tile then
			return tile.TimerStart, tile.Combo
		end
	else
		const tile = buffs[name]
		if tile then
			return tile.TimerStart, tile.Combo
		end
	end
	return nil, nil
end

const function GetBuffTile(name: string): Types.BuffTile?
	return buffs[name]
end

const function IsPlayerFrozen(): boolean
	return CameraTools.PlayerFrozen
end

const function IsGateOpen(gate_name: string, data: Types.ClientStatCache): boolean
	local reqs = GateReqs[gate_name]
	if not reqs then
		const gate = workspace.Toys:FindFirstChild(gate_name)
		const module = if gate then gate:FindFirstChild("HideRequirements") else nil

		if module then
			const stat_reqs = require(module) :: { Types.StatReq }

			reqs = stat_reqs
			GateReqs[gate_name] = stat_reqs
		end
	end

	if reqs then
		return StatTools.CheckReqs(data, reqs)
	end
	return false
end

const function parse_timer_text(text: string): number?
	const h, m, s = string.match(text, "(%d+):(%d+):(%d+)")
	if h and m and s then
		return (tonumber(h) or 0) * 3600 + (tonumber(m) or 0) * 60 + (tonumber(s) or 0)
	end

	const m2, s2 = string.match(text, "(%d+):(%d+)")
	if m2 and s2 then
		return (tonumber(m2) or 0) * 60 + (tonumber(s2) or 0)
	end

	return nil
end

const function get_spawner_gui_cooldown(mob: string): number?
	const spawners = workspace:FindFirstChild("MonsterSpawners")
	const spawner = if spawners then spawners:FindFirstChild(mob) else nil
	if not spawner then
		return nil
	end

	for _, desc in spawner:GetDescendants() do
		if desc:IsA("TextLabel") and desc.Visible then
			const parsed = parse_timer_text(desc.Text)
			if parsed and parsed > 0 then
				return parsed
			end
		end
	end

	return nil
end

const function GetMobCooldown(mob: string): number?
	const gui_cd = get_spawner_gui_cooldown(mob)
	if gui_cd then
		return gui_cd
	end

	const cooldown = SecureCall(
		ClientMonsterTools.GetSpawnerCooldown,
		ReplicatedStorage.ClientScripts.Listeners.MonsterListener,
		mob
	)

	if not cooldown then
		return nil
	end

	const last = Cache().MonsterTimes[mob]
	if type(last) ~= "number" then
		return 0
	end

	return math.max(0, cooldown - (workspace:GetServerTimeNow() - last))
end

const function IsMobReady(mob: string): boolean
	const remaining = GetMobCooldown(mob)
	return remaining ~= nil and remaining <= 0
end

const function QuestProgress(
	tasks: index<Types.Quest, "Tasks">,
	data: Types.ClientStatCache,
	start_values: { number }?
): { [number]: { number } }
	-- GetProgression may update its start values and signal completion if given a quest name.
	return SecureCall(
		Quests.GetProgression,
		ReplicatedStorage.Quests,
		Quests,
		tasks,
		data,
		if start_values then table.clone(start_values) else nil
	)
end

const function GetNextEventPhase(name: string, data: Types.ClientStatCache): (number?, string?)
	return SecureCall(NPCs.GetNextEventPhase, ReplicatedStorage.NPCs, name, data)
end

const function ResolveOverrideEvent(name: string): (Types.NpcOverrideEvent?, string?)
	return SecureCall(NPCs.ResolveOverrideEvent, ReplicatedStorage.NPCs, name)
end

const function GetPlanters(): { Types.Planter }
	return debug.getupvalue(LocalPlanters, 1)
end

const function CreateLocalFlyingEntity(
	id: number,
	pos: Vector3?,
	facing: Vector3?,
	data: Types.EntityData
): Types.Entity
	return SecureCall(LocalFlyingEntity, ReplicatedStorage.LocalFlyingEntity, id, pos, facing, data)
end

return {
	SecureCall = SecureCall,
	IsBeesmas = IsBeesmas,
	Events = Events,

	Button = Button,
	Cache = Cache,
	StatTools = StatTools,
	Event = Event,

	GetBuffInfo = GetBuffInfo,
	GetBuffTile = GetBuffTile,

	IsPlayerFrozen = IsPlayerFrozen,
	IsGateOpen = IsGateOpen,
	IsMobReady = IsMobReady,
	GetMobCooldown = GetMobCooldown,

	--for rbc mobs
	LocalAnimation = LocalAnimation,
	CreateLocalFlyingEntity = CreateLocalFlyingEntity,
	FlyingEntitiesByID = debug.getupvalue(require(ReplicatedStorage.LocalFlyingEntity).new, 1),

	--for planters
	GetPlanters = GetPlanters,
	PlanterTypes = debug.getupvalue(require(ReplicatedStorage.PlanterTypes).GetTypes, 1) :: Types.PlanterTypes,

	--for autodig
	LocalCollect = require(ReplicatedStorage.Collectors.LocalCollect),

	--for .PlayerFrozen and .DisablePlayerMovement()
	CameraTools = require(ReplicatedStorage.CameraTools),

	--for getting scene upvalue
	CameraCutScenes = require(ReplicatedStorage.CameraTools.CameraCutScenes).ZoomDisplay,

	--for getting game upvalue
	MemoryMatchManager = require(ReplicatedStorage.MemoryMatchManager).SetActiveGame,
	MemoryMatchGameTypes = require(ReplicatedStorage.MemoryMatchGameTypes),

	--for stickers
	StickerTypes = debug.getupvalue(require(ReplicatedStorage.Stickers.StickerTypes).GetTypes, 1) :: Types.Stickers,
	HiddenStickers = (function(): { Types.HiddenSticker }
		const ok, res = pcall(function()
			return debug.getupvalue(require(ReplicatedStorage.Stickers.HiddenStickers).ClientInit, 1)
		end)
		return if ok and type(res) == "table" then res else {}
	end)(),

	--for IsAnimating upvalue
	StickerPrinterAnimator = require(ReplicatedStorage.Stickers.StickerPrinters.StickerPrinterAnimator),

	--for making types
	--StatReqs = debug.getupvalue(require(ReplicatedStorage.StatReqs).Get, 1) :: Types.StatReqs,

	EggTypes = debug.getupvalue(require(ReplicatedStorage.EggTypes).Get, 1) :: Types.EggTypes,

	--for quests
	Collectors = debug.getupvalue(require(ReplicatedStorage.Collectors).Get, 1) :: Types.Collectors,
	NPCData = debug.getupvalue(NPCs.Get, 1) :: Types.Npcs,
	QuestData = debug.getupvalue(Quests.Get, 1) :: Types.Quests,

	GetNextEventPhase = GetNextEventPhase,
	ResolveOverrideEvent = ResolveOverrideEvent,
	QuestProgress = QuestProgress,

	--for antilag
	LocalBees = LocalBees,
	UpdateFieldBoostParticles = require(ReplicatedStorage.LocalFlowerTools).UpdateFieldBoostParticles,
}
