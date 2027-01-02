const Types = require("@s/types")
const Manager = require("@s/core/manager")
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Services = require("@s/services")
const Player = Services.LocalPlayer
const Context = State.Context

const Field = require("@s/movement/field")
const FieldNames = Field.FieldNames
const FindField = Field.Find
const GetBuffInfo = require("@s/remotes").GetBuffInfo

const StateHooks = require("@s/listeners/state")
const Hooks = StateHooks.List
const Items = StateHooks.Items

const Puffshrooms = require("@s/features/puffshrooms")
const ShouldYieldTokens = require("@s/tasks/farm/falling/should_yield_tokens")
const EnabledTasks = Manager.EnabledTasks
const CancelTask1 = Manager.CancelTask1
const CancelTask2 = Manager.CancelTask2

const Showers = Items.Shower
const Lobs = Items.Lob
const LobTracker = require("@s/features/lobs")
const Bubbles = Items.Bubble
const CogSaws = Items.CogSaw
const Flames = Items.Flame

const CrabCoconuts = Items.CrabCoconut
const ComboCoconuts = Items.ComboCoconut
const Coconuts = Items.Coconut

const Precise = Items.Precise
const PreciseGroup = Items.PreciseGroup
const PreciseCollected = Items.PreciseCollected
const game_config = Services.ReplicatedStorage:FindFirstChild("Config")
const beam_duration = if game_config then game_config:FindFirstChild("TargetPracticeBeamDur") :: NumberValue? else nil
const active_precise_waves: { [number]: { Key: number, Field: string, End: number, Count: number, HasMark: boolean } } = {}
local precise_wave_seq = 0
local next_wave_cleanup = 0

const Fields = Items.Field
const server_time = workspace.ServerTime
const clock = os.clock

const Events = require("@s/remotes").Events
const func = getconnections(Events.LocalFX.OnClientEvent)[1].Function
local original: (...unknown) -> ...unknown

const IGNORED = {
	AquaWave = true,
	BeamShot = true,
	BubbleBloatCollect = true,
	CCRocket = true,
	CCRocketCrosshairs = true,
	CCRocketCrosshairsOld = true,
	DiamondDrain = true,
	EggShield = true,
	FallingCoal = true,
	FallingSnowflake = true,
	FieldRectPulses = true,
	GoldenRake = true,
	Gummyball = true,
	GummyStar = true,
	HoneyHammer = true,
	InspireStar = true,
	JellyBeanToss = true,
	KickableCoconut = true,
	KickedComboCoconut = true,
	MechsquitoShot = true,
	OrbExplode = true,
	PartyPopper = true,
	PetalShuriken = true,
	PopStar = true,
	PorcelainDipperAbility = true,
	["Precise Shot"] = true,
	RectPulse = true,
	RingPulse = true,
	ScorchingStar = true,
	SnowballThrow = true,
	SnowflakeBreeze = true,
	SpitBubble = true,
	SpotlightBeam = true,
	StarShowerGuide = true,
	StickerTokenBeam = true,
	SweepArch = true,
	WaterRipple = true,
}
--todo check these
--MarkMeter
--ScreenShake
--SlotSwap

--FieldStar = true,
--IceCube = true,

const function is_hidden(name: string): boolean
	return StateConfig.hide_particles and not StateConfig.hide_particles_bl[name]
end

