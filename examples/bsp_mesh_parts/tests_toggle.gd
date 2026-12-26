extends "tests_async.gd"

const TOGGLE_FIXTURE := "res://examples/bsp_mesh/fixture"
const _SurfaceWords := preload("res://addons/gs_map/bsp/gs_map_footing.gd")

## The toggled-brush collision section of the bsp mesh suite.


## Under movers_only a func_brush keeps its col_* bodies (the io flips their layers, and a game finds them by
## name to release the legacy hull); a plain brush entity and the world model do not.
func _test_toggle_collision() -> void:
	_section("movers_only keeps the collision bodies of a toggled brush")
	var dir := "user://toggle_col"
	DirAccess.make_dir_recursive_absolute(dir)
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TOGGLE_FIXTURE + ".json"))
	doc["movers"] = []
	var f := FileAccess.open(dir + "/fixture.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	DirAccess.copy_absolute(TOGGLE_FIXTURE + ".bin", dir + "/fixture.bin")
	var brush := {"index": 9, "classname": "func_brush", "targetname": "jdoor", "parentname": "", "outputs": [], "pairs": [["model", "*1"]]}
	var plain := {"index": 9, "classname": "func_detail_made_up", "targetname": "x", "parentname": "", "outputs": [], "pairs": [["model", "*1"]]}
	var with_brush := _movers_only_world(dir + "/fixture", brush)
	var no_brush := _movers_only_world(dir + "/fixture", plain)
	_check(with_brush != null and _col_bodies(with_brush, 1) > 0, "a func_brush model has a col_ body under movers_only")
	_check(no_brush != null and _col_bodies(no_brush, 1) == 0, "an unknown brush entity's model has none")
	_check(with_brush != null and _col_bodies(with_brush, 0) == 0, "the world model still has none")
	var body := with_brush.visual.find_child("col_solid", true, false) as CollisionObject3D if with_brush != null else null
	_check(body != null and body.collision_layer != 0, "the body is solid until the io disables it")
	for w: Node in [with_brush, no_brush]:
		if w != null:
			w.free()
	_done()


func _movers_only_world(prefix: String, ent: Dictionary) -> GSMapWorld:
	var src := {"format": "gs-bsp-source", "version": 1, "entities": [ent]}
	var r := GSMapWorld.build(prefix, {}, {"doc": src, "environment": false, "draw": true, "movers_only": true})
	return r.value as GSMapWorld if r.ok else null


func _col_bodies(w: GSMapWorld, model: int) -> int:
	var n := 0
	for c in w.visual.get_children():
		if int(c.get_meta(&"model", -1)) == model:
			n += c.find_children("col_*", "CollisionObject3D", true, false).size()
	return n


## The converter's surface words reach the shapes: hulls, collided surfaces and a legacy blob's hulls matched by bounds.
func _test_surface_words() -> void:
	_section("surface words reach the collision shapes")
	var res := GSMapBspMesh.load_prefix(TOGGLE_FIXTURE)
	_check(res.ok, "the fixture reads")
	if not res.ok:
		_done()
		return
	var m: GSMapBspMesh = res.value
	var legacy: Array[CollisionShape3D] = []
	for h: Dictionary in m.hull_shapes(0):
		var cs := CollisionShape3D.new()
		cs.shape = h["shape"].duplicate()
		legacy.append(cs)
	for r: Dictionary in m.hulls:
		r["surface"] = "wood"
	for r: Dictionary in m.surfaces:
		if int(r["model"]) == 0:
			r["collide"] = true
			r["surface"] = "sand"
	m._hull_cache.clear()
	m._concave_cache.clear()
	var node := CollisionShape3D.new()
	node.shape = m.hull_shapes(0)[0]["shape"]
	_check(_SurfaceWords.from_shape(node).get_meta(&"surface", "") == "wood", "a hull's word is on its shape node")
	_check(m.concave_shapes(0)[0].get_meta(&"surface", "") == "sand", "a collided surface's word is on its shape")
	_check(_SurfaceWords.tag_legacy(m, legacy) == legacy.size() and legacy[0].get_meta(&"surface", "") == "wood",
			"every legacy hull is matched by its bounds")
	for cs in legacy:
		cs.free()
	node.free()
	_done()
