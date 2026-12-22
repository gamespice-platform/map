extends "tests_toggle.gd"

## The prop placement section of the bsp mesh suite: a stand-in fitted to the original model's measured box
## ([GSMapPropFit]): turned to its sides, scaled to fit inside it, its bottom on the original's bottom.


func _test_prop_fit() -> void:
	_section("a stand-in is turned, scaled and seated to the original's measured box")
	var w := GSMapBspMesh.new()
	var cache := {}
	var longest_of := {}
	var template := _block_template()
	var scene_for := func(_id: String) -> Node3D: return template

	# The record's facing draws it long along z; the original is long along x, so the quarter turn wins.
	var cross := {"stand_in": "t/block", "at": [5.0, 2.0, -3.0], "yaw": 0.0, "size": 2.0,
			"bounds": {"box": [2.0, 1.0, 0.5], "at": [5.0, 2.5, -3.0], "yaw": 0.0}}
	var n := w._place_prop(cross, scene_for, cache, longest_of)
	var m := GSMapPropFit.misfit(n, cross["bounds"])
	var ratio: Vector3 = m["ratio"]
	_check(ratio.is_equal_approx(Vector3.ONE), "a crosswise stand-in is turned to the original's sides (%s)" % ratio)
	_check(absf(float(m["bottom"])) < 0.001, "its bottom sits on the original's bottom (%.3f)" % float(m["bottom"]))
	_check(float(m["across"]) < 0.001, "its middle is the original's middle (%.3f)" % float(m["across"]))
	n.free()

	# Bigger than the stand-in by 2, 3 and 2: scaled by 2, never past the original on any side.
	var big := {"stand_in": "t/block", "at": [0.0, 0.0, 0.0], "yaw": 30.0,
			"collide": {"box": [4.0, 3.0, 1.0], "at": [1.0, 1.5, 1.0], "yaw": 30.0}}
	n = w._place_prop(big, scene_for, cache, longest_of)
	m = GSMapPropFit.misfit(n, big["collide"])
	ratio = m["ratio"]
	_check(is_equal_approx(n.scale.x, 2.0) and n.scale.is_equal_approx(Vector3.ONE * 2.0), "scaled uniformly to fit inside (%s)" % n.scale)
	_check(maxf(maxf(ratio.x, ratio.y), ratio.z) <= 1.001, "no side is drawn bigger than the original's (%s)" % ratio)
	_check(absf(float(m["bottom"])) < 0.001 and float(m["across"]) < 0.001, "seated on a turned box's bottom and middle")
	n.free()

	# A sign: the original's 5 cm depth decides neither the turn nor the scale.
	var plate := {"stand_in": "t/block", "at": [0.0, 0.0, 0.0], "yaw": 90.0,
			"bounds": {"box": [0.05, 1.0, 2.0], "at": [0.0, 0.5, 0.0], "yaw": 0.0}}
	n = w._place_prop(plate, scene_for, cache, longest_of)
	m = GSMapPropFit.misfit(n, plate["bounds"])
	ratio = m["ratio"]
	_check(n.scale.is_equal_approx(Vector3.ONE) and is_equal_approx(ratio.y, 1.0) and is_equal_approx(ratio.z, 1.0),
			"a thin side is left out of the fit (scale %s, ratio %s)" % [n.scale, ratio])
	n.free()

	# A 3D-sky copy (bounds not moved with it) and a block keep the longest-side fit at the record's point.
	var sky := {"stand_in": "t/block", "at": [1.0, 2.0, 3.0], "yaw": 0.0, "size": 1.0, "sky3d": true,
			"bounds": {"box": [9.0, 9.0, 9.0], "at": [50.0, 50.0, 50.0], "yaw": 0.0}}
	n = w._place_prop(sky, scene_for, cache, longest_of)
	_check(GSMapPropFit.source_box(sky).is_empty() and n.scale.is_equal_approx(Vector3.ONE * 0.5) \
			and n.position.is_equal_approx(Vector3(1.0, 2.0, 3.0)), "a 3D-sky prop keeps its point and longest-side size")
	n.free()
	_check(GSMapPropFit.source_box({"box": [1, 1, 1], "bounds": {"box": [1, 1, 1], "at": [0, 0, 0]}}).is_empty(),
			"a block record is not fitted")
	_check(GSMapPropFit.source_box({"bounds": {"box": [1, 0, 1], "at": [0, 0, 0]}}).is_empty(), "nor is a flat box")

	# The record's stretch lets a short side grow, no further than that many times the least scaled one.
	var wide := {"stand_in": "t/block", "at": [0.0, 0.0, 0.0], "yaw": 0.0, "stretch": 1.5,
			"collide": {"box": [2.0, 2.0, 0.5], "at": [0.0, 1.0, 0.0], "yaw": 0.0}}
	n = w._place_prop(wide, scene_for, cache, longest_of)
	ratio = GSMapPropFit.misfit(n, wide["collide"])["ratio"]
	_check(ratio.is_equal_approx(Vector3(1.0, 0.75, 1.0)), "a short side is stretched up to the limit (%s)" % ratio)
	wide["stretch"] = 3.0
	n.free()
	n = w._place_prop(wide, scene_for, cache, longest_of)
	ratio = GSMapPropFit.misfit(n, wide["collide"])["ratio"]
	_check(ratio.is_equal_approx(Vector3.ONE), "and fills the original's sides within it (%s)" % ratio)
	n.free()

	_test_prop_stand_up(w)
	template.free()
	_done()

