const Types = require("@s/types")

export type PuppyBallData = {
	read Ball: BasePart,
	Ready: boolean,
	CooldownUntil: number,
	LastKickAt: number,
	LastTouchedAt: number,
	KickCount: number,
}

export type FetchTokenData = {
	read Pos: Vector3,
	read Time: number,
}

export type PuppyBallState = {
	PuppyBall: { [Instance]: PuppyBallData? },
	FetchToken: FetchTokenData?,
}

return function(items: Types.ItemsState)
	items.PuppyBall = {}
	items.FetchToken = nil
end
