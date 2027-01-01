-- Outbound statistics only. API responses cannot execute commands or change settings.
const State = require("@s/state")
const Config = require("@s/core/config")
const Tasks = require("@s/core/tasks")
const Services = require("@s/services")
const Remotes = require("@s/remotes")
const Integrations = require("@s/integrations")
const Data = require("@s/integrations/dashboard_data")
const Player = Services.LocalPlayer
const HttpService = Services.HttpService
const settings = Config.State
-- Match Atlas 1.0. Some environments expose two distinct HTTP implementations.
const send = if type(http_request) == "function" then http_request else request
const PERIOD = 240
const MANUAL_COOLDOWN = 15

type Session = {
	key: string, profile: number, id: string, started: number, initial: number?,
	inventory: { [string]: number }?, busy: boolean, registered: boolean, nextSync: number, manualAt: number,
	legacyRegister: boolean,
}
local current: Session? = nil
local rateLimitedUntil = 0

const function report(message: string)
	const update = Config.GetUpdateEvent("dashboard_status")
	if update then update(message) end
end

const function valid(s: Session): boolean
	return current == s and State.Active and settings.dashboard == true
		and Config.GetProfileVersion() == s.profile and settings.dashboard_key == s.key
end

const function stop(message: string)
	current = nil
	if Tasks.Get("dashboard") ~= coroutine.running() then Tasks.Cancel("dashboard") end
	Config.Set("dashboard", false, true)
	report(message)
end

-- Don't pass an authenticated response or transport error to the general HTTP logger.
const function call(s: Session, path: string, payload: any?): number
	if not valid(s) then return 0 end
	const body = if payload then HttpService:JSONEncode(payload) else nil
	if not valid(s) then return 0 end
	const headers: { [string]: string } = { ["X-API-Key"] = s.key }
	if body then headers["Content-Type"] = "application/json" end
	const ok, response = pcall(send, {
		Url = Integrations.GetUrl(path, "dashboard_api"),
		Method = if body then "POST" else "GET",
		Headers = headers,
		Body = body,
	})
	if not ok or type(response) ~= "table" or type(response.StatusCode) ~= "number" then return 0 end
	const status = response.StatusCode
	if status >= 200 and status < 300 and response.Success == false then return 0 end
	return status
end

const function success(code: number): boolean
	return code >= 200 and code < 300
end

const function publish(s: Session): (number, string)
	const honey = Player.CoreStats.Honey.Value
	const data = Remotes.Cache()
	if type(data) ~= "table" or type(honey) ~= "number" then return -1, "Game data" end
	if not s.initial then s.initial = honey end
	if not s.registered then
		local code = call(s, "accounts/" .. s.id)
		local step = "GET accounts"
		-- Atlas 1.0 tries the authenticated registration endpoint after a failed lookup.
		-- For 401, the confirmed Enable action permits exactly one registration attempt per session.
		const legacy_register = s.legacyRegister
		s.legacyRegister = false
		if code == 404 or (code == 401 and legacy_register) then
			step = "POST accounts"
			code = call(s, "accounts", { roblox_account_id = s.id, roblox_account_name = Player.Name })
		end
		if not success(code) or not valid(s) then return code, step end
		s.registered = true
	end

	const stats = Data.Stats(data, s.id, honey, s.initial, os.clock() - s.started)
	const code = call(s, "macro-stats", stats)
	if not success(code) or not valid(s) then return code, "POST macro-stats" end
	local issue, section = 200, ""
	for _, path in { "inventory", "hive-state", "sticker-index" } do
		if not valid(s) then break end
		const ok, snapshot = pcall(function()
			if path == "inventory" then return Data.Inventory(data, s.id, s.inventory) end
			if path == "hive-state" then return Data.Hive(data, s.id) end
			return Data.Stickers(data, s.id)
		end)
		if not ok then
			issue, section = -1, path
		elseif snapshot then
			if path == "inventory" and not s.inventory then s.inventory = (snapshot :: any).inventory end
			const sent = call(s, path, snapshot)
			if not success(sent) then
				if sent == 401 or sent == 403 or sent == 429 or sent == 0 or sent >= 500 then return sent, "POST " .. path end
				issue, section = sent, "POST " .. path
			end
		end
	end
	return issue, section
end

const function sync(s: Session)
	if not valid(s) or s.busy or os.clock() < s.manualAt then return end
	if os.clock() < rateLimitedUntil then
		s.nextSync = rateLimitedUntil
		report("HTTP 429 - waiting to retry")
		return
	end
	s.busy = true
	report("Syncing with Gumtune...")
	const ok, code, part = pcall(publish, s)
	if not valid(s) then return end
	s.busy = false
	s.nextSync = os.clock() + PERIOD
	s.manualAt = os.clock() + MANUAL_COOLDOWN
	if not ok or code == -1 then
		report("Game data unavailable - will retry")
	elseif code == 401 or code == 403 then
		stop(`HTTP {code} - {part}`)
	elseif code == 429 then
		rateLimitedUntil = s.nextSync
		report("HTTP 429 - retry in 4 min")
	elseif code == 0 then
		report("Network error - retry in 4 min")
	elseif not success(code) then
		if code == 404 then s.registered = false end
		report(`{part}: HTTP {code} - retry in 4 min`)
	else
		report("Synced - next update in 4 min")
	end
end

const function Enable()
	if current or not State.Active or not settings.dashboard then return end
	const key = settings.dashboard_key
	if type(key) ~= "string" or key == "" or #key > 512 or key:find("[^!-~]") then
		stop("Enter a valid API key first")
		return
	end
	if type(send) ~= "function" then
		stop("HTTP requests unavailable")
		return
	end
	const s: Session = {
		key = key, profile = Config.GetProfileVersion(), id = tostring(Player.UserId),
		started = os.clock(), initial = nil, inventory = nil, registered = false,
		busy = false, manualAt = 0, nextSync = 0, legacyRegister = true,
	}
	current = s
	Tasks.Add("dashboard", function()
		while valid(s) do
			if os.clock() >= s.nextSync then sync(s) end
			if not valid(s) then break end
			task.wait(1)
		end
	end)
end

const function SyncNow()
	const s = current
	if not s or not valid(s) then
		report("Enable Dashboard first")
		return
	end
	if os.clock() < s.manualAt then
		if State.Notify then State.Notify("Dashboard", `Wait {math.ceil(s.manualAt - os.clock())}s before syncing again`) end
		return
	end
	task.spawn(sync, s)
end

const function Disconnect()
	const s = current
	if not s or not valid(s) then return end
	if s.registered and not s.busy and os.clock() >= rateLimitedUntil then
		task.spawn(function()
			call(s, "logs/batch_new", {
				roblox_account_id = s.id, logs = { { log_level = "error", content = "Disconnected" } },
			})
		end)
	end
	stop("Disconnected")
end

return { Enable = Enable, Stop = stop, SyncNow = SyncNow, Disconnect = Disconnect }
