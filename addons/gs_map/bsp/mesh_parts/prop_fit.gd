class_name GSMapPropFit
extends RefCounted

## Fits a library stand-in to the original model's measured box (a prop record's `collide` or `bounds`: {box, at, yaw},
## metres, Godot axes, `at` its world centre) instead of only its longest side to the record's `size`.


## A side of the original's box thinner than this (metres: a sign, a pane, a pipe's depth) decides neither the turn nor the scale
## when two others are thicker; the stand-in's own thickness there is its own.
const THIN := 0.12
## How much worse (spread of log side ratios) the quarter turn must not be for it to replace the record's own facing.
const TURN_MARGIN := 0.15
## A side this many times the two others makes a box or a stand-in long (a pipe, a beam, a strut), so it has an axis to
## stand up or lay down (gs-map-convert `propfit.LONG_AXIS`).
const LONG_AXIS := 3.0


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


## Turns, scales and moves [param n] (its yaw, tilt and the stand-in facing already set) so its drawn box [param native] (the
## meshes' box in [param n]'s own space, unscaled) matches the original's box [param src]: the quarter turn about the model's own
## up whose sides are nearest the original's (the record's own facing unless the other is clearly nearer), the largest uniform
## scale not drawing it bigger than the original on any side it measures, its lowest point on the original's bottom and its
## middle on the original's middle. A long stand-in whose long axis is upright while the original's lies flat, or the
## other way, is first stood up or laid down. [param limit] above 1 (the record's [code]stretch[/code]) then lets each
## side grow toward the original's, none scaled more than that many times the least scaled one (only along the model's
## axes that run along the box's, so an odd tilt is left as it is). A tilted record's box is the tilted model's box, upright in the yaw's frame
## (gs-map-convert `standins._turned`), so the tilted drawn box is what is compared.
static func fit(n: Node3D, src: Dictionary, native: AABB, limit: float = 1.0) -> void:
	var b := _box(src)
	var f := _frame(src)
	var base := n.basis.orthonormalized()
	var best_basis := base
	var best_spread := INF
	var best_k := 1.0
	for turn: float in [0.0, 90.0]:
		var basis := base * Basis(Vector3.UP, deg_to_rad(turn))
		var d := (Transform3D(f.basis.inverse() * basis, Vector3.ZERO) * native).size
		var long_box := _long_axis(b)
		var long_drawn := _long_axis(d)
		if long_box >= 0 and long_drawn >= 0 and long_box != long_drawn and (long_box == 1 or long_drawn == 1):
			basis = Basis(f.basis[3 - long_box - long_drawn].normalized(), PI * 0.5) * basis
			d = (Transform3D(f.basis.inverse() * basis, Vector3.ZERO) * native).size
		var r := _log_ratios(b, d)
		if r.is_empty():
			return
		var spread := _spread(r) + (TURN_MARGIN if turn > 0.0 else 0.0)
		if spread < best_spread:
			best_spread = spread
			best_basis = basis
			best_k = exp(r.reduce(func(m: float, v: float) -> float: return minf(m, v), INF))
	n.basis = best_basis
	n.scale = Vector3.ONE * best_k if limit <= 1.0 \
			else _stretched(f.basis.inverse() * best_basis, native, b, best_k, limit)
	var drawn := Transform3D(n.basis, Vector3.ZERO) * native
	var middle := drawn.get_center()
	var bottom := f * Vector3(0.0, -b.y * 0.5, 0.0)
	n.position = Vector3(bottom.x - middle.x, bottom.y - drawn.position.y, bottom.z - middle.z)


## The axis of [param v] at least [constant LONG_AXIS] times both others, or -1.
static func _long_axis(v: Vector3) -> int:
	var i := v.max_axis_index()
	return i if v[i] >= LONG_AXIS * maxf(v[(i + 1) % 3], v[(i + 2) % 3]) else -1


## The node scale of a stand-in turned by [param local] (in the original box's frame) and drawn at [param k], with each
## side short of the box [param b] grown toward it by at most [param limit] (gs-map-convert `propfit.stretched`). A thin
## side keeps the stand-in's own thickness, and so does a local axis not along one of the box's.
static func _stretched(local: Basis, native: AABB, b: Vector3, k: float, limit: float) -> Vector3:
	var d := (Transform3D(local, Vector3.ZERO) * native).size * k
	var out := Vector3.ONE * k
	for i in 3:
		var axis: Vector3 = local[i]
		var j := axis.abs().max_axis_index()
		if absf(axis[j]) > 0.999 and b[j] > THIN:
			out[i] = k * clampf(b[j] / maxf(d[j], 0.0001), 1.0, limit)
	return out


## A record's pitch and roll ([code]tilt[/code]: [pitch, roll], Source degrees, written by gs-map-convert when either is not 0)
## as a turn in Godot axes, applied before the yaw: Source's AngleMatrix(pitch, 0, roll) moved into Godot axes, the same 3x3 as
## gs-map-convert `props.tilt_godot`. Identity for an upright record or a malformed one.
static func tilt_basis(rec: Dictionary) -> Basis:
	var t: Variant = rec.get("tilt", null)
	if not t is Array or (t as Array).size() < 2:
		return Basis.IDENTITY
	var pitch := float(t[0])
	var roll := float(t[1])
	if not is_finite(pitch) or not is_finite(roll) or (is_zero_approx(pitch) and is_zero_approx(roll)):
		return Basis.IDENTITY
	# Source's pitch turns about its +y (Godot -z), its roll about its +x (Godot +x); the pitch is outermost.
	return Basis(Vector3.FORWARD, deg_to_rad(pitch)) * Basis(Vector3.RIGHT, deg_to_rad(roll))


## The turn a stand-in is drawn at: [param facing_degrees] (the stand-in's own front onto Source's +x), then the record's
## [method tilt_basis], then its yaw about the world's up.
static func placed_basis(rec: Dictionary, facing_degrees: float) -> Basis:
	return Basis(Vector3.UP, deg_to_rad(float(rec.get("yaw", 0.0)))) * tilt_basis(rec) \
			* Basis(Vector3.UP, deg_to_rad(facing_degrees))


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
static func misfit(n: Node3D, src: Dictionary) -> Dictionary:  # hot-script: rules runs while a file loads. Per-tick work here: WRITE IT IN RUST.
	var b := _box(src)
	var drawn := _frame(src).affine_inverse() * n.transform * GSMapBspMesh._local_aabb(n)
	var c := drawn.get_center()
	return {"bottom": drawn.position.y + b.y * 0.5, "across": Vector2(c.x, c.z).length(),
			"ratio": Vector3(drawn.size.x / maxf(b.x, 0.001), drawn.size.y / maxf(b.y, 0.001), drawn.size.z / maxf(b.z, 0.001))}


## The original's box sides, or zero when [param src] has none.
# hot-script: rules runs while a file loads. Per-tick work here: WRITE IT IN RUST.
static func _box(src: Dictionary) -> Vector3:
	var d: Variant = src.get("box", null)
	if not d is Array or (d as Array).size() < 3:
		return Vector3.ZERO
	return Vector3(float(d[0]), float(d[1]), float(d[2]))


## The original's box frame: turned by its yaw about its world centre.
# hot-script: rules runs while a file loads. Per-tick work here: WRITE IT IN RUST.
static func _frame(src: Dictionary) -> Transform3D:
	var at: Array = src.get("at", [0, 0, 0])
	return Transform3D(Basis(Vector3.UP, deg_to_rad(float(src.get("yaw", 0.0)))), Vector3(float(at[0]), float(at[1]), float(at[2])))
