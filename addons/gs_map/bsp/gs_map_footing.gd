extends RefCounted
## What a collision shape is made of: the converter's `surface` word (on a hull record, or a collided surface record) as the
## `surface` meta of the shape and its [CollisionShape3D], which GameSpice Audio's footstep ray reads. Load time only, never per step.

const META := &"surface"
## Grid cell and tolerance, in metres, for matching a legacy blob's hulls to the manifest's by bounds.
const CELL := 0.25
const SLACK := 0.06


static func set_word(target: Object, word: String) -> void:
	if not word.is_empty():
		target.set_meta(META, word)


## A node gets the word its shape carries.
static func from_shape(node: CollisionShape3D) -> CollisionShape3D:
	if node.shape.has_meta(META):
		node.set_meta(META, node.shape.get_meta(META))
	return node


## Tags a legacy blob's convex shapes (built by the game, not from this manifest) from the hull with the same bounds. Returns how many.
static func tag_legacy(world: RefCounted, solids: Array[CollisionShape3D]) -> int:
	var cells: Dictionary[Vector3i, Array] = {}
	for model: int in world.models():
		var recs: Array = world.hulls.filter(func(r: Dictionary) -> bool: return int(r["model"]) == model and str(r.get("surface", "")) != "")
		if recs.is_empty():
			continue
		var origin: Vector3 = world.model_origin(model)
		var points: Array = GSMapParallelBuild.hull_points(world, recs, origin, int(world.load_threads))
		for i in recs.size():
			var box := GSMapBspMesh._points_box(points[i], origin)
			var key := _cell(box.position)
			if not cells.has(key):
				cells[key] = []
			cells[key].append([box, str(recs[i]["surface"])])
	if cells.is_empty():
		return 0
	var tagged := 0
	for s in solids:
		var word := _find(cells, GSMapBspMesh._points_box((s.shape as ConvexPolygonShape3D).points, Vector3.ZERO))
		set_word(s, word)
		tagged += 0 if word.is_empty() else 1
	return tagged


static func _cell(at: Vector3) -> Vector3i:
	return Vector3i((at / CELL).floor())


static func _find(cells: Dictionary[Vector3i, Array], have: AABB) -> String:
	var lo := _cell(have.position - Vector3.ONE * SLACK)
	var hi := _cell(have.position + Vector3.ONE * SLACK)
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				for entry: Array in cells.get(Vector3i(x, y, z), []):
					var box: AABB = entry[0]
					if have.position.distance_to(box.position) < SLACK and have.size.distance_to(box.size) < SLACK:
						return entry[1]
	return ""
