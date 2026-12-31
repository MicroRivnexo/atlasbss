const Types = require("@s/types")

export type ItemData = {
	Name: Types.Material | Types.PlanterTypeDisplayName | "Sprinkler Builder" | "Coconut" | "Whirligig" | "Magic Bean",
}

export type EquipData = {
	Type: string,
	Category: "Accessory" | "Collector",
}

export type PurchaseData = {
	Type: string,
	Category: "Eggs",
	Amount: number,
}

export type EggTypes = {
	[string]: {
		DisplayName: string,
		PluralDisplayName: string,
		DonatableToWindShrine: boolean?,
	},
}

export type Events = {
	-- RemoteEvents
	PlayerActivesCommand: (data: ItemData) -> (),
	StickerPrinterActivate: (egg_name: string) -> (),
	PlayerSettingsEvent: (setting: string, value: boolean) -> (),
	PlanterModelCollect: (actor_id: number) -> (),
	WindShrineTrigger: () -> (),
	BadgeEvent: (action: "Collect", badge_name: string) -> (),
	StickerStackActivate: (target: unknown) -> (),
	StickerDiscard: (sticker: unknown) -> (),

	-- RemoteFunctions
	WindShrineDonation: (item: string, amount: number) -> (),
	ItemPackageEvent: (action: string, data: EquipData | PurchaseData) -> boolean,
	ConstructHiveCellFromEgg: (
		col: number,
		row: number,
		egg_type: string,
		amount: number,
		allow_gifted: boolean
	) -> (number?, boolean?, unknown, unknown, unknown),
}