const function on_event(name: string, t: unknown): ...unknown
	if name == "FallingStar" or name == "BeesmasLightsFallingStar" then
		const data = t :: Types.ShowerEventData

		if data.Target == Player and StateConfig.showers then
			const now = clock()
			Showers[data.Pos] = {
				Start = now,
				End = now + 2,
			}

			EnabledTasks.showers = true
			const field = State.FieldName or FindField(data.Pos)
			if not (field and ShouldYieldTokens(Context, field)) then
				CancelTask2("showers")
			end
		end

		if is_hidden("Showers") then
			return
		end
	elseif name == "PluckedPetal" then
		const data = t :: Types.PetalEventData

		if (StateConfig.petals or StateConfig.quest_petals) and FieldNames[data.ZoneName] then
			local bucket = Fields[data.ZoneName] :: Types.FieldBucket
			bucket.Petal[data.GoalPos] = {
				End = clock() + data.Duration,
				Color = data.Color,
			}

			EnabledTasks.petals = true
			if data.ZoneName == State.FieldName then
				CancelTask2("petals")
			end
		end

		if is_hidden("Petals") then
			return
		end
	elseif name == "Lob" then
		const data = t :: Types.LobEventData

		const interrupt = LobTracker.Update(Lobs, data)
		EnabledTasks.lobs = if next(Lobs) then true else nil
		if interrupt then CancelTask2("lobs") end

		if is_hidden("Lobs") then
			return
		end
	elseif name == "Bubble" then
		const data = t :: Types.BubbleEventData
		const action = data.Action or "Spawn"

		if action == "Pop" then
			Bubbles[data.ID] = nil
		elseif action == "TurnGold" then
			const bubble = Bubbles[data.ID]
			if bubble then
				bubble.Gold = true
			end
		elseif
			action == "Spawn"
			and (StateConfig.bubbles or StateConfig.pop_star or StateConfig.face_bubbles or StateConfig.face_gbubbles)
		then
			Bubbles[data.ID] = {
				Position = data.Pos,
				Gold = data.Gold,
				End = clock() + (data.Dur or 4),
			}

			if
				(StateConfig.bubbles or StateConfig.pop_star)
			then
				EnabledTasks.bubbles = true
				if
					FindField(data.Pos) == State.FieldName
					and (StateConfig.bubbles or (StateConfig.pop_star and (GetBuffInfo("Pop Star Aura") or GetBuffInfo("Tidal Surge"))))
				then
					CancelTask2("bubbles")
				end
			end
		end

		if is_hidden("Bubbles") then
			return
		end
	elseif name == "CogSawProjectile" then
		const data = t :: Types.CogSawEventData

		const cog_saw = {
			Start = data.Pos1,
			EndPos = data.Pos2,
			End = clock() + (data.EndTime - server_time.Value),
		}

		CogSaws[cog_saw] = true
		const t1 = State.Task1

		if State.Status == "farm" and t1 and t1.Name == "rbc" then
			Context.Cancelled2 = true
		end
	elseif name == "FallingCoconut" then
		const data = t :: Types.CoconutEventData
		const radius = data.Radius

		if data.Target == Player or data.Combo then
			if radius == 20 then
				CrabCoconuts[data.Pos] = {
					Start = clock(),
					End = clock() + data.FallDuration,
				}

				if State.Status == "farm" then
					Context.Cancelled2 = true
				end
			elseif radius == 13 and data.Friendly then
				if data.Points and StateConfig.combo then
					ComboCoconuts[data.Pos] = {
						End = clock() + data.Dur,
						Points = data.Points,
					}

					EnabledTasks.combo = true
					if StateConfig.combo_field then
						EnabledTasks.combococonutfield = true
						CancelTask1("combococonutfield")
					else
						const field = State.FieldName or FindField(data.Pos)
						if not (field and ShouldYieldTokens(Context, field)) then
							CancelTask2("combo")
						end
					end
				elseif StateConfig.coconuts or StateConfig.convert_coconut_stand then
					Coconuts[data.Pos] = {
						Start = clock(),
						End = clock() + data.Dur,
					}

					EnabledTasks.coconuts = true
					const cap = Player.CoreStats.Capacity.Value
					const convert_coconut = StateConfig.convert_coconut_stand
						and cap > 0
						and Player.CoreStats.Pollen.Value / cap * 100 >= StateConfig.convert_coconut_stand_at
					const field = State.FieldName or FindField(data.Pos)
					if convert_coconut or not (field and ShouldYieldTokens(Context, field)) then
						CancelTask2("coconuts")
					end
				end
			end
		end

		if radius ~= 20 and is_hidden(data.Combo and "Combo Coconuts" or "Coconuts") then
			return
		end
	elseif name == "PrecisionPopUp" then
		const data = t :: Types.TargetEventData

		if data.Player ~= Player or is_hidden("Precise Targets") then
			return
		end
	elseif name == "LocalTargetPracticeBeam" then
		const data = t :: Types.TargetEventData
		const action = data.Action

		if action == "Make" then
			if
				data.Player == Player
				and (
					StateConfig.precise
					or StateConfig.convert_precise_stand
					or StateConfig.xflame
				)
			then
				local pos = data.Pos
				local field = FindField(pos)

				if field and data.ID ~= nil then
					local id = data.ID
					const now = clock()
					if now >= next_wave_cleanup then
						next_wave_cleanup = now + 6
						for key, old in active_precise_waves do
							if now >= old.End then active_precise_waves[key] = nil end
						end
					end
					const duration = if beam_duration then beam_duration.Value else data.Dur
					const deadline = now + (if duration and duration > 0 and duration <= 10 then duration elseif data.Mark then 3 else 2.5)
					const feid = data.FEID or -1
					local wave = active_precise_waves[feid]
					if not wave or wave.Field ~= field or now >= wave.End or wave.Count >= 3 or (wave.HasMark and data.Mark) then
						precise_wave_seq += 1
						wave = { Key = precise_wave_seq, Field = field, End = deadline, Count = 0, HasMark = false }
						active_precise_waves[feid] = wave
					end
					wave.Count += 1
					if data.Mark then
						wave.HasMark = true
					end
					PreciseGroup[id] = wave.Key
					PreciseCollected[id] = nil
					Items.PreciseRevision = (Items.PreciseRevision or 0) + 1

					Precise[id] = {
						Field = field,
						Position = pos,
						Created = now,
						End = deadline,
						Mark = data.Mark,
					}

					EnabledTasks.precise = true
					EnabledTasks.preciseavoid = true
					EnabledTasks.precisemaintain = true
					if field == State.FieldName and (StateConfig.precise or StateConfig.xflame or (StateConfig.convert_precise_stand
						and Player.CoreStats.Capacity.Value > 0
						and Player.CoreStats.Pollen.Value / Player.CoreStats.Capacity.Value * 100 >= StateConfig.convert_precise_stand_at)) then
						CancelTask2("preciseavoid")
					end
				end
			end

			if data.Player ~= Player or is_hidden("Precise Targets") then
				return
			end
		elseif action == "Touch" then
			const target = Precise[data.ID]
			if target and not target.Touched and (not data.Player or data.Player == Player) then
				target.Touched = true
				PreciseCollected[data.ID] = true
				Items.PreciseRevision = (Items.PreciseRevision or 0) + 1
			end

			if is_hidden("Precise Targets") then
				return
			end
		elseif action == "TurnPurple" then
			const target = Precise[data.ID]
			if target and (not data.Player or data.Player == Player) then
				target.Purple = true
			end

			if is_hidden("Precise Targets") then
				return
			end
		end
	elseif name == "LocalFlames" then
		const data = t :: Types.FlameEventData

		if data.A == "D" and data.FID ~= nil and (not data.PID or data.PID == Player.UserId) then
			-- A destroy packet has only a flame ID. A new flame may already occupy the same position.
			for pos, flame in Flames do
				if flame.FID == data.FID then
					Flames[pos] = nil
					break
				end
			end
		elseif (data.A == "N" or data.A == nil) and data.PID == Player.UserId and data.P
			and type(data.T) == "number" and data.T > 0 and (StateConfig.flames or StateConfig.scorching or StateConfig.face_fires) then
			const id = data.P
			const flame = Flames[id]
			const end_time = clock() + math.min(data.T, 12)
			const wake = not flame or not flame.Active or not EnabledTasks.flames

			if not flame then
				Flames[id] = {
					Active = true,
					Position = id,
					FID = data.FID,

					Dark = data.D,
					End = end_time,
				}
			else
				flame.Active = true
				flame.AimRetryAt = nil
				flame.FID = data.FID
				flame.Dark = data.D
				flame.End = end_time
			end

			if wake and (StateConfig.flames or StateConfig.scorching) then
				EnabledTasks.flames = true
				if FindField(id) == State.FieldName then
					const scorching = if StateConfig.scorching then select(2, GetBuffInfo("Scorching Star Aura")) else nil
					if scorching and (StateConfig.scorching_score == 0 or scorching < StateConfig.scorching_score) then
						CancelTask2("xflame")
					elseif StateConfig.flames then
						const heat = GetBuffInfo("Flame Heat")
						if not heat or workspace:GetServerTimeNow() - heat > 4 then CancelTask2("flames") end
					end
				end
			end
		end

		if is_hidden("Flames") then
			return
		end
	elseif name == "PuffshroomSporeThrow" and StateConfig.puffs_enabled then
		const data = t :: Types.PuffshroomSporeEventData
		const start_pos, end_pos = data.Start, data.End

		--find original puff
		for _, puff in Items.Puffshroom do
			if puff.Pos.X ~= start_pos.X or puff.Pos.Z ~= start_pos.Z then
				continue
			end

			const field = FindField(end_pos)
			if field and Puffshrooms.IsAllowed(puff) and Puffshrooms.IsFieldAllowed(field) then
				--formula from LocalFX.PuffshroomSporeThrow
				const flight_time = math.pow((end_pos - start_pos).Magnitude, 0.7) / 6 + 0.2

				Items.PuffshroomSpore[end_pos] = {
					End = clock() + flight_time,
					Field = field,
				}

				EnabledTasks.puffshrooms = true
				CancelTask1("puffshrooms")
			end

			break
		end
	elseif name == "MythicMeteor" then
		--todo meteors
		--[[ local meteor = {
			Position = instance.Pos,
			Size = Vector2.new(instance.Radius, 0),
		}

		items.meteor[meteor] = true
		task.delay(instance.FallDuration, function()
			if items then
				items.meteor[meteor] = nil
			end
		end) ]]
	elseif name == "Triangulate" then
		--todo farm triangulate
		if is_hidden("Triangulate") then
			return
		end
	elseif name == "StarSaw" then
		if type(t) == "table" then
			const data = t :: any
			const root = State.Root
			const pos = if typeof(data.Pos) == "Vector3"
				then data.Pos
				elseif typeof(data.Position) == "Vector3" then data.Position
				else nil
			const is_mine = if data.Player ~= nil
				then data.Player == require("@s/services").LocalPlayer
				elseif pos ~= nil and root ~= nil then (pos - root.Position).Magnitude <= 25
				else (State.StarSawStingerCount or 0) >= 2
			if is_mine then
				State.StarSawActiveUntil = os.clock() + 30
				State.StarSawStingerCount = 0
			end
		end
		if is_hidden("Star Saw") then
			return
		end
	elseif IGNORED[name] and StateConfig.hide_particles then
		return
	end

	--[[ if name == "MarkMeter" or name == "ScreenShake" or name == "SlotSwap" then
		setthreadidentity(8)
		const console = assert(State.Console)
		console.Log(name)
		console.Table(t)
		setthreadidentity(2)
	end ]]

	return original(name, t)
end

if func then
	original = hookfunction(func, newcclosure(on_event))
	Hooks[func] = true
end
return true
