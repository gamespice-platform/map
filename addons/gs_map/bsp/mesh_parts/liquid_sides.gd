class_name GSMapLiquidSides
extends RefCounted
## Which liquid faces are the upright walls of a volume of water, which the mesh does not draw.
## Only the surface of a pool shows in the original; the walls drawn as translucent boxes read
## as ghost boxes under whatever stands in the water.

var _volumes: Dictionary = {}    # model -> whether its liquid faces are the walls of a volume


## Whether [param rec] is an upright side of a liquid volume: its model has liquid faces looking at
## three or more horizontal directions. A lone upright liquid face (a waterfall) stays.
func is_side(rec: Dictionary, surfaces: Array, blob: PackedByteArray) -> bool:
	if not rec.get("water", false) or rec.has("glass"):
		return false
	if absf(_first_normal(rec, blob).y) > 0.5:
		return false
	var model := int(rec["model"])
	if not _volumes.has(model):
		var dirs := {}
		for r: Dictionary in surfaces:
			if int(r["model"]) == model and r.get("water", false):
				var n := _first_normal(r, blob)
				if absf(n.y) <= 0.5:
					dirs[Vector2i(roundi(n.x), roundi(n.z))] = true
		_volumes[model] = dirs.size() >= 3
	return _volumes[model]


func _first_normal(rec: Dictionary, blob: PackedByteArray) -> Vector3:
	var q := int(rec["normal_offset"])
	return blob.slice(q, q + 12).to_vector3_array()[0]
