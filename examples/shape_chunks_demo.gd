extends "suite_base.gd"

## GSMapShapeChunks: a static body's shapes split across part bodies of a fixed size, each part with the root's
## collision settings, metadata and groups, rays hitting every part, and a big body freeing in linear time. Headless.


func _ready() -> void:
	GSLog.set_level(GSLog.Level.OFF)
	_run.call_deferred()


func _run() -> void:
	print("gs-map shape chunks")
	_test_split()
	await _test_rays()
	_test_free_time()
	_finish(9 + 2 + 1, 3)


func _test_split() -> void:
	_section("shapes split into bodies of per_body, parts copy the root's settings")
	var root := StaticBody3D.new()
	root.collision_layer = 5
	root.collision_mask = 0
	root.set_meta(&"hull_kind", "solid")
	root.add_to_group(&"world_bodies", true)
	var made: Array[StaticBody3D] = []
	var chunks := GSMapShapeChunks.new(root, 4, func(p: StaticBody3D) -> void: made.append(p))
	for i in 10:
		var box := BoxShape3D.new()
		chunks.add_shape(box, Transform3D(Basis.IDENTITY, Vector3(i, 0, 0)))
	var bodies := GSMapShapeChunks.bodies_of(root)
	_check(bodies.size() == 3 and chunks.parts == 2 and made.size() == 2, "10 shapes at 4 a body: the root and 2 parts (%d bodies)" % bodies.size())
	_check(GSMapShapeChunks.shape_count(root) == 10 and chunks.shapes == 10, "every shape is on one of them")
	_check(GSMapShapeChunks._direct_shapes(root) == 4 and GSMapShapeChunks._direct_shapes(bodies[2]) == 2, "the root fills first, the last part holds the rest")
	var part := bodies[1]
	_check(part.collision_layer == 5 and part.collision_mask == 0, "a part has the root's layer and mask")
	_check(str(part.get_meta(&"hull_kind", "")) == "solid" and part.is_in_group(&"world_bodies"), "and its metadata and groups")
	_check(String(part.name).begins_with(String(GSMapShapeChunks.PART_NAME)) and part.get_parent() == root, "named ShapePart, directly under the root")
	root.collision_layer = 9
	GSMapShapeChunks.sync_parts(root)
	_check(part.collision_layer == 9, "sync_parts copies a changed layer down")
	var whole := StaticBody3D.new()
	var none := GSMapShapeChunks.new(whole, 0)
	for i in 600:
		none.add_shape(BoxShape3D.new())
	_check(GSMapShapeChunks.bodies_of(whole).size() == 1 and GSMapShapeChunks.shape_count(whole) == 600, "per_body 0 keeps every shape on the root")
	var defaulted := GSMapShapeChunks.new(StaticBody3D.new())
	_check(defaulted.per_body == GSMapShapeChunks.per_body_default and GSMapShapeChunks.DEFAULT_PER_BODY == 256, "-1 takes the process default, 256")
	defaulted.root.free()
	whole.free()
	root.free()
	_done()


func _test_rays() -> void:
	_section("a ray hits a shape on a part body, at the root's place")
	var root := StaticBody3D.new()
	root.position = Vector3(0, 0, 100)
	var chunks := GSMapShapeChunks.new(root, 2)
	for i in 5:
		var box := BoxShape3D.new()
		box.size = Vector3.ONE
		chunks.add_shape(box, Transform3D(Basis.IDENTITY, Vector3(i * 3, 0, 0)))
	add_child(root)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := root.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(12, 5, 100), Vector3(12, -5, 100)))
	_check(not hit.is_empty() and hit.get("collider") is StaticBody3D and hit["collider"] != root, "the fifth box (on the third body) is hit: %s" % str(hit.get("collider")))
	_check(not hit.is_empty() and absf((hit["position"] as Vector3).y - 0.5) < 0.01, "on its top face, moved with the root")
	root.queue_free()
	_done()


func _test_free_time() -> void:
	_section("20,000 boxes split at 256 a body free fast")
	var root := StaticBody3D.new()
	var chunks := GSMapShapeChunks.new(root)
	var shape := BoxShape3D.new()
	for i in 20000:
		chunks.add_shape(shape, Transform3D(Basis.IDENTITY, Vector3(i % 100, 0, floorf(i / 100.0))))
	add_child(root)
	var t := Time.get_ticks_msec()
	remove_child(root)
	root.free()
	var took := Time.get_ticks_msec() - t
	print("  freed 20,000 shapes on %d bodies in %d ms" % [chunks.parts + 1, took])
	_check(took < 5000, "freed in %d ms" % took)
	_done()
