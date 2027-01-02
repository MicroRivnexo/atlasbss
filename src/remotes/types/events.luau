const Types = require("@s/types")

export type ItemData = {
	Name: Types.Material | Types.PlanterTypeDisplayName | "Sprinkler Builder" | "Coconut" | "Whirligig" | "Magic Bean"
		| "Loaded Dice" | "Smooth Dice" | "Field Dice" | "Glitter",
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

export type RoboBearQuest = { Tasks: { { [string]: any } }, Reward: number, StartValues: { number }? }
export type RoboBearLog = { ActiveChallenge: { [string]: any }? }
export type RoboBearInbound = {
	RoboBearBeeSelect: (slots: { { number | string } }, second: unknown, third: unknown) -> (),
	RoboBearUpgradeSelect: (offers: { "None" | { string | number | boolean } }, second: unknown) -> (),
	RoboBearQuestSelect: (options: { RoboBearQuest }, rerollLimit: number) -> (),
	RoboBearRoundStart: (challenges: RoboBearLog, serverTime: number) -> (),
	RoboBearRoundEnd: (challenges: RoboBearLog, rewards: { unknown }?) -> (),
	RoboBearChallengeEnd: (challenges: RoboBearLog, result: { Rewards: { unknown } }) -> (),
}

export type Events = {
	-- Protocol types only. The RBC observer never invokes these.
	RoboBearBeeSelect: (index: number) -> (),
	RoboBearUpgradeSelect: (index: number) -> (),
	RoboBearUpgradeLock: (index: number, locked: boolean) -> (),
	RoboBearQuestSelect: (index: number) -> (),
	RoboBearRoundStart: () -> (),
	RoboBearClaimRewards: () -> (),
	RoboBearReroll: () -> (),
	RoboBearRoundEnd: (isQuit: boolean) -> (),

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
