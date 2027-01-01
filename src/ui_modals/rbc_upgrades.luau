-- Full RBC Upgrades selector modal (modeled after Atlas's Materials & Amulets modals).
-- Pulls live rarity, MaxStacks, Description, and BuffMods stats directly from ReplicatedStorage.RBCUpgrades & Buffs.
const Types = require("@s/types")
const Config = require("@s/core/config")
const Remotes = require("@s/remotes")
const Storage = require("@s/services").ReplicatedStorage
const RBC = require("@s/features/rbc")

const CreateModal = require("@s/library/elements/modal")
const Utils = require("@s/library/utils")
const AddCorner = Utils.AddCorner
const AddListLayout = Utils.AddListLayout
const AddPadding = Utils.AddPadding

const RARITY_ORDER = { "Legendary", "Epic", "Rare", "Common" }
const RARITY_COLORS: { [string]: Color3 } = {
	Legendary = Color3.fromRGB(255, 214, 82),
	Epic = Color3.fromRGB(205, 130, 255),
	Rare = Color3.fromRGB(92, 184, 255),
	Common = Color3.fromRGB(214, 218, 224),
}

local modal_instance: Frame?

type UpgradeCard = {
	Name: string,
	Rarity: string,
	SearchText: string,
	Frame: Frame,
	Check: TextButton,
	PresetScore: number,
	MaxStacks: number,
	CapLabel: TextLabel?,
}

const function escape_rich(s: string): string
	s = string.gsub(s, "&", "&amp;")
	s = string.gsub(s, "<", "&lt;")
	s = string.gsub(s, ">", "&gt;")
	return s
end

const function format_mod_fallback(mod: any): (string, boolean)
	if type(mod) ~= "table" or type(mod.Type) ~= "string" then
		return "", false
	end
	const val = if type(mod.Value) == "number" then mod.Value elseif type(mod.MinValue) == "number" then mod.MinValue else nil
	local text = mod.Type
	local is_neg = false
	if val then
		if mod.Op == "Mul" then
			const range = if type(mod.MaxValue) == "number" and mod.MaxValue ~= val then `x{val}..{mod.MaxValue}` else `x{val}`
			text = `{range} {mod.Type}`
			is_neg = val < 1
		elseif mod.Op == "Add" then
			const sign = if val >= 0 then "+" else ""
			text = `{sign}{val} {mod.Type}`
			is_neg = val < 0
		else
			text = `{val} {mod.Type}`
		end
	end
	const params = mod.Params
	if type(params) == "table" then
		if params.Color then
			text ..= ` ({tostring(params.Color)})`
		elseif params.Tag then
			text ..= ` ({tostring(params.Tag)})`
		end
	end
	return text, is_neg
end

const function get_stat_lines(buffsMod: any, buffs: any, name: string, def: any): ({ string }, string)
	const rich_parts: { string } = {}
	const plain_parts: { string } = {}
	local got = false
	if buffsMod and buffs and type(buffs.GetModDescArray) == "function" then
		const ok, arr = pcall(Remotes.SecureCall, buffs.GetModDescArray, buffsMod, name, 1)
		if ok and type(arr) == "table" and #arr > 0 then
			got = true
			for _, item in arr do
				if type(item) ~= "table" then
					continue
				end
				const raw = tostring(item[1] or "")
				const cleaned = (string.gsub(raw, "⠀", " "))
				const is_neg = item[2] == true
				const color = if is_neg then "#ff6040" else "#5aff5a"
				table.insert(rich_parts, `<font color="{color}">{escape_rich(cleaned)}</font>`)
				table.insert(plain_parts, cleaned)
			end
		end
	end
	if not got and type(def.BuffMods) == "table" then
		for _, mod in def.BuffMods do
			const txt, is_neg = format_mod_fallback(mod)
			if txt ~= "" then
				const color = if is_neg then "#ff6040" else "#5aff5a"
				table.insert(rich_parts, `<font color="{color}">{escape_rich(txt)}</font>`)
				table.insert(plain_parts, txt)
			end
		end
	end
	return rich_parts, table.concat(plain_parts, ", ")
end

const function load_catalog(): ({ [string]: any }, any, any)
	local catalog: { [string]: any } = {}
	local buffsMod: any = nil
	local buffs: any = nil
	pcall(function()
		const upMod = Storage:FindFirstChild("RBCUpgrades")
		if upMod then
			const up = require(upMod)
			const ok, res = pcall(Remotes.SecureCall, up.GetUpgrades, upMod)
			if ok and type(res) == "table" then
				catalog = res
			end
		end
	end)
	pcall(function()
		buffsMod = Storage:FindFirstChild("Buffs")
		if buffsMod then
			buffs = require(buffsMod)
		end
	end)
	return catalog, buffsMod, buffs
end

const function compute_preset_score(def: any, preset: string): number
	if type(def) ~= "table" or type(def.BuffMods) ~= "table" then
		return 0
	end
	const tags: { [string]: { [string]: number } } = {
		Red = { Flame = 16, Red = 16 },
		Blue = { Bubble = 16, Blue = 16 },
		White = { White = 12, ["Mark Ability"] = 12, ["Buzz Bomb"] = 12 },
	}
	local score = 0
	const ptags = tags[preset]
	for _, mod in def.BuffMods do
		if type(mod) ~= "table" or type(mod.Type) ~= "string" then
			continue
		end
		const val = if type(mod.Value) == "number" then mod.Value elseif type(mod.MinValue) == "number" then mod.MinValue else nil
		if not val or val ~= val then
			continue
		end
		const sign = if mod.Op == "Mul" then (if val > 1 then 1 elseif val < 1 then -1 else 0) elseif mod.Op == "Add" then (if val > 0 then 1 elseif val < 0 then -1 else 0) else 0
		if sign == 0 then
			continue
		end
		const params = if type(mod.Params) == "table" then mod.Params else nil
		const pcolor = params and params.Color
		const ptag = params and params.Tag
		const match_color = pcolor ~= nil and (pcolor == preset or (preset == "White" and pcolor == "Colorless"))
		if mod.Type == "PollenBonus" then
			if match_color then
				score += sign * 20
			elseif ptag and ptags and ptags[ptag] then
				score += sign * ptags[ptag]
			end
		elseif mod.Type == "ContainerSpaceMultiplier" or mod.Type == "BaseProductionRate" then
			if match_color then
				score += sign * 12
			end
		elseif mod.Type == "PollenConversion" then
			if match_color then
				score += sign * 4
			end
		elseif mod.Type == "BeeAttackMultiplier" or mod.Type == "BeeAttack" then
			if match_color then
				score += sign * 8
			end
		elseif mod.Type == "CriticalChance" and not params and sign > 0 then
			score += 6
		end
	end
	return score
end

const function clone_selection(): { [string]: boolean? }
	const out: { [string]: boolean? } = {}
	const cur = Config.Values.rbc_upgrade_selected
	if type(cur) == "table" then
		for k, v in cur do
			if v == true and type(k) == "string" then
				out[k] = true
			end
		end
	end
	return out
end

const function clone_caps(): { [string]: number? }
	const out: { [string]: number? } = {}
	const cur = Config.Values.rbc_upgrade_max_stacks
	if type(cur) == "table" then
		for k, v in cur do
			if type(k) == "string" and type(v) == "number" and v == v and v >= 1 and v < math.huge and v % 1 == 0 then
				out[k] = v
			end
		end
	end
	return out
end

const function effective_cap(caps: { [string]: number? }, name: string, max_stacks: number): number
	const raw = caps[name]
	if type(raw) == "number" and raw >= 1 and raw % 1 == 0 then
		return math.clamp(raw, 1, math.max(1, max_stacks))
	end
	return math.max(1, max_stacks)
end

const function make_chip(parent: Instance, text: string, width: number?): TextButton
	const btn = Instance.new("TextButton")
	btn.AutoButtonColor = false
	btn.BackgroundColor3 = Utils.ObjectColor
	btn.BorderSizePixel = 0
	btn.Font = Enum.Font.GothamBold
	btn.Text = text
	btn.TextColor3 = Color3.fromRGB(230, 232, 238)
	btn.TextSize = 11
	btn.Size = UDim2.fromOffset(width or 72, 22)
	AddCorner(btn, 4)
	btn.Parent = parent
	return btn
end

return function(library: Types.UI)
	if modal_instance then
		modal_instance:Destroy()
		modal_instance = nil
		return
	end

	const modal = CreateModal(library.Screen, library.Main, "RBC Upgrades", Vector2.new(440, 520))
	modal_instance = modal.Instance

	const box = modal.Box
	const search = box.TextBox
	search.Size = UDim2.new(1, -20, 0, 22)
	search.PlaceholderText = "Search name, rarity, stat (e.g. blue, attack, cogs)..."
	search.LayoutOrder = 1

	const catalog, buffsMod, buffs = load_catalog()
	const preset = RBC.preset(Config.State)

	const status_lbl = Instance.new("TextLabel")
	status_lbl.BackgroundTransparency = 1
	status_lbl.Font = Enum.Font.GothamMedium
	status_lbl.TextColor3 = Color3.fromRGB(200, 205, 214)
	status_lbl.TextSize = 12
	status_lbl.TextXAlignment = Enum.TextXAlignment.Left
	status_lbl.Size = UDim2.new(1, -20, 0, 18)
	status_lbl.LayoutOrder = 2
	status_lbl.Parent = box

	-- Rarity filter chips
	const rarity_bar = Instance.new("Frame")
	rarity_bar.BackgroundTransparency = 1
	rarity_bar.Size = UDim2.new(1, -20, 0, 22)
	rarity_bar.LayoutOrder = 3
	const rl = Instance.new("UIListLayout")
	rl.FillDirection = Enum.FillDirection.Horizontal
	rl.Padding = UDim.new(0, 4)
	rl.SortOrder = Enum.SortOrder.LayoutOrder
	rl.Parent = rarity_bar
	rarity_bar.Parent = box

	-- Quick action buttons
	const action_bar = Instance.new("Frame")
	action_bar.BackgroundTransparency = 1
	action_bar.Size = UDim2.new(1, -20, 0, 22)
	action_bar.LayoutOrder = 4
	const al = Instance.new("UIListLayout")
	al.FillDirection = Enum.FillDirection.Horizontal
	al.Padding = UDim.new(0, 4)
	al.SortOrder = Enum.SortOrder.LayoutOrder
	al.Parent = action_bar
	action_bar.Parent = box

	const list_holder = Instance.new("Frame")
	list_holder.AutomaticSize = Enum.AutomaticSize.Y
	list_holder.BackgroundTransparency = 1
	list_holder.Size = UDim2.new(1, -20, 0, 0)
	list_holder.LayoutOrder = 5
	AddListLayout(list_holder, 5)
	list_holder.Parent = box

	const names: { string } = {}
	for name, def in catalog do
		if type(name) == "string" and type(def) == "table" then
			table.insert(names, name)
		end
	end
	const rarity_rank: { [string]: number } = { Legendary = 1, Epic = 2, Rare = 3, Common = 4 }
	table.sort(names, function(a, b)
		const ra = rarity_rank[tostring(catalog[a].Rarity)] or 9
		const rb = rarity_rank[tostring(catalog[b].Rarity)] or 9
		if ra ~= rb then
			return ra < rb
		end
		return a < b
	end)

	const cards: { UpgradeCard } = {}
	local active_rarity = "All"

	const function update_card_visual(
		card: UpgradeCard,
		selected: { [string]: boolean? },
		caps: { [string]: number? }
	)
		const on = selected[card.Name] == true
		card.Check.Text = if on then "✓" else ""
		card.Check.BackgroundColor3 = if on then Color3.fromRGB(58, 155, 86) else Color3.fromRGB(48, 52, 60)
		card.Frame.BackgroundColor3 = if on then Color3.fromRGB(36, 52, 42) else Color3.fromRGB(32, 35, 42)
		const cap_lbl = card.CapLabel
		if cap_lbl then
			const cap = effective_cap(caps, card.Name, card.MaxStacks)
			const limited = cap < card.MaxStacks
			cap_lbl.Text = `{cap} / {card.MaxStacks}`
			cap_lbl.TextColor3 = if limited then Color3.fromRGB(255, 206, 92) else Color3.fromRGB(178, 184, 196)
		end
	end

	const function refresh_status_and_visuals()
		const selected = clone_selection()
		const caps = clone_caps()
		local count = 0
		for _, on in selected do
			if on then
				count += 1
			end
		end
		status_lbl.Text = string.format(
			"Selected: %d / %d  |  Filter: %s  |  Hive Preset: %s (LVL 1 stats)",
			count,
			#names,
			active_rarity,
			preset
		)
		for _, card in cards do
			update_card_visual(card, selected, caps)
		end
	end

	const function apply_selection(selected: { [string]: boolean? })
		Config.Set("rbc_upgrade_selected", selected)
		refresh_status_and_visuals()
	end

	const function apply_cap(name: string, max_stacks: number, next_cap: number)
		const caps = clone_caps()
		const clamped = math.clamp(math.floor(next_cap), 1, math.max(1, max_stacks))
		caps[name] = if clamped < max_stacks then clamped else nil
		Config.Set("rbc_upgrade_max_stacks", caps)
		refresh_status_and_visuals()
	end

	const function apply_filters()
		const q = string.lower(search.Text or "")
		for _, card in cards do
			const r_ok = active_rarity == "All" or card.Rarity == active_rarity
			const q_ok = q == "" or string.find(card.SearchText, q, 1, true) ~= nil
			card.Frame.Visible = r_ok and q_ok
		end
	end

	const rarity_btns: { [string]: TextButton } = {}
	const function set_rarity(r: string)
		active_rarity = r
		for key, btn in rarity_btns do
			btn.BackgroundColor3 = if key == r then Color3.fromRGB(68, 114, 196) else Utils.ObjectColor
		end
		apply_filters()
		refresh_status_and_visuals()
	end

	for idx, r in { "All", "Legendary", "Epic", "Rare", "Common" } do
		const btn = make_chip(rarity_bar, r, if r == "Legendary" then 78 else 64)
		btn.LayoutOrder = idx
		if r ~= "All" then
			btn.TextColor3 = RARITY_COLORS[r]
		end
		rarity_btns[r] = btn
		btn.Activated:Connect(function()
			set_rarity(r)
		end)
	end

	const btn_cake = make_chip(action_bar, "Party Cake", 78)
	btn_cake.LayoutOrder = 1
	btn_cake.Activated:Connect(function()
		apply_selection({ Autocomplete = true, DDoS = true })
	end)

	const btn_preset = make_chip(action_bar, `Match {preset}`, 86)
	btn_preset.LayoutOrder = 2
	btn_preset.Activated:Connect(function()
		const sel: { [string]: boolean? } = {}
		for _, card in cards do
			if card.PresetScore > 0 then
				sel[card.Name] = true
			end
		end
		apply_selection(sel)
	end)

	const btn_vis = make_chip(action_bar, "Select Visible", 92)
	btn_vis.LayoutOrder = 3
	btn_vis.Activated:Connect(function()
		const sel = clone_selection()
		for _, card in cards do
			if card.Frame.Visible then
				sel[card.Name] = true
			end
		end
		apply_selection(sel)
	end)

	const btn_clear = make_chip(action_bar, "Clear All", 70)
	btn_clear.LayoutOrder = 4
	btn_clear.Activated:Connect(function()
		Config.Set("rbc_upgrade_max_stacks", {})
		apply_selection({})
	end)

	if #names == 0 then
		const empty = Instance.new("TextLabel")
		empty.BackgroundTransparency = 1
		empty.Font = Enum.Font.GothamMedium
		empty.Text = "Could not load ReplicatedStorage.RBCUpgrades.GetUpgrades()."
		empty.TextColor3 = Color3.fromRGB(255, 110, 90)
		empty.TextSize = 13
		empty.TextWrapped = true
		empty.Size = UDim2.new(1, 0, 0, 36)
		empty.Parent = list_holder
	end

	for idx, name in names do
		const def = catalog[name]
		const rarity = tostring(def.Rarity or "Common")
		const max_stacks = tonumber(def.MaxStacks) or 1
		const desc = if type(def.Description) == "string" then def.Description else ""
		const rich_stats, plain_stats = get_stat_lines(buffsMod, buffs, name, def)
		const r_color = RARITY_COLORS[rarity] or RARITY_COLORS.Common

		const frame = Instance.new("Frame")
		frame.AutomaticSize = Enum.AutomaticSize.Y
		frame.BackgroundColor3 = Color3.fromRGB(32, 35, 42)
		frame.BorderSizePixel = 0
		frame.Size = UDim2.new(1, 0, 0, 0)
		frame.LayoutOrder = idx
		AddCorner(frame, 5)
		AddPadding(frame, { Left = 8, Right = 8, Top = 6, Bottom = 6 })
		frame.Parent = list_holder

		const check = Instance.new("TextButton")
		check.AutoButtonColor = false
		check.BackgroundColor3 = Color3.fromRGB(48, 52, 60)
		check.BorderSizePixel = 0
		check.Font = Enum.Font.GothamBold
		check.Text = ""
		check.TextColor3 = Color3.new(1, 1, 1)
		check.TextSize = 15
		check.Position = UDim2.fromOffset(0, 2)
		check.Size = UDim2.fromOffset(22, 22)
		AddCorner(check, 4)
		check.Parent = frame

		const content = Instance.new("Frame")
		content.AutomaticSize = Enum.AutomaticSize.Y
		content.BackgroundTransparency = 1
		content.Position = UDim2.fromOffset(30, 0)
		content.Size = UDim2.new(1, -30, 0, 0)
		AddListLayout(content, 2)
		content.Parent = frame

		const title = Instance.new("TextLabel")
		title.AutomaticSize = Enum.AutomaticSize.Y
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBold
		title.RichText = true
		title.Text = `<b>{escape_rich(name)}</b>  <font size="11" color="#9aa0ac">[{escape_rich(rarity)} | Max {max_stacks}]</font>`
		title.TextColor3 = r_color
		title.TextSize = 13
		title.TextWrapped = true
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.Size = UDim2.new(1, 0, 0, 0)
		title.LayoutOrder = 1
		title.Parent = content

		if desc ~= "" then
			const desc_lbl = Instance.new("TextLabel")
			desc_lbl.AutomaticSize = Enum.AutomaticSize.Y
			desc_lbl.BackgroundTransparency = 1
			desc_lbl.Font = Enum.Font.Gotham
			desc_lbl.Text = desc
			desc_lbl.TextColor3 = Color3.fromRGB(185, 190, 200)
			desc_lbl.TextSize = 11
			desc_lbl.TextWrapped = true
			desc_lbl.TextXAlignment = Enum.TextXAlignment.Left
			desc_lbl.Size = UDim2.new(1, 0, 0, 0)
			desc_lbl.LayoutOrder = 2
			desc_lbl.Parent = content
		end

		if #rich_stats > 0 then
			const stats_lbl = Instance.new("TextLabel")
			stats_lbl.AutomaticSize = Enum.AutomaticSize.Y
			stats_lbl.BackgroundTransparency = 1
			stats_lbl.Font = Enum.Font.GothamMedium
			stats_lbl.RichText = true
			stats_lbl.Text = table.concat(rich_stats, "  •  ")
			stats_lbl.TextColor3 = Color3.fromRGB(220, 224, 232)
			stats_lbl.TextSize = 11
			stats_lbl.TextWrapped = true
			stats_lbl.TextXAlignment = Enum.TextXAlignment.Left
			stats_lbl.Size = UDim2.new(1, 0, 0, 0)
			stats_lbl.LayoutOrder = 3
			stats_lbl.Parent = content
		end

		local cap_lbl: TextLabel? = nil
		if max_stacks > 1 then
			const cap_row = Instance.new("Frame")
			cap_row.BackgroundTransparency = 1
			cap_row.Size = UDim2.new(1, 0, 0, 20)
			cap_row.LayoutOrder = 4
			const crl = Instance.new("UIListLayout")
			crl.FillDirection = Enum.FillDirection.Horizontal
			crl.VerticalAlignment = Enum.VerticalAlignment.Center
			crl.Padding = UDim.new(0, 4)
			crl.SortOrder = Enum.SortOrder.LayoutOrder
			crl.Parent = cap_row
			cap_row.Parent = content

			const cap_title = Instance.new("TextLabel")
			cap_title.BackgroundTransparency = 1
			cap_title.Font = Enum.Font.Gotham
			cap_title.Text = "Buy up to:"
			cap_title.TextColor3 = Color3.fromRGB(165, 172, 185)
			cap_title.TextSize = 11
			cap_title.TextXAlignment = Enum.TextXAlignment.Left
			cap_title.Size = UDim2.fromOffset(58, 18)
			cap_title.LayoutOrder = 1
			cap_title.Parent = cap_row

			const btn_minus = make_chip(cap_row, "-", 22)
			btn_minus.Size = UDim2.fromOffset(22, 18)
			btn_minus.LayoutOrder = 2

			const lbl = Instance.new("TextLabel")
			lbl.BackgroundTransparency = 1
			lbl.Font = Enum.Font.GothamBold
			lbl.Text = `{max_stacks} / {max_stacks}`
			lbl.TextColor3 = Color3.fromRGB(178, 184, 196)
			lbl.TextSize = 11
			lbl.Size = UDim2.fromOffset(56, 18)
			lbl.LayoutOrder = 3
			lbl.Parent = cap_row
			cap_lbl = lbl

			const btn_plus = make_chip(cap_row, "+", 22)
			btn_plus.Size = UDim2.fromOffset(22, 18)
			btn_plus.LayoutOrder = 4

			const btn_max = make_chip(cap_row, "Max", 36)
			btn_max.Size = UDim2.fromOffset(36, 18)
			btn_max.LayoutOrder = 5

			btn_minus.Activated:Connect(function()
				const cur = effective_cap(clone_caps(), name, max_stacks)
				apply_cap(name, max_stacks, cur - 1)
			end)
			btn_plus.Activated:Connect(function()
				const cur = effective_cap(clone_caps(), name, max_stacks)
				apply_cap(name, max_stacks, cur + 1)
			end)
			btn_max.Activated:Connect(function()
				apply_cap(name, max_stacks, max_stacks)
			end)
		end

		const card: UpgradeCard = {
			Name = name,
			Rarity = rarity,
			SearchText = string.lower(name .. " " .. rarity .. " " .. desc .. " " .. plain_stats),
			Frame = frame,
			Check = check,
			PresetScore = compute_preset_score(def, preset),
			MaxStacks = max_stacks,
			CapLabel = cap_lbl,
		}
		table.insert(cards, card)

		check.Activated:Connect(function()
			const sel = clone_selection()
			if sel[name] then
				sel[name] = nil
			else
				sel[name] = true
			end
			apply_selection(sel)
		end)
	end

	search:GetPropertyChangedSignal("Text"):Connect(apply_filters)
	set_rarity("All")

	modal.Instance.Destroying:Once(function()
		modal_instance = nil
	end)
end
