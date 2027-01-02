local Manager = require("@s/core/manager")
local Config = require("@s/core/config")
local State = require("@s/state")
local Remotes = require("@s/remotes")
local Field = require("@s/movement/field")
local Available = require("@s/features/field_available")
local Toys = require("@s/features/toys")
local Stickers = require("@s/features/stickers")
local X4 = require("@s/features/x4")
local cfg = Config.State
local CONFIRM_TIMEOUT = 20
local used, retry, sourceRetry, unconfirmed = {}, {}, {}, {}
local pending, run
local wake, blockedUntil = 0, 0
local glitterUntil = 0
local lastText

local function log(text)
	local console = State.Console
	if console and console.Log then
		pcall(console.Log, "[x4] " .. text)
	end
end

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

local function hasCompatibleSource(field)
	local selected = cfg.x4_sources
	if type(selected) ~= "table" then return false end
	local machine = X4.Machines[field]
	if machine and selected[machine] == true then return true end
	for name in X4.Sources do
		if selected[name] == true then return true end
	end
	return false
end

local function stop(reason, silent)
	local wasRunning = run ~= nil
	run = nil
	State.X4BreakConvert = nil
	Manager.Cancel("x4", false, State.Task1, "Cancelled", true)
	status(reason)
	if wasRunning and not silent then
		log(reason)
	end
end

local function safe(data)
	if type(data) ~= "table" then return false end
	local rc = data.RoboChallenges
	return rc == nil or (type(rc) == "table" and not rc.ActiveChallenge)
end

local renew
local function start()
	local field = cfg.x4_field
	if not State.Active or not cfg.autofarm then
		status("Waiting for Autofarm")
		return
	end
	if not Field.FieldNames[field] then
		if run then stop("Select an unlocked field") else status("Select an unlocked field") end
		return
	end
	if not hasCompatibleSource(field) then
		if run then stop("Select a compatible source") else status("Select a compatible source") end
		return
	end
	local now = workspace:GetServerTimeNow()
	if pending and now >= pending.at + CONFIRM_TIMEOUT then pending = nil end
	if run then
		if run.field ~= field then
			run.field = field
			run.emptySince = nil
			run.hadBoost = nil
			run.loadedStreak = 0
			table.clear(retry)
			wake = now + 0.5
			log("Target field -> " .. field)
		end
		return
	end
	run = { field = field, profile = Config.GetProfileVersion(), loadedStreak = 0 }
	local token = run
	State.X4BreakConvert = function(atHive)
		if not run or run ~= token or not State.Active or not cfg.autofarm then return false end
		local character, root = State.Character, State.Root
		local data = Remotes.Cache()
		if not safe(data) or not Available(token.field) then return false end
		local at = workspace:GetServerTimeNow()
		local st, rem = X4.Read(Remotes.GetBuffTile(token.field .. " Boost"), at)
		-- Conversion owns the main queue. Keep rolling ordinary dice here
		-- without starting another farm pass or leaving the hive.
		if atHive and st == 4 and rem > 55 and (not pending or pending.name == "Field Dice") then
			if character and root and not State.Context.Cancelled2 and not State.Context.Passive then
				renew(token, character, root, data, at, st, rem, true)
			end
			return false
		end
		if pending ~= nil then return at < pending.at + CONFIRM_TIMEOUT end
		if (token.loadedStreak or 0) > 0 and (not st or st < 3) and X4.Available(cfg, data, used, "Loaded Dice", at, sourceRetry) < math.huge then
			return true
		end
		if not st or st <= 0 or not X4.HasSource(cfg, data, used, at, sourceRetry) then return false end
		return rem <= 55 or (st == 3 and X4.GlitterWait(cfg, data, used, at, glitterUntil, sourceRetry) == 0)
	end
	wake = now + 1
	Manager.Cancel("x4", true, State.Task1, "Cancelled", true)
	status("Starting " .. field)
	log("Started for " .. field)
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
		return safe(fresh) and stacks ~= nil and X4.CanTravel(cfg, fresh, used, stacks, left, at, glitterUntil, sourceRetry, token.loadedStreak)
			and Available(token.field) and cfg.x4_sources[name] == true
			and workspace.Toys:FindFirstChild(name) == toy and toy:FindFirstChild("Platform") == platform
			and valid(token, character, root)
	end
	if not enabled() then return false end
	status("Trying " .. name)
	log("Trying " .. name)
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
	local now = workspace:GetServerTimeNow()
	if now < wake then
		local data = Remotes.Cache()
		if not safe(data) then status("Paused: RBC or missing data") return true end
		if State.FieldName ~= field or State.FarmingFieldName ~= field then
			if not Available(field) then status("Waiting for " .. field) return true end
			Field.Set(field, true)
		end
		if token.skipConvert then State.Context.SkipConvert = true end
		return "farm"
	end
	local data = Remotes.Cache()
	if not safe(data) then status("Paused: RBC or missing data") return true end
	if not Available(field) then status("Waiting for " .. field) return true end
	if not valid(token, character, root) then return true end
	if State.FieldName ~= field or State.FarmingFieldName ~= field then Field.Set(field, true) end
	if State.Console then State.Console.Status(true, "x4 " .. field) end
	wake = now + 0.4
	local stacks, left = X4.Read(Remotes.GetBuffTile(field .. " Boost"), now)
	if not stacks then
		if pending then
			if X4.Confirmed(pending, data) then
				local confirmedName = pending.name
				unconfirmed[confirmedName] = 0
				sourceRetry[confirmedName] = nil
				log("Confirmed " .. confirmedName)
				pending = nil
				blockedUntil = now + (if confirmedName == "Field Dice" then 0.25 else 0.5)
				token.skipConvert = false
			elseif now - pending.at >= CONFIRM_TIMEOUT then
				local failedName = pending.name
				local count = (unconfirmed[failedName] or 0) + 1
				unconfirmed[failedName] = count
				local waitSec = if count >= 3 then 120 else math.min(60, 15 * 2 ^ (count - 1))
				sourceRetry[failedName] = now + waitSec
				blockedUntil = math.max(blockedUntil, now + 15)
				pending = nil
				token.skipConvert = false
				log(string.format("No confirmation for %s (attempt %d) — cooling down %ds", failedName, count, waitSec))
				status("Unconfirmed " .. failedName .. " (" .. waitSec .. "s)")
				return "farm"
			else
				token.skipConvert = true
				State.Context.SkipConvert = true
			end
		else
			token.skipConvert = false
		end
		status("Waiting for boost timer")
		return "farm"
	end
	return renew(token, character, root, data, now, stacks, left, false)
