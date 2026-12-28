class_name GSMapMoverPress
extends RefCounted
## Whom a moving mover presses against. gs-sim tests the box of the whole model; a rider between the parts of a hollow
## lift, or on the plate at its bottom, is in that box and in nobody's way, so a body only counts once it is in a part.

## Metres a body may overlap a part before it is in its way: the rounding of standing on it.
const SKIN := 0.05
## Seconds between a blocked body's hits.
const HURT_PERIOD := 0.25

## Steps in a row each body was in a part, and the tick it was last hurt, by id.
var _steps: Dictionary[Variant, int] = {}
var _hurt_at: Dictionary[Variant, int] = {}
var _parts: Array[AABB] = []


## Steps in a row the body [param info], which gs-sim says blocks the mover, was in a part of [param model]; 0 for none.
# hot-script: rules asked only of a body gs-sim says is stuck
func count(model: Node3D, info: Dictionary) -> int:
	if not _in_a_part(model, info):
		_steps.erase(info["id"])
		return 0
	var n: int = _steps.get(info["id"], GSMapMoverNode.BLOCK_TICKS - 1) + 1
	_steps[info["id"]] = n
	return n


## Whether body [param id] is due for a hit; notes it.
# hot-script: rules asked only of a stuck body
func may_hurt(io: RefCounted, id: Variant) -> bool:
	if io.now - _hurt_at.get(id, -1000000) < io.ticks_for(HURT_PERIOD):
		return false
	_hurt_at[id] = io.now
	return true


# hot-script: rules once per body that gets free
func forget(id: Variant) -> void:
	_steps.erase(id)
	_hurt_at.erase(id)


## True as well when the model has no parts to ask.
# hot-script: rules asked only of a stuck body
func _in_a_part(model: Node3D, info: Dictionary) -> bool:
	if _parts.is_empty() and model != null:
		_parts = build_parts(model)
	if _parts.is_empty():
		return true
	var feet := model.transform.affine_inverse() * (info["position"] as Vector3)
	var r := maxf(float(info.get("radius", 0.4)) - SKIN, 0.01)
	var tall := maxf(float(info.get("height", 1.8)) - 2.0 * SKIN, 0.01)
	var body := AABB(feet + Vector3(-r, SKIN, -r), Vector3(2.0 * r, tall, 2.0 * r))
	for part in _parts:
		if part.intersects(body):
			return true
	return false


## The box of each convex part of [param model]'s own body, in the model's space.
static func build_parts(model: Node3D) -> Array[AABB]:
	var out: Array[AABB] = []
	for body: Node3D in model.find_children("*", "AnimatableBody3D", false, false):
		for cs: CollisionShape3D in body.find_children("*", "CollisionShape3D", false, false):
			var hull := cs.shape as ConvexPolygonShape3D
			if hull == null or hull.points.is_empty():
				continue
			var box := AABB(hull.points[0], Vector3.ZERO)
			for p in hull.points:
				box = box.expand(p)
			out.append(body.transform * (cs.transform * box))
	return out
