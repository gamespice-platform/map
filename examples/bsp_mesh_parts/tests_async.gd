extends "tests_batch.gd"

const ASYNC_FIXTURE := "res://examples/bsp_mesh/fixture"
const AsyncErrorCatcher := preload("res://examples/error_catcher.gd")

## The sliced (async) build sections of the bsp mesh suite.


## A sliced build given a slice with no stage shows "Building the map N of M" (GSLoadProgress.MAP) with no caller code, ends it
## when done and leaves the slice unnamed; a slice the caller named keeps its own stage.
func _test_map_progress(world: GSMapBspMesh, plain: Callable) -> void:
	_section("a sliced map build reports GSLoadProgress.MAP")
	GSLoadProgress.reset()
	var seen := [0, 0]  # most MAP total seen while building, frames sampled; [1] < 0 stops the sampler
	var sampler := func() -> void:
		while seen[1] >= 0:
			await get_tree().process_frame
			if seen[1] < 0:
				break
			seen[1] += 1
			if GSLoadProgress.stage() == GSLoadProgress.MAP:
				seen[0] = maxi(seen[0], GSLoadProgress.total(GSLoadProgress.MAP))
	sampler.call()
	var slice := GSFrameSlice.new(0)
	var root: Node3D = await world.build_node_async(plain, true, false, slice)
	seen[1] = -1
	_check(seen[0] > 0, "the bar showed the map build's steps: most %d" % seen[0])
	_check(GSLoadProgress.total(GSLoadProgress.MAP) == 0 and not GSLoadProgress.active(), "the map stage ended with the build")
	_check(slice.stage == &"", "the slice is left unnamed for its next use")
	root.free()
	var named := GSFrameSlice.new(0, &"fc_level")
	root = await world.build_node_async(plain, true, false, named)
	_check(named.stage == &"fc_level" and GSLoadProgress.total(GSLoadProgress.MAP) == 0, "a slice the caller named keeps its stage")
	GSLoadProgress.finish(&"fc_level")
	root.free()
	_done()


## GSMapSlicedBuild: one frame with no gate or a budget of 0, sliced under a closed gate it holds until the world is drawn.
func _test_sliced_build(world: GSMapBspMesh) -> void:
	_section("GSMapSlicedBuild slices only behind a closed load gate")
	var bare := Node3D.new()
	add_child(bare)
	var one: GSMapDrawnWorld = await GSMapSlicedBuild.drawn(bare, world, {"probes": 0}, 0)
	_check(one != null and not GSMapSlicedBuild.slices(bare, 10), "no gate: one frame, nothing sliced")
	var root := Node3D.new()
	add_child(root)
	var gate := GSLoadGate.new()
	gate.register_service = false
	gate.require_camera = false
	root.add_child(gate)
	gate.hold(&"test", "test")
	var host := Node3D.new()
	root.add_child(host)
	_check(GSMapSlicedBuild.slices(host, 1) and not GSMapSlicedBuild.slices(host, 0), "a closed gate slices; a budget of 0 does not")
	var held := [false, false]  # the gate held for the build, the map stage claimed (the sliced path)
	var mark := func(_label: String) -> void:
		for r: StringName in gate.reasons():
			held[0] = held[0] or String(r).begins_with("gs_map_build_")
		held[1] = held[1] or GSLoadProgress.stage() == GSLoadProgress.MAP
	var sliced: GSMapDrawnWorld = await GSMapSlicedBuild.drawn(host, world, {"probes": 0, "mark": mark}, 1)
	_check(sliced != null and held[1], "the drawn world took the sliced path")
	_check(held[0], "the gate is held while it builds")
	_check(gate.reasons().size() == 1 and gate.reasons()[0] == &"test", "and let go after: %s" % [gate.reasons()])
	_check(sliced != null and one != null and sliced.root.find_children("*", "MeshInstance3D", true, false).size()
			== one.root.find_children("*", "MeshInstance3D", true, false).size(), "the same world as the one-frame build")
	remove_child(bare)
	bare.free()
	remove_child(root)
	root.free()
	_done()


