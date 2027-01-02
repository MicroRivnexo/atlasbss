local Manager = require("@s/core/manager")
local Config = require("@s/core/config")
local State = require("@s/state")
local Remotes = require("@s/remotes")
local Field = require("@s/movement/field")
local Available = require("@s/features/field_available")
local Toys = require("@s/features/toys")
local X4 = require("@s/features/x4")
local cfg = Config.State
local used, retry = {}, {}
local pending, run
local wake, blockedUntil = 0, 0
local glitterUntil = 0
local lastText

local function label(id, text)
	local update = Config.GetUpdateEvent(id)
	if update then pcall(update, text) end
end

local function status(text)
	if lastText ~= text then
		lastText = text
		label("x4_status", text)
	end
end

local function stop(reason)
	run = nil
	State.X4BreakConvert = nil
	Manager.Cancel("x4", false, State.Task1, "Cancelled", true)
	status(reason)
end

local function safe(data)
	if type(data) ~= "table" then return false end
	local rc = data.RoboChallenges
	return rc == nil or (type(rc) == "table" and not rc.ActiveChallenge)
end

local function start()
	if run then return end
	local field = cfg.x4_field
	if not State.Active or not cfg.autofarm then status("Enable Autofarm first") return end
	if not Field.FieldNames[field] then status("Select an unlocked field") return end
	local selected = cfg.x4_sources
	local machine = X4.Machines[field]
	local found = type(selected) == "table" and machine and selected[machine] == true
	for name in X4.Sources do
		if type(selected) == "table" and selected[name] == true then found = true end
	end
	if not found then status("Select a compatible source") return end
	local now = workspace:GetServerTimeNow()
	if pending and now >= pending.at + 15 then pending = nil end
	run = { field = field, profile = Config.GetProfileVersion() }
	local token = run
	State.X4BreakConvert = function()
		if not run or run ~= token or not State.Active or not cfg.autofarm then return false end
		local data = Remotes.Cache()
		if not safe(data) or not Available(token.field) then return false end
		local at = workspace:GetServerTimeNow()
		local st, rem = X4.Read(Remotes.GetBuffTile(token.field .. " Boost"), at)
		if pending ~= nil then return true end
		if not st or st <= 0 or not X4.HasSource(cfg, data, used, at) then return false end
		return rem <= 55 or (st == 3 and X4.GlitterWait(cfg, data, used, at, glitterUntil) == 0)
	end
	wake = now + 1
	Manager.Cancel("x4", true, State.Task1, "Cancelled", true)
	status("Starting " .. field)
end

local function valid(token, character, root)
	return run == token and State.Active and cfg.autofarm and not State.Context.Cancelled
		and token.profile == Config.GetProfileVersion() and cfg.x4_field == token.field
		and State.Character == character and State.Root == root and State.Humanoid.Health > 0
end

local function onField(field, root)
	local zone = State.Field
	if not zone or State.FieldName ~= field or Field.Find(root.Position) ~= field then return false end
	local p = root.Position - zone.Position
	return math.abs(p.X) <= zone.Size.X / 2 and math.abs(p.Z) <= zone.Size.Z / 2 and math.abs(p.Y) <= 10
end

local function trial(token, character, root, name, data, now)
	local toy = workspace.Toys:FindFirstChild(name)
	local platform = toy and toy:FindFirstChild("Platform")
	retry[name] = now + 60
	if not platform or not platform:IsA("BasePart") or type(data.ToyTimes) ~= "table" then return false end
	if Toys.GetCooldown(name, toy, data) > 0 then return false end
	local function enabled()
		local fresh = Remotes.Cache()
		local at = workspace:GetServerTimeNow()
		local stacks, left = X4.Read(Remotes.GetBuffTile(token.field .. " Boost"), at)
		if stacks == 0 and token.hadBoost and (not token.emptySince or at - token.emptySince < 3) then
			return false
		end
		return safe(fresh) and stacks ~= nil and X4.CanTravel(cfg, fresh, used, stacks, left, at, glitterUntil)
			and Available(token.field) and cfg.x4_sources[name] == true
			and workspace.Toys:FindFirstChild(name) == toy and toy:FindFirstChild("Platform") == platform
			and valid(token, character, root)
	end
	if not enabled() then return false end
	status("Trying " .. name)
	local acted = Toys.DoToy(name, { Instance = toy, Position = platform.Position }, nil, enabled)
	if acted then
		blockedUntil = workspace:GetServerTimeNow() + 5
	end
	return acted
end