end)

renew = function(token, character, root, data, now, stacks, left, atHive)
	if not valid(token, character, root) then return true end
	local field = token.field
	local currentlyOnField = not atHive and onField(field, root)
	if not currentlyOnField or stacks >= 3 then
		token.loadedStreak = 0
	end
	local biasText = if (token.loadedStreak or 0) > 0 and stacks < 3
		then string.format("bias %d%% · ", math.min(100, (token.loadedStreak + 1) * 25))
		else ""
	local prefix = string.format("x%d · %ds · %s", stacks, math.ceil(left), biasText)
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
	local keepBias = (token.loadedStreak or 0) > 0 and stacks < 3 and X4.Available(cfg, data, used, "Loaded Dice", now, sourceRetry) < math.huge
	local holdConvert = pending ~= nil
		or keepBias
		or (stacks > 0 and X4.HasSource(cfg, data, used, now, sourceRetry) and (
			left <= 55
			or (stacks == 3 and X4.GlitterWait(cfg, data, used, now, glitterUntil, sourceRetry) == 0)
		))
	if not atHive then
		token.skipConvert = holdConvert
		if holdConvert then State.Context.SkipConvert = true end
	end
	if pending then
		if X4.Confirmed(pending, data) then
			if pending.name == "Loaded Dice" and currentlyOnField and stacks < 3 then
				token.loadedStreak = math.min(3, (token.loadedStreak or 0) + 1)
			end
			unconfirmed[pending.name] = 0
			sourceRetry[pending.name] = nil
			local confirmedName = pending.name
			log("Confirmed " .. confirmedName)
			pending = nil
			blockedUntil = now + (if confirmedName == "Field Dice" then 0.25 else 0.5)
		elseif now - pending.at >= CONFIRM_TIMEOUT then
			local failedName = pending.name
			local count = (unconfirmed[failedName] or 0) + 1
			unconfirmed[failedName] = count
			local waitSec = if count >= 3 then 120 else math.min(60, 15 * 2 ^ (count - 1))
			sourceRetry[failedName] = now + waitSec
			blockedUntil = math.max(blockedUntil, now + 15)
			pending = nil
			log(string.format("No confirmation for %s (attempt %d) — cooling down %ds", failedName, count, waitSec))
			status(prefix .. "Unconfirmed " .. failedName .. " (" .. waitSec .. "s)")
			return "farm"
		else
			status(prefix .. "Checking " .. pending.name)
			return "farm"
		end
	end
	if now < blockedUntil then status(prefix .. "Waiting for result") return "farm" end
	local machine = X4.Machines[field]
	if not atHive and machine and cfg.x4_sources[machine] == true and (retry[machine] or 0) <= now
		and X4.CanTravel(cfg, data, used, stacks, left, now, glitterUntil, sourceRetry, token.loadedStreak) then
		if trial(token, character, root, machine, data, now) then return false end
	end
	if not valid(token, character, root) then return true end
	if not atHive and (cfg.stacker or cfg.stacker_discard) and not holdConvert and not pending and not keepBias
		and not State.Context.SkipConvert and not State.Context.Passive and not Remotes.IsPlayerFrozen() then
		if cfg.stacker and Stickers.Stack() then
			wake = workspace:GetServerTimeNow() + 0.4
			return "farm"
		end
		if cfg.stacker_discard and Stickers.Discard() then
			wake = workspace:GetServerTimeNow() + 0.4
			return "farm"
		end
	end
	if not valid(token, character, root) then return true end
	local name, reason = X4.Choose(cfg, data, used, stacks, left, now, glitterUntil, sourceRetry)
	if atHive and name ~= "Field Dice" then
		status(prefix .. (if name then "Waiting for field" else reason))
		return "farm"
	end
	if not name then
		status(prefix .. (if currentlyOnField then reason else "Returning to field"))
		-- Normally x4 ends the main queue. Allow a planter pass between renewals.
		if Manager.EnabledTasks.planters and not holdConvert and not State.Context.SkipConvert
			and not State.Context.Passive and (stacks == 0 or left > 90) then
			return "planters_then_farm"
		end
		return "farm"
	end
	-- Field Dice is random and does not depend on standing on the target field.
	-- Keep Loaded Dice (bias streak) and Glitter strictly on-field.
	local canUseOffField = name == "Field Dice" and (token.loadedStreak or 0) == 0
	if not currentlyOnField and not canUseOffField then
		status(prefix .. "Returning to field")
		return "farm"
	end

	-- Revalidate after any yielding reads, then reserve before the void event.
	local fresh = Remotes.Cache()
	if not safe(fresh) or not Available(field) or Remotes.IsPlayerFrozen() then return "farm" end
	local tile = Remotes.GetBuffTile(field .. " Boost")
	local at = workspace:GetServerTimeNow()
	local level, remaining = X4.Read(tile, at)
	if atHive and (level ~= 4 or remaining <= 55 or State.Context.Cancelled2 or State.Context.Passive) then
		return "farm"
	end
	local stillOnField = onField(field, root)
	if not level or level ~= stacks or X4.Choose(cfg, fresh, used, level, remaining, at, glitterUntil, sourceRetry) ~= name
		or not valid(token, character, root) or (not stillOnField and not canUseOffField) or pending or at < blockedUntil then
		return "farm"
	end
	pending = { name = name, at = at, last = fresh.PlayerActiveTimes[name] or 0, count = fresh.Eggs[X4.Sources[name].egg] }
	used[name] = (used[name] or 0) + 1
	local prevGlitterUntil = glitterUntil
	local sendCooldown = if name == "Glitter" then 5 else X4.Sources[name].cooldown + 0.5
	blockedUntil = at + sendCooldown
	if not atHive then
		token.skipConvert = true
		State.Context.SkipConvert = true
	end
	if name == "Glitter" then glitterUntil = at + X4.Sources.Glitter.cooldown + 0.5 end
	local ok, result = pcall(Remotes.Event.PlayerActivesCommand, { Name = name })
	label("x4_used", string.format("Used L/S/F/G: %d/%d/%d/%d", used["Loaded Dice"] or 0,
		used["Smooth Dice"] or 0, used["Field Dice"] or 0, used.Glitter or 0))
	if not ok or result == false then
		pending = nil
		sourceRetry[name] = at + 15
		if name == "Glitter" then glitterUntil = prevGlitterUntil end
		blockedUntil = at + 1.5
		if not atHive then token.skipConvert = holdConvert end
		log("Request failed for " .. name .. " — retrying in 15s")
		if run == token then
			status(prefix .. "Failed " .. name .. " (15s)")
		end
	else
		log("Used " .. name)
		if run == token then
			status(prefix .. "Checking " .. name)
		end
	end
	return "farm"
