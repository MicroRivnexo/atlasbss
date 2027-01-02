const Config = require("@s/core/config")
const State = require("@s/state")
const Storage = require("@s/services").ReplicatedStorage
const Catalog = require("@s/utils/constants/lobs")
const FindField = require("@s/movement/field").Find
const CheckRange = require("@s/tasks/farm/check_range")
const Types = require("@s/types")

const function asset(icon: any): string?
	if type(icon) ~= "string" then return nil end
	return icon:match("^rbxassetid://(%d+)$") or icon:match("[?&]id=(%d+)") or icon:match("^(%d+)$")
end

const keys: { [string]: string } = {}
for _, entry in Catalog do
	const id = asset(entry.Icon)
	if id and not keys[id] then keys[id] = "lobs_" .. entry.Name:gsub(" ", "_"):lower() end
end

local normal: string?
local plus: string?
const function resolve(icon: string, tint: Color3?): string?
	const id = asset(icon)
	if not id then return nil end
	if not normal or not plus then
		const folder = Storage:FindFirstChild("Collectibles")
		const bomb = folder and folder:FindFirstChild("PollenBomb")
		const first = bomb and bomb:FindFirstChild("Icon")
		const second = bomb and bomb:FindFirstChild("IconPlus")
		if first then normal = asset((first :: Decal).Texture) end
		if second then plus = asset((second :: Decal).Texture) end
	end
	if id ~= normal and id ~= plus and id ~= "1442725244" then return keys[id] end
	const color = if tint and tint.R > tint.B and tint.R > tint.G then "red"
		elseif tint and tint.B > tint.R and tint.B > tint.G then "blue" else "buzz"
	return "lobs_" .. color .. "_bomb" .. (if id == plus and plus ~= normal then "+" else "")
end

const function reachable(pos: Vector3, origin: Vector3, remaining: number): boolean
	if remaining <= 0 then return false end
	const speed = math.max(State.Humanoid.WalkSpeed, 0)
	const reach = speed * remaining + 4
	return (pos.X - origin.X)^2 + (pos.Z - origin.Z)^2 < reach * reach
end

-- Keep a bounded history for bounce messages received just after landing.
-- These records never count as active targets.
const recent: { [number]: Types.LobData? } = {}
const slots: { [number]: { Id: number, Record: Types.LobData } } = {}
local cursor = 0

const function update(bucket: { [number]: Types.LobData? }, data: Types.LobEventData): boolean
	if data.Caught then
		bucket[data.Caught] = nil
		recent[data.Caught] = nil
		return false
	end
	const id = data.Bounce or data.ID
	if type(id) ~= "number" or id ~= id then return false end
	const old = bucket[id] or recent[id]
	recent[id] = nil
	bucket[id] = nil
	if not Config.State.lobs then return false end

	local pos, duration, floor, key
	if data.Bounce then
		if not old or old.End + 1 <= os.clock() then return false end
		const p, v, g = data.Pos, data.Velocity, data.Gravity
		if not p or not v or not g or g <= 0 then return false end
		floor = data.FloorY or old.FloorY
		const height = math.max(0, p.Y - floor)
		duration = math.max(0.01, (v.Y + math.sqrt(v.Y * v.Y + 2 * g * height)) / g)
		pos = Vector3.new(p.X + v.X * duration, floor, p.Z + v.Z * duration)
		key = old.Key
	else
		if not data.Start or not data.Goal or not data.Icon then return false end
		pos = data.Goal
		duration = data.FlightTime or 2
		floor = data.FloorY or data.Start.Y - 3
		key = resolve(data.Icon, data.IconColor)
	end
	if not key or Config.Values[key] ~= true then return false end
	const now = workspace:GetServerTimeNow()
	const remaining = (data.StartTime or now) + duration - now
	if not (remaining > 0 and remaining < math.huge) then return false end
	const field = FindField(pos)
	if not field then return false end
	const record: Types.LobData = { Pos = pos, Key = key, FloorY = floor, End = os.clock() + remaining, Field = field }
	bucket[id] = record
	cursor = cursor % 128 + 1
	const previous = slots[cursor]
	if previous and recent[previous.Id] == previous.Record then recent[previous.Id] = nil end
	slots[cursor] = { Id = id, Record = record }
	recent[id] = record
	const ctx = State.Context
	return field == State.FieldName and State.Root ~= nil and State.Humanoid ~= nil and not ctx.NoFarm
		and CheckRange(pos, ctx.Origin, ctx.Range) and reachable(pos, State.Root.Position, remaining)
end

return { Update = update, Reachable = reachable }
