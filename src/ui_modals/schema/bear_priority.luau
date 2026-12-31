const Types = require("@s/types")
const UI = require("@s/ui_schema/builder")

const BEARS = {
	"Black Bear",
	"Mother Bear",
	"Panda Bear",
	"Science Bear",
	"Dapper Bear",
	"Onett",
	"Spirit Bear",
	"Brown Bear",
	"Bucko Bee",
	"Riley Bee",
	"Honey Bee",
	"Polar Bear",
	"Gummy Bear",
	"Bee Bear",
}

const TOTAL = #BEARS
const folders: { Types.SchemaFolder } = {}

for _, bear in BEARS do
	const key = string.lower((string.gsub(bear, "%s+", "_")))
	table.insert(
		folders,
		UI.Folder(bear, {
			UI.Slider("Priority", `quest_bear_prio_{key}`, 1, TOTAL, 1, {
				Scale = true,
			}),
		})
	)
end

return UI.Tab("Bear Priority", "", folders)