end

local function sync()
	if cfg.x4_enabled then
		start()
	else
		stop("x4 off")
	end
end

Config.OnChange("x4_enabled", sync)
Config.OnChange("x4_start", function()
	if not cfg.x4_enabled then
		Config.Set("x4_enabled", true)
	else
		start()
	end
end)
Config.OnChange("x4_stop", function()
	if cfg.x4_enabled then
		Config.Set("x4_enabled", false)
	else
		stop("x4 off")
	end
end)
Config.OnChange("autofarm", function(enabled)
	if not enabled then
		if run then stop("Waiting for Autofarm", true) end
	elseif cfg.x4_enabled then
		start()
	end
end)
Config.OnChange("x4_field", function()
	if cfg.x4_enabled then
		start()
	end
end)
Config.OnChange("x4_sources", function()
	if cfg.x4_enabled then
		start()
	end
end)
for _, id in { "x4_no_limit", "x4_loaded", "x4_smooth", "x4_normal", "x4_glitter", "x4_window" } do
	Config.OnChange(id, function()
		if run then
			wake = math.min(wake, workspace:GetServerTimeNow() + 0.4)
		end
	end)
end
Config.OnProfileChange(function()
	if run then stop("Switching profile...", true) end
	table.clear(retry)
	table.clear(sourceRetry)
	table.clear(unconfirmed)
end)

sync()
return true
