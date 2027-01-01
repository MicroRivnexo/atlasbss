-- Copyright (C) 2026 Chris12089
-- SPDX-License-Identifier: AGPL-3.0-only

while not game:IsLoaded() do
	task.wait()
end

const Services = require("@s/services")
const Player = Services.LocalPlayer

Services.WaitWhile(function()
	const gui = Player.PlayerGui:FindFirstChild("LoadingScreenGui")
	const message = if gui then gui:FindFirstChild("LoadingMessage") else nil
	return not message or message:IsA("GuiObject") and message.Visible
end, 10)

-- stylua: ignore
if _G.loading then return end
_G.loading = true

local prev_atlas: any = _G.atlas
local created_ui = false
local init_screen: any = nil
local started_hooks = false
local started_tasks = false

const init_ok, init_err = pcall(function()
	if not require("@s/checks/executor_support")() then
		return
	end

	--this also loads other config actions
	const LibraryConfigActions = require("@s/ui_config_actions")
	require("@s/movement/field").Load()

	const ConfigSchema = require("@s/ui_schema")
	const Config = require("@s/core/config")
	Config.GenerateDefaults(ConfigSchema)
	Config.GenerateDefaults(require("@s/ui_modals").Schemas)

	const LoadConfig = require("@s/utils/config").LoadConfig
	const autoload_err = require("@s/utils/autoload").LoadPlayerConfig(LoadConfig)

	const Title = require("@s/build_title")
	const Library = require("@s/library")(Title)
	created_ui = true
	init_screen = _G.atlas
	Library:Load(ConfigSchema)
	LibraryConfigActions(Library)

	if autoload_err then
		const notify = assert(require("@s/state").Notify)
		notify("Autofarm not started", `{autoload_err}\nLoad a config and set it as your autoload.`, {
			Type = "error",
			Persistent = true,
		})
	end

	const ClaimHive = require("@s/checks/hive")
	ClaimHive()

	started_hooks = true
	require("@s/listeners/hooks")
	started_tasks = true
	require("@s/tasks/setup")
	require("@s/tasks").Start()
end)

if not init_ok then
	-- Only roll back resources created during THIS failed attempt; never destroy a previous running UI
	const active_screen = if init_screen then init_screen else _G.atlas
	if active_screen ~= nil and active_screen ~= prev_atlas and _G.atlas == active_screen then
		pcall(function()
			active_screen:Destroy()
		end)
	end
	if started_hooks or started_tasks then
		pcall(function()
			require("@s/integrations/websocket").Close()
		end)
		pcall(function()
			require("@s/core/listeners").DisconnectAll()
		end)
		pcall(function()
			require("@s/core/tasks").CancelAll()
		end)
		pcall(function()
			require("@s/state").Active = false
		end)
	end
end

_G.loading = nil
if not init_ok then
	error(init_err, 0)
end
