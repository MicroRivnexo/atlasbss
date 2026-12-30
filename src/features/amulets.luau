const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Player = require("@s/services").LocalPlayer
const SecureCall = require("@s/remotes/secure_call")

type AmuletRule = {
	Title: string,
	Enabled: () -> boolean,
	KeepOld: () -> boolean,
}

const RULES: { AmuletRule } = {
	{
		Title = "King Beetle Amulet",
		Enabled = function()
			return StateConfig.amulet_kb
		end,
		KeepOld = function()
			return StateConfig.amulet_kb_old
		end,
	},
	{
		Title = "Shell Amulet",
		Enabled = function()
			return StateConfig.amulet_snail
		end,
		KeepOld = function()
			return StateConfig.amulet_snail_old
		end,
	},
	{
		Title = "Ant Amulet",
		Enabled = function()
			return StateConfig.amulet_ant
		end,
		KeepOld = function()
			return StateConfig.amulet_ant_old
		end,
	},
	{
		Title = "Cog Amulet",
		Enabled = function()
			return StateConfig.amulet_cog
		end,
		KeepOld = function()
			return StateConfig.amulet_cog_old
		end,
	},
}

const function click_button(button: Instance?, mask: Instance)
	if not button or not button:IsA("GuiButton") then
		return
	end

	const conns = getconnections(button.MouseButton1Click)
	for _, conn in conns do
		const fn = conn.Function
		if fn then
			SecureCall(fn, mask)
		end
	end
end

const function match_rule(title: string): AmuletRule?
	for _, rule in RULES do
		if rule.Enabled() and string.find(title, rule.Title, 1, true) then
			return rule
		end
	end
	return nil
end

const function HandlePopup(): boolean
	const screen = Player.PlayerGui:FindFirstChild("ScreenGui")
	const popup = if screen then screen:FindFirstChild("RewardsPopUp") else nil
	if not popup or not popup:IsA("GuiObject") or not popup.Visible then
		return false
	end

	const frame = popup:FindFirstChild("AmuletFrame")
	const title_obj = if frame then frame:FindFirstChild("Title") else nil
	if not title_obj or not title_obj:IsA("TextLabel") then
		return false
	end

	const rule = match_rule(title_obj.Text)
	if not rule then
		return false
	end

	const console = assert(State.Console)
	if rule.KeepOld() then
		console.Log(`Keeping old {rule.Title}`)
		const no_btn = popup:FindFirstChild("NoButton")
		const deadline = os.clock() + 2
		while popup.Visible and os.clock() < deadline do
			click_button(no_btn, popup)
			task.wait(0.15)
		end
		return true
	end

	console.Log(`Equipping new {rule.Title}`)
	const yes_btn = popup:FindFirstChild("YesButton")
	const qbox = if screen then screen:FindFirstChild("QuestionBox") else nil
	const deadline = os.clock() + 2

	while
		popup.Visible
		and (not qbox or not (qbox:IsA("GuiObject") and qbox.Visible))
		and os.clock() < deadline
	do
		click_button(yes_btn, popup)
		task.wait(0.15)
	end

	if qbox and qbox:IsA("GuiObject") and qbox.Visible then
		const box = qbox:FindFirstChild("Box")
		const confirm = if box then box:FindFirstChild("YesButton") else nil
		const q_deadline = os.clock() + 2
		while qbox.Visible and os.clock() < q_deadline do
			click_button(confirm, qbox)
			task.wait(0.15)
		end
	end

	return true
end

return {
	HandlePopup = HandlePopup,
}
