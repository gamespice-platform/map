class_name GSMapPropFit
extends RefCounted

## Fits a library stand-in to the original model's measured box (a prop record's `collide` or `bounds`: {box, at, yaw},
## metres, Godot axes, `at` its world centre) instead of only its longest side to the record's `size`.


## A side of the original's box thinner than this (metres: a sign, a pane, a pipe's depth) decides neither the turn nor the scale
## when two others are thicker; the stand-in's own thickness there is its own.
const THIN := 0.12
## How much worse (spread of log side ratios) the quarter turn must not be for it to replace the record's own facing.
const TURN_MARGIN := 0.15


## The original's box of [param rec] ([code]collide[/code], else [code]bounds[/code]) when it can place a stand-in, else {}:
## a block (`box`) and a 3D-sky copy (whose bounds were not moved with it) keep the longest-side fit.
static func source_box(rec: Dictionary) -> Dictionary:
	if rec.has("box") or rec.get("sky3d", false):
		return {}
	var src: Variant = rec.get("collide", rec.get("bounds", null))
	if not src is Dictionary or not (src as Dictionary).has("at"):
		return {}
	var b := _box(src)
	return src if minf(minf(b.x, b.y), b.z) > 0.001 else {}


## Turns, scales and moves [param n] (its yaw and the stand-in facing already set) so its drawn box [param native] (the meshes'
## box in [param n]'s own space, unscaled) matches the original's box [param src]: the quarter turn whose sides are nearest the
## original's (the record's own facing unless the other is clearly nearer), the largest uniform scale not drawing it bigger than
## the original on any side it measures, its bottom on the original's bottom and its middle on the original's middle.
static func fit(n: Node3D, src: Dictionary, native: AABB) -> void:
	var b := _box(src)
	var f := _frame(src)
	var best_turn := 0.0
	var best_spread := INF
	var best_k := 1.0
	for turn: float in [0.0, 90.0]:
		var basis := Basis(Vector3.UP, n.rotation.y + deg_to_rad(turn))
		var d := (Transform3D(f.basis.inverse() * basis, Vector3.ZERO) * native).size
		var r := _log_ratios(b, d)
		if r.is_empty():
			return
		var spread := _spread(r) + (TURN_MARGIN if turn > 0.0 else 0.0)
		if spread < best_spread:
			best_spread = spread
			best_turn = turn
			best_k = exp(r.reduce(func(m: float, v: float) -> float: return minf(m, v), INF))
	n.rotation.y += deg_to_rad(best_turn)
	n.scale = Vector3.ONE * best_k
	var middle := n.basis * native.get_center()
	var bottom := f * Vector3(0.0, -b.y * 0.5, 0.0)
	n.position = Vector3(bottom.x - middle.x, bottom.y - native.position.y * best_k, bottom.z - middle.z)


## ln(original / drawn) per side the fit goes by (the thin ones left out when two are thicker); [] when the drawn box is flat.
static func _log_ratios(b: Vector3, d: Vector3) -> Array[float]:
	var out: Array[float] = []
	var thick := 0
	for i in 3:
		thick += 1 if b[i] > THIN else 0
	for i in 3:
		if d[i] <= 0.0001:
			return [] as Array[float]
		if thick < 2 or b[i] > THIN:
			out.append(log(b[i] / d[i]))
	return out


## The largest distance of a log ratio from their mean: 0 when the stand-in is the original's shape at some scale.
static func _spread(r: Array[float]) -> float:
	var mean := 0.0
	for v in r:
		mean += v / r.size()
	var worst := 0.0
	for v in r:
		worst = maxf(worst, absf(v - mean))
	return worst


## [param n]'s drawn box (its meshes under its transform, [param n] not in a tree) measured in the frame of [param src]:
## `bottom` (metres the drawn bottom is above the original's, + floats), `across` (metres its centre is off the original's
## across the ground) and `ratio` (drawn side over the original's, per axis of the original's frame).
static func misfit(n: Node3D, src: Dictionary) -> Dictionary:
	var b := _box(src)
	var drawn := _frame(src).affine_inverse() * n.transform * GSMapBspMesh._local_aabb(n)
	var c := drawn.get_center()
	return {"bottom": drawn.position.y + b.y * 0.5, "across": Vector2(c.x, c.z).length(),
			"ratio": Vector3(drawn.size.x / maxf(b.x, 0.001), drawn.size.y / maxf(b.y, 0.001), drawn.size.z / maxf(b.z, 0.001))}


## The original's box sides, or zero when [param src] has none.
static func _box(src: Dictionary) -> Vector3:
	var d: Variant = src.get("box", null)
	if not d is Array or (d as Array).size() < 3:
		return Vector3.ZERO
	return Vector3(float(d[0]), float(d[1]), float(d[2]))


## The original's box frame: turned by its yaw about its world centre.
static func _frame(src: Dictionary) -> Transform3D:
	var at: Array = src.get("at", [0, 0, 0])
	return Transform3D(Basis(Vector3.UP, deg_to_rad(float(src.get("yaw", 0.0)))), Vector3(float(at[0]), float(at[1]), float(at[2])))