func _test_async_build(world: GSMapBspMesh) -> void:
	_section("the sliced build yields and matches the one-frame build")
	var plain := func(_rec: Dictionary) -> Material: return StandardMaterial3D.new()
	var sync_root := world.build_node(plain)
	var slice := GSFrameSlice.new()
	slice.budget_ms = 0
	var frames := [0]
	var counter := func() -> void:
		while frames[0] >= 0:
			await get_tree().process_frame
			frames[0] += 1
	counter.call()
	var async_root: Node3D = await world.build_node_async(plain, true, false, slice)
	var seen: int = frames[0]
	frames[0] = -1
	_check(seen > 1, "a zero budget spreads the build over frames: %d" % seen)
	_check(async_root.get_child_count() == sync_root.get_child_count(), "same models: %d vs %d" % [async_root.get_child_count(), sync_root.get_child_count()])
	var count := func(n: Node) -> int: return n.find_children("*", "MeshInstance3D", true, false).size()
	_check(count.call(async_root) == count.call(sync_root), "same mesh instances: %d vs %d" % [count.call(async_root), count.call(sync_root)])
	_check(not slice.due() or slice.budget_ms == 0, "the slice reports itself due only past its budget")
	sync_root.free()
	async_root.free()
	await _test_map_progress(world, plain)
	GSMapBspMesh.clear_cache()
	var read: GSResult = await GSMapBspMesh.load_prefix_async(ASYNC_FIXTURE)
	var plain_read := GSMapBspMesh.load_prefix(ASYNC_FIXTURE)
	_check(read.ok and plain_read.ok and read.value == plain_read.value, "the worker read is cached like a plain one")
	GSMapBspMesh.clear_cache()
	plain_read = GSMapBspMesh.load_prefix(ASYNC_FIXTURE)
	_check(read.ok and plain_read.ok and (read.value as GSMapBspMesh)._blob == (plain_read.value as GSMapBspMesh)._blob
			and (read.value as GSMapBspMesh).surfaces == (plain_read.value as GSMapBspMesh).surfaces,
			"the worker read matches the plain one")
	var gone := Node3D.new()
	var out: Array = [false, null]
	var attach := func() -> void:
		out[1] = await GSMapDrawnWorld.attach_async(gone, world, {"probes": 0}, slice)
		out[0] = true
	var catcher := AsyncErrorCatcher.new()
	OS.add_logger(catcher)
	attach.call()
	await get_tree().process_frame
	gone.free()
	while not out[0]:
		await get_tree().process_frame
	OS.remove_logger(catcher)
	_check(out[1] == null, "a parent freed during the sliced build gets nothing attached")
	_check(catcher.errors.is_empty(), "and raises no engine error: %s" % [catcher.errors])
	# The whole sliced attach (materials, meshes, finishing steps) draws what the one-frame attach draws.
	var one_parent := Node3D.new()
	var one := GSMapDrawnWorld.attach(one_parent, world, {"probes": 0})
	var sliced_parent := Node3D.new()
	frames[0] = 0
	counter.call()
	var sliced: GSMapDrawnWorld = await GSMapDrawnWorld.attach_async(sliced_parent, world, {"probes": 0}, GSFrameSlice.new(0))
	seen = frames[0]
	frames[0] = -1
	_check(sliced != null and sliced.root != null and sliced.root.get_parent() == sliced_parent, "the sliced attach hangs the world under its parent")
	_check(seen > 1, "and spreads it over frames: %d" % seen)
	if sliced != null and sliced.root != null:
		_check(count.call(sliced.root) == count.call(one.root), "same drawn meshes as the one-frame attach: %d vs %d" % [count.call(sliced.root), count.call(one.root)])
		_check(sliced.credits == one.credits and sliced.world == one.world, "same pack and credits line")
	one_parent.free()
	sliced_parent.free()
	_done()
