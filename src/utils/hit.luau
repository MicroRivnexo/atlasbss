const Types = require("@s/types")

return function(items: Types.AvoidMap, start_position: Vector3, end_position: Vector3, disks: Types.AvoidMap?): boolean
	const start_x, start_y, start_z = start_position.X, start_position.Y, start_position.Z
	const dx = end_position.X - start_x
	const height = end_position.Y - start_y
	const dz = end_position.Z - start_z

	const horizontal_sq = dx * dx + dz * dz
	const length_sq = horizontal_sq + height * height
	-- stylua: ignore

	for avoid, radius in items do
		const center = if typeof(avoid) == "Vector3" then avoid else avoid.Position
		const radius_sq = radius * radius
		-- Crosshairs are horizontal disks. Jumping over one still triggers
		-- it, while other obstacles retain the existing 3D distance test.
		const disk = disks and disks[avoid]
		const dy = if disk then 0 else height
		const path_dist_sq = if disk then horizontal_sq else length_sq

		-- Diff between start and avoid center
		const dx_avoid, dy_avoid, dz_avoid = center.X - start_x, if disk then 0 else center.Y - start_y, center.Z - start_z

		-- If endpos is inside avoidpos range
		const dx_end, dy_end, dz_end = dx_avoid - dx, dy_avoid - dy, dz_avoid - dz
		if dx_end * dx_end + dy_end * dy_end + dz_end * dz_end < radius_sq then return true end

		-- If startpos is inside avoidpos range allow it so player can escape
		const start_dist_sq = dx_avoid * dx_avoid + dy_avoid * dy_avoid + dz_avoid * dz_avoid
		if start_dist_sq <= radius_sq then
			if disk and dx_avoid * dx + dz_avoid * dz > 0 then return true end
			continue
		end

		-- If closest point of path is inside range (dont check ends again)
		const dot_product = dx_avoid * dx + dy_avoid * dy + dz_avoid * dz

		if dot_product > 0 and dot_product < path_dist_sq then
			const path_scale = dot_product / path_dist_sq

			const dx_path = dx_avoid - dx * path_scale
			const dy_path = dy_avoid - dy * path_scale
			const dz_path = dz_avoid - dz * path_scale

			if dx_path * dx_path + dy_path * dy_path + dz_path * dz_path < radius_sq then
				return true
			end
		end
	end

	return false
end
