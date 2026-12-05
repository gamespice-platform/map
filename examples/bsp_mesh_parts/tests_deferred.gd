extends "tests_prop_fit.gd"

const DEFERRED_FIXTURE := "res://examples/bsp_mesh/fixture"
const DeferredErrorCatcher := preload("res://examples/error_catcher.gd")

## The deferred-draw section of the bsp mesh suite: a GSMapWorld whose logic and collision are built at once and
## whose meshes come later (GSMapWorld option defer_draw, GSMapSlicedBuild.world_draw).


func _test_deferred_draw() -> void:
	_section("defer_draw builds the logic and collision now and the meshes later")
	var src := {"format": "gs-bsp-source", "version": 1, "entities": [
		{"index": 9, "classname": "func_brush", "targetname": "jdoor", "parentname": "", "outputs": [], "pairs": [["model", "*1"]]}]}
	var options := {"doc": src, "environment": false, "draw": true, "props": false, "sounds": false}
	var deferred_options := options.duplicate()
	deferred_options["defer_draw"] = true
	var one := _deferred_world(options)
	var later := _deferred_world(deferred_options)
	_check(one != null and later != null, "both worlds build")
	if one == null or later == null:
		for w: Node in [one, later]:
			if w != null:
				w.free()
		_done()
		return
	_check(not one.draw_pending and later.draw_pending, "only the deferred build waits for its meshes")
	_check(_meshes(later) == 0 and _meshes(one) > 0, "it has no meshes yet: %d (one frame %d)" % [_meshes(later), _meshes(one)])
	_check(_bodies(later) == _bodies(one) and later.visual.get_child_count() == one.visual.get_child_count(),
			"the same model nodes and collision: %d vs %d bodies" % [_bodies(later), _bodies(one)])
	_check(later.io.find("jdoor").size() == one.io.find("jdoor").size() and one.io.find("jdoor").size() == 1, "the same logic")
	var fired := [0]
	later.deferred_drawn.connect(func() -> void: fired[0] += 1)
	later.draw_deferred()
	_check(not later.draw_pending and fired[0] == 1, "draw_deferred draws once and says so")
	_check(_meshes(later) == _meshes(one), "the same meshes as the one-frame build: %d vs %d" % [_meshes(later), _meshes(one)])
	later.draw_deferred()
	_check(_meshes(later) == _meshes(one) and fired[0] == 1, "a second call adds nothing")
	later.free()

	# Under a closed gate world_draw slices and holds the gate; a world freed meanwhile only ends the draw.
	var root := Node3D.new()
	add_child(root)
	var gate := GSLoadGate.new()
	gate.register_service = false
	gate.require_camera = false
	root.add_child(gate)
	gate.hold(&"test", "test")
	var sliced := _deferred_world(deferred_options)
	root.add_child(sliced)
	var held := [false, 0]  # the gate held for the draw, frames seen; [1] < 0 stops the sampler
	var sampler := func() -> void:
		while held[1] >= 0:
			await get_tree().process_frame
			if held[1] < 0:
				break
			held[1] += 1
			for r: StringName in gate.reasons():
				held[0] = held[0] or String(r).begins_with("gs_map_build_")
	sampler.call()
	var drew: bool = await GSMapSlicedBuild.world_draw(sliced, 1)
	var frames: int = held[1]
	held[1] = -1
	_check(drew and not sliced.draw_pending and _meshes(sliced) == _meshes(one), "the sliced draw makes the same meshes")
	_check(held[0] and frames > 1, "behind the held gate, over frames: %d" % frames)
	_check(gate.reasons().size() == 1 and gate.reasons()[0] == &"test", "and lets go after: %s" % [gate.reasons()])
	var gone := _deferred_world(deferred_options)
	root.add_child(gone)
	var out: Array = [false, true]
	var draw := func() -> void:
		out[1] = await GSMapWorld.draw_deferred_async(gone, GSFrameSlice.new(0))
		out[0] = true
	var catcher := DeferredErrorCatcher.new()
	OS.add_logger(catcher)
	draw.call()
	gone.free()
	while not out[0]:
		await get_tree().process_frame
	OS.remove_logger(catcher)
	_check(out[1] == false and catcher.errors.is_empty(), "a world freed during the draw ends it quietly: %s" % [catcher.errors])
	var bare := _deferred_world(deferred_options)
	add_child(bare)
	var at_once: bool = await GSMapSlicedBuild.world_draw(bare, 10)
	_check(at_once and _meshes(bare) == _meshes(one), "no gate: world_draw draws in one frame")
	for n: Node in [bare, root, one]:
		if n.get_parent() != null:
			n.get_parent().remove_child(n)
		n.free()
	_done()


func _deferred_world(options: Dictionary) -> GSMapWorld:
	var r := GSMapWorld.build(DEFERRED_FIXTURE, {}, options)
	return r.value as GSMapWorld if r.ok else null


func _meshes(w: GSMapWorld) -> int:
	return w.visual.find_children("*", "MeshInstance3D", true, false).size()


func _bodies(w: GSMapWorld) -> int:
	return w.visual.find_children("col_*", "CollisionObject3D", true, false).size()