func _test_prop_stand_up(w: GSMapBspMesh) -> void:
	# A flat pipe for an upright original is stood up.
	var rod := Node3D.new()
	var rod_part := MeshInstance3D.new()
	var rod_mesh := BoxMesh.new()
	rod_mesh.size = Vector3(4.0, 0.5, 0.5)
	rod_part.mesh = rod_mesh
	rod.add_child(rod_part)
	var rod_for := func(_id: String) -> Node3D: return rod
	var upright := {"stand_in": "t/rod", "at": [0.0, 0.0, 0.0], "yaw": 20.0,
			"collide": {"box": [0.25, 2.0, 0.25], "at": [1.0, 1.0, 1.0], "yaw": 20.0}}
	var n: Node3D = w._place_prop(upright, rod_for, {}, {})
	var m := GSMapPropFit.misfit(n, upright["collide"])
	var ratio: Vector3 = m["ratio"]
	_check(ratio.is_equal_approx(Vector3.ONE) and absf(float(m["bottom"])) < 0.001 and float(m["across"]) < 0.001,
			"a long stand-in is stood up to the original's axis (%s)" % ratio)
	n.free()
	rod.free()


func _test_prop_tilt() -> void:
	var w := GSMapBspMesh.new()
	var cache := {}
	var longest_of := {}
	var template := _block_template()
	var scene_for := func(_id: String) -> Node3D: return template
	_section("a prop's pitch and roll are drawn, its skin carried")
	# gs-map-convert props.tilt_godot(30, 20), its columns: where Godot's x, y and z go.
	var t := GSMapPropFit.tilt_basis({"tilt": [30.0, 20.0]})
	var want := [Vector3(0.8660254, -0.5, 0.0), Vector3(0.4698463, 0.8137977, 0.3420201), Vector3(-0.1710101, -0.2961981, 0.9396926)]
	var same := true
	for i: int in 3:
		same = same and (t * [Vector3.RIGHT, Vector3.UP, Vector3.BACK][i]).is_equal_approx(want[i])
	_check(same, "the tilt is the converter's own matrix (%s)" % t)
	_check(GSMapPropFit.tilt_basis({}) == Basis.IDENTITY and GSMapPropFit.tilt_basis({"tilt": [0, 0]}) == Basis.IDENTITY \
			and GSMapPropFit.tilt_basis({"tilt": ["x"]}) == Basis.IDENTITY and GSMapPropFit.tilt_basis({"tilt": [NAN, 1]}) == Basis.IDENTITY,
			"no, zero or malformed tilt is upright")
	_check(GSMapPropFit.placed_basis({"yaw": 30.0}, 90.0).is_equal_approx(Basis(Vector3.UP, deg_to_rad(120.0))),
			"an upright record turns by its yaw and the facing alone, as before")

	# Rolled onto its side: the block's 2 m side (along z after the facing) stands up; the box is the tilted model's.
	var lying := {"stand_in": "t/block", "at": [0.0, 0.0, 0.0], "yaw": 40.0, "tilt": [0.0, 90.0], "skin": 3,
			"bounds": {"box": [1.0, 4.0, 2.0], "at": [2.0, 3.0, 1.0], "yaw": 40.0}}
	var n := w._place_prop(lying, scene_for, cache, longest_of)
	var m := GSMapPropFit.misfit(n, lying["bounds"])
	var ratio: Vector3 = m["ratio"]
	_check(ratio.is_equal_approx(Vector3.ONE) and n.scale.is_equal_approx(Vector3.ONE * 2.0),
			"a rolled stand-in fills the tilted box (ratio %s, scale %s)" % [ratio, n.scale])
	_check(absf((n.basis.orthonormalized() * Vector3.RIGHT).y) > 0.999, "its long side stands up (%s)" % (n.basis.orthonormalized() * Vector3.RIGHT))
	_check(absf(float(m["bottom"])) < 0.001 and float(m["across"]) < 0.001, "seated on the tilted box's bottom and middle")
	_check(int(n.get_meta(&"skin", -1)) == 3, "the original's skin travels on the node")
	n.free()
	n = w._place_prop({"stand_in": "t/block", "at": [0.0, 0.0, 0.0], "size": 1.0}, scene_for, cache, longest_of)
	_check(not n.has_meta(&"skin"), "a record without a skin carries none")
	n.free()
	template.free()
	_done()


## A 2 x 1 x 0.5 m block, its bottom on its origin, long along its own x.
func _block_template() -> Node3D:
	var template := Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.0, 1.0, 0.5)
	mi.mesh = bm
	mi.position = Vector3(0.0, 0.5, 0.0)
	template.add_child(mi)
	return template