Manager.Add("x4", function()
	local token, character, root = run, State.Character, State.Root
	if not token or not character or not root or not valid(token, character, root) then return true end
	local field = token.field
	local data = Remotes.Cache()
	if not safe(data) then status("Paused: RBC or missing data") return true end
	if not Available(field) then status("Waiting for " .. field) return true end
	if not valid(token, character, root) then return true end
	if State.FieldName ~= field or State.FarmingFieldName ~= field then Field.Set(field, true) end
	if State.Console then State.Console.Status(true, "x4 " .. field) end
	local now = workspace:GetServerTimeNow()
	if now < wake then
		if token.skipConvert then State.Context.SkipConvert = true end
		return "farm"
	end
	wake = now + 0.4
	local stacks, left = X4.Read(Remotes.GetBuffTile(field .. " Boost"), now)
	if not stacks then
		if pending then token.skipConvert = true State.Context.SkipConvert = true end
		status("Waiting for boost timer")
		return "farm"
	end
	local prefix = string.format("x%d · %ds · ", stacks, math.ceil(left))
	-- A missing tile for one frame is not proof that the boost expired.
	if stacks == 0 then
		token.emptySince = token.emptySince or now
		if now - token.emptySince < 3 then
			if token.hadBoost or pending then token.skipConvert = true State.Context.SkipConvert = true end
			status("Checking " .. field)
			return "farm"
		end
	else
		token.emptySince = nil
		token.hadBoost = true
	end
	local holdConvert = pending ~= nil
		or (stacks > 0 and X4.HasSource(cfg, data, used, now) and (
			left <= 55
			or (stacks == 3 and X4.GlitterWait(cfg, data, used, now, glitterUntil) == 0)
		))
	token.skipConvert = holdConvert
	if holdConvert then State.Context.SkipConvert = true end
	if pending then
		if X4.Confirmed(pending, data) then
			pending = nil
			blockedUntil = math.max(blockedUntil, now + 1)
		elseif now - pending.at >= 15 then
			stop("No confirmation. Check inventory and restart.")
			return true
		else
			status(prefix .. "Checking " .. pending.name)
			return "farm"
		end
	end
	if now < blockedUntil then status(prefix .. "Waiting for result") return "farm" end
	local machine = X4.Machines[field]
	if machine and cfg.x4_sources[machine] == true and (retry[machine] or 0) <= now
		and X4.CanTravel(cfg, data, used, stacks, left, now, glitterUntil) then
		if trial(token, character, root, machine, data, now) then return false end
	end
	if not valid(token, character, root) then return true end
	if not onField(field, root) then status(prefix .. "Returning to field") return "farm" end
	local name, reason = X4.Choose(cfg, data, used, stacks, left, now, glitterUntil)
	if not name then status(prefix .. reason) return "farm" end

	-- Revalidate after any yielding reads, then reserve before the void event.
	local fresh = Remotes.Cache()
	if not safe(fresh) or not Available(field) or Remotes.IsPlayerFrozen() then return "farm" end
	local tile = Remotes.GetBuffTile(field .. " Boost")
	local at = workspace:GetServerTimeNow()
	local level, remaining = X4.Read(tile, at)
	if not level or level ~= stacks or X4.Choose(cfg, fresh, used, level, remaining, at, glitterUntil) ~= name
		or not valid(token, character, root) or not onField(field, root) or pending or at < blockedUntil then
		return "farm"
	end
	pending = { name = name, at = at, last = fresh.PlayerActiveTimes[name] or 0, count = fresh.Eggs[X4.Sources[name].egg] }
	used[name] = (used[name] or 0) + 1
	blockedUntil = at + 5
	token.skipConvert = true
	State.Context.SkipConvert = true
	if name == "Glitter" then glitterUntil = at + X4.Sources.Glitter.cooldown + 0.5 end
	local ok, result = pcall(Remotes.Event.PlayerActivesCommand, { Name = name })
	label("x4_used", string.format("Used L/S/F/G: %d/%d/%d/%d", used["Loaded Dice"] or 0,
		used["Smooth Dice"] or 0, used["Field Dice"] or 0, used.Glitter or 0))
	if run == token then
		if not ok or result == false then stop("Item request failed. Check inventory.")
		else status(prefix .. "Checking " .. name) end
	end
	return "farm"
end)

Config.OnChange("x4_start", start)
Config.OnChange("x4_stop", function() stop("x4 off") end)
local function changed()
	if run then stop("Settings changed. Start x4 again.") end
end
for _, id in { "x4_sources", "x4_field", "x4_no_limit", "x4_loaded", "x4_smooth", "x4_normal", "x4_glitter", "x4_window", "autofarm" } do
	Config.OnChange(id, changed)
end
Config.OnProfileChange(changed)
return true
