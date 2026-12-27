extends "bsp_mesh_parts/tests_deferred.gd"

## [GSMapBspMesh]: the converter's fixture read, built, and ray-cast.

const CHECKS := 311
const SECTIONS := 32
const FIXTURE := "res://examples/bsp_mesh/fixture"
const GLASS := "res://examples/bsp_mesh/glass"
const U := 0.01905

func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("gs-map bsp mesh")
	var world := _test_read()
	if world != null:
		_test_build(world)
		_test_environment(world)
		await _test_collide(world)
		await _test_glass()
		_test_decals()
		await _test_fence()
		await _test_legacy_split()
		await _test_async_build(world)
		await _test_sliced_build(world)
		_test_chunk_merge(world)
		_test_world_shadow(world)
		_test_footage_fixes(world)
	_test_terrain()
	_test_mesh_lods()
	_test_prop_batch()
	_test_prop_batch_animated()
	_test_prop_batch_primitive()
	_test_static_merge()
	_test_prop_shadow()
	var lit_world := _test_lightmap()
	_test_ambient_nearest()
	if world != null and lit_world != null:
		_test_drawn(world, lit_world)
	_test_rebuild()
	_test_toggle_collision()
	_test_surface_words()
	_test_prop_fit()
	_test_prop_tilt()
	await _test_deferred_draw()
	_test_prepare_image()
	print("")
	print("%d passed, %d failed" % [_passed, _failed])
	for line in _failures:
		print("  FAIL  %s" % line)
	print("%d of %d sections ran to their last line" % [_completed, _entered])
	if _entered != SECTIONS or _completed != _entered:
		print("ERROR: %d sections entered and %d completed, %d expected." % [_entered, _completed, SECTIONS])
		get_tree().quit(1)
		return
	if _passed + _failed != CHECKS:
		print("ERROR: %d checks ran, %d expected. A section aborted part-way." % [_passed + _failed, CHECKS])
		get_tree().quit(1)
		return
	get_tree().quit(1 if _failed > 0 else 0)


func _test_read() -> GSMapBspMesh:
	_section("reads and refuses")
	var res := GSMapBspMesh.load_prefix(FIXTURE)
	_check(res.ok, "the fixture loads: %s" % (res.error if not res.ok else ""))
	if not res.ok:
		return null
	var world: GSMapBspMesh = res.value
	var c := world.counts()
	_check(c["surfaces"] == 5 and c["triangles"] == 36, "5 surfaces, 36 triangles: %s" % c)
	_check(c["hulls"] == 3 and c["movers"] == 1, "3 hulls, 1 mover: %s" % c)
	_check(world.models() == PackedInt32Array([0, 1]), "models 0 and 1: %s" % world.models())
	_check(world.mover(1).get("targetname") == "gate", "the door's record: %s" % world.mover(1))
	_check(world.model_origin(1).is_equal_approx(Vector3(256 * U, 16 * U, -256 * U)),
			"the door's origin in Godot axes: %s" % world.model_origin(1))
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE + ".json"))
	var stored := FileAccess.get_file_as_bytes(FIXTURE + ".bin")
	var bad := stored.duplicate()
	bad[bad.size() / 2] = bad[bad.size() / 2] ^ 0xFF
	var r := GSMapBspMesh.from_data(doc, bad)
	_check(not r.ok and r.error.code == GSError.CODE_INTEGRITY, "a changed byte is refused")
	var newer := doc.duplicate(true)
	newer["version"] = GSMapBspMesh.VERSION + 1
	r = GSMapBspMesh.from_data(newer, stored)
	_check(not r.ok and r.error.code == GSError.CODE_VERSION, "a newer format is refused")
	var lying := doc.duplicate(true)
	(lying["surfaces"][0] as Dictionary)["vertex_count"] = 1 << 20
	r = GSMapBspMesh.from_data(lying, stored)
	_check(not r.ok and r.error.code == GSError.CODE_PARSE, "a surface past the data is refused")
	r = GSMapBspMesh.load_prefix("res://examples/bsp_mesh/none")
	_check(not r.ok and r.error.code == GSError.CODE_IO, "a missing file is an io failure")
	_done()
	return world


func _test_build(world: GSMapBspMesh) -> void:
	_section("builds nodes, one per chunk and per brush entity")
	var asked: Array[Dictionary] = []
	var mat := StandardMaterial3D.new()
	var root := world.build_node(func(rec: Dictionary) -> Material:
		asked.append(rec)
		return mat)
	add_child(root)
	_check(asked.size() == 5, "the material callback is asked once per surface: %d" % asked.size())
	_check(asked.all(func(r: Dictionary) -> bool: return r.get("generic") != null), "every surface has a generic id")
	var w := root.get_node_or_null("world")
	_check(w != null and w.get_children().filter(func(c: Node) -> bool: return not str(c.name).begins_with("shadow_")).size() == 2, "the world is two chunks: %s" % [w.get_children() if w else "none"])
	var gate := root.get_node_or_null("gate_1") as Node3D
	_check(gate != null and gate.position.is_equal_approx(world.model_origin(1)), "the door node sits at its origin")
	var box := AABB()
	for mi: MeshInstance3D in w.get_children():
		var b := mi.get_aabb()
		box = b if box.size == Vector3.ZERO else box.merge(b)
	_check(box.size.is_equal_approx(Vector3(512 * U, 192 * U, 512 * U)), "the world's bounds: %s" % box)
	var door_mesh := gate.get_child(0) as MeshInstance3D if gate else null
	var dbox := door_mesh.get_aabb() if door_mesh else AABB()
	var global_box := AABB(dbox.position + door_mesh.position + gate.position, dbox.size) if door_mesh else AABB()
	_check(global_box.position.is_equal_approx(Vector3(252 * U, 16 * U, -288 * U)), "the door is drawn where the map put it: %s" % global_box)
	_check(door_mesh != null and door_mesh.mesh.surface_get_material(0) == mat, "the callback's material is used")
	var m: ArrayMesh = (w.get_child(0) as MeshInstance3D).mesh
	var a := m.surface_get_arrays(0)
	_check((a[Mesh.ARRAY_TEX_UV] as PackedVector2Array).size() == (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(),
			"one uv per vertex")
	_done()


func _test_footage_fixes(world: GSMapBspMesh) -> void:
	_section("hidden surfaces, per-set texture size, the map's sky and the highlight knee")
	var rec: Dictionary = world.surfaces[0]
	var was_collide = rec.get("collide")
	rec["hidden"] = true
	rec["collide"] = true
	world._concave_cache.clear()
	var asked: Array[Dictionary] = []
	var root := world.build_node(func(r: Dictionary) -> Material:
		asked.append(r)
		return null)
	_check(asked.size() == 4 and not asked.has(rec), "a hidden surface is not drawn: %d asked" % asked.size())
	root.free()
	_check(not world.concave_shapes(int(rec["model"])).is_empty(), "a hidden surface still collides")
	rec.erase("hidden")
	if was_collide == null:
		rec.erase("collide")
	else:
		rec["collide"] = was_collide
	world._concave_cache.clear()
	var s := GSMapSurfaces.new()
	s.pbr_library = "res://no_such_library"
	var fake := GSMapBspMesh.new()
	fake.manifest = {"licence": {"textures": [{"kind": "pbr", "key": "tiles", "file": "pbr/Tiles01", "metres": 0.75},
			{"kind": "pbr", "key": "rock", "file": "pbr/Rock02"}]}}
	s._resolve_sets(fake, "res://examples")
	var tiles := s._pbr_dir("res://examples", "", {"file": "pbr/Tiles01"})
	_check(is_equal_approx(s.set_metres(tiles), 0.75), "a licence row's metres sizes its set: %s" % s.set_metres(tiles))
	_check(is_equal_approx(s.set_metres(s._pbr_dir("res://examples", "", {"file": "pbr/Rock02"})), 2.0), "a row without metres keeps 2 m")
	_check(is_equal_approx(s._pbr_material(tiles, "tiles").uv1_scale.x, 1.0 / 0.75), "the set's material repeats every 0.75 m")
	world.manifest["environment"] = {"sky": {"name": "sky_day01"}, "sun": {"pitch": -45.0, "yaw": 90.0, "colour": [1, 1, 1, 200.0], "ambient": [0.2, 0.2, 0.3]}}
	var env := world.build_environment(0)
	_check((env.get_node("Environment") as WorldEnvironment).environment.sky.sky_material is PanoramaSkyMaterial, "the map's sky name picks a panorama, not the grey gradient")
	env.free()
	env = world.build_environment(0, true, "")
	_check((env.get_node("Environment") as WorldEnvironment).environment.sky.sky_material is ProceduralSkyMaterial, "an empty sky root keeps the procedural sky")
	env.free()
	var shader := load("res://addons/gs_map/surfaces/lightmapped.gdshader") as Shader
	var names := shader.get_shader_uniform_list().map(func(u: Dictionary) -> String: return str(u["name"]))
	_check(names.has("highlight_knee"), "the lightmapped shader has a highlight knee")
	_check(names.has("floor_lift") and shader.code.contains("exp(-baked"), "the lightmapped shader lifts shadows softly (floor_lift), not max(bake, floor)")
	_check(GSMapBspMesh.floor_lift > 0.0 and GSMapBspMesh.floor_lift < 1.0, "the default floor lift keeps the author's shadows: %s" % GSMapBspMesh.floor_lift)
	var lit_decal := GSMapBspMesh.decal_material(&"decal_patch", [], null,
			{"lightmap": ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBH)), "floor": Color(0.3, 0.3, 0.3), "floor_lift": 0.25})
	_check(is_equal_approx(float(lit_decal.get_shader_parameter("floor_lift")), 0.25), "a lit decal takes the floor lift")
	# a white ambient of brightness 380 (cp-gallery-b1, dust-factory) made the whole map fullbright
	var bright := GSMapBspMesh.new()
	bright.manifest = {"environment": {"sun": {"ambient": [1.0, 1.0, 1.0, 380.0]}}}
	var fl := bright.light_floor()
	_check(absf((fl.r + fl.g + fl.b) / 3.0 - GSMapBspMesh.MAX_FLOOR) < 0.001, "a bright ambient's floor is capped at MAX_FLOOR: %s" % fl)
	GSMapBspMesh.set_light_floor_max(0.0)
	fl = bright.light_floor()
	_check(fl.r > 0.99, "light_floor_max 0 keeps the author's floor: %s" % fl)
	GSMapBspMesh.set_light_floor_max(GSMapBspMesh.MAX_FLOOR)
	_done()


func _test_environment(world: GSMapBspMesh) -> void:
	_section("environment, sounds and free stand-ins")
	_check(not world.is_free() and world.build_environment() == null, "a map with no licence pass is not free and has no environment")
	world.manifest["licence"] = {"textures": []}
	world.manifest["environment"] = {"sky": {"name": "sky_day01"}, "sun": {"pitch": -45.0, "yaw": 90.0, "colour": [1, 0.9, 0.8, 400.0], "ambient": [0.2, 0.2, 0.3]},
			"fog": [{"enabled": true, "colour": [0.5, 0.5, 0.6], "start": 5.0, "end": 60.0, "max_density": 1.0}],
			"cubemaps": [{"at": [1, 2, 3]}, {"at": [4, 5, 6]}]}
	world.manifest["sounds"] = {"ambient": [
			{"entity": 1, "at": [1, 2, 3], "stand_in": "machine", "volume": 0.5, "radius": 20.0, "pitch": 100.0, "looped": true, "start_silent": false, "everywhere": false},
			{"entity": 2, "at": [0, 0, 0], "stand_in": "", "looped": true},
			{"entity": 3, "at": [0, 0, 0], "stand_in": "no_such_sound", "looped": true}]}
	world.manifest["props"] = [{"stand_in": "chair", "at": [2, 0, -3], "yaw": 90.0, "scale": 1.0}, {"stand_in": "no_such_prop", "at": [0, 0, 0], "yaw": 0.0, "scale": 1.0}]
	var env := world.build_environment(1)
	var e := (env.get_node("Environment") as WorldEnvironment).environment
	_check(e.fog_enabled and e.sky != null and e.tonemap_mode == Environment.TONE_MAPPER_FILMIC, "sky, fog and tonemap are applied")
	_check(e.fog_mode == Environment.FOG_MODE_DEPTH and is_equal_approx(e.fog_depth_begin, 5.0) and is_equal_approx(e.fog_depth_end, 60.0)
			and is_equal_approx(e.fog_density, 1.0) and e.fog_sky_affect == 0.0, "Source fog is linear depth fog from start to end, sky unfogged")
	var sun := env.get_node("Sun") as DirectionalLight3D
	_check(is_equal_approx(sun.light_energy, 2.0) and is_equal_approx(sun.rotation_degrees.x, -45.0), "the sun's energy and pitch")
	var fwd := -sun.basis.z
	_check(absf(fwd.x) < 0.01 and fwd.z < -0.5 and fwd.y < -0.5, "yaw 90 (source +y) shines towards -z: %s" % fwd)
	_check(env.get_node("Probes").get_child_count() == 1, "max_probes limits the reflection probes")
	env.free()
	_test_env_sounds(world)
	var props := world.build_props()
	_check(props.get_child_count() == 1 and absf(wrapf((props.get_child(0) as Node3D).rotation_degrees.y - 180.0, -180.0, 180.0)) < 0.01, "the chair stand-in is placed and turned to face +X at yaw 90")
	_check((props.get_child(0) as Node3D).position == Vector3(2, 0, -3), "at its place")
	props.free()
	world.manifest["props"] = [{"stand_in": "chair", "at": [0, 0, 0], "yaw": 0.0, "scale": 1.0, "solid": 6},
			{"stand_in": "chair", "at": [3, 0, 0], "yaw": 0.0, "scale": 1.0, "solid": 0}, {"stand_in": "chair", "at": [6, 0, 0], "yaw": 0.0, "scale": 1.0, "solid": 1}]
	var made: Array = []
	var solid_props := world.build_props(Callable(), func(b: StaticBody3D) -> void: made.append(b))
	_check(solid_props.get_child_count() == 4 and made.size() == 1 and (made[0] as StaticBody3D).get_child(0).get("shape") is BoxShape3D, "only solid 2/3/4/6 gets a box body: %d" % made.size())
	solid_props.free()
	var solid_only := world.build_prop_collision()
	_check(solid_only != null and solid_only.get_child_count() == 1 and (solid_only.get_child(0) as CollisionShape3D).shape is BoxShape3D and absf((solid_only.get_child(0) as CollisionShape3D).position.x) < 1.0,
			"build_prop_collision: one box for the one solid prop, in world space")
	solid_only.free()
	# An L-shaped stand-in (a floor plate and an upright slab) collides as boxes that follow it, not as the whole corner.
	world.manifest["props"] = [{"stand_in": "ell", "at": [0, 0, 0], "yaw": 0.0, "scale": 1.0, "solid": 6}]
	var ell := func(_id: String) -> PackedScene:
		var root := Node3D.new()
		for dims: Vector3 in [Vector3(2, 0.2, 2), Vector3(0.2, 2, 2)]:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = dims
			mi.mesh = bm
			mi.position = Vector3(0, 0.1, 0) if dims.y < 1.0 else Vector3(-0.9, 1.0, 0)
			root.add_child(mi)
			mi.owner = root
		var packed := PackedScene.new()
		packed.pack(root)
		root.free()
		return packed
	var cut := world.build_prop_collision(ell)
	var volume := 0.0
	for cs: Node in cut.get_children():
		var sz := ((cs as CollisionShape3D).shape as BoxShape3D).size
		volume += sz.x * sz.y * sz.z
	_check(cut.get_child_count() >= 2 and cut.get_child_count() <= GSMapBspMesh.decompose_max_boxes, "a hollow stand-in is cut into a few boxes: %d" % cut.get_child_count())
	_check(volume < 0.6 * 2.0 * 2.0 * 2.0, "...which leave the empty corner free: %.2f m3 of 8" % volume)
	var cut_again := world.build_prop_collision(ell)
	_check(cut_again.get_child_count() == cut.get_child_count(), "cutting twice gives the same boxes")
	cut.free()
	cut_again.free()
	_test_physics_props(world, ell)
	var plain_props := world.build_props()
	_check(plain_props.find_children("Solid", "StaticBody3D", true, false).is_empty(), "no body unless the game asks for them")
	plain_props.free()
	_check(world.is_free() == false, "a surface with no free key keeps the map from being called free")
	_done()


## Props a game gives bodies of its own: gone from the drawn world and the static bodies, and handed over one by one.
func _test_physics_props(world: GSMapBspMesh, scene_for: Callable) -> void:
	var before: Array = world.manifest["props"]
	var phys := {"kind": "barrel", "mass": 40.0, "health": 30.0, "material": "metal"}
	world.manifest["props"] = [
		{"model": "models/a.mdl", "stand_in": "ell", "at": [0, 0, 0], "yaw": 0.0, "scale": 1.0, "solid": 6},
		{"model": "models/a.mdl", "stand_in": "ell", "at": [5, 0, 0], "yaw": 90.0, "scale": 1.0, "solid": 6, "phys": phys},
		{"model": "models/can.mdl", "stand_in": "none", "at": [9, 0, 0], "solid": 6, "phys": phys, "collide": {"box": [0.2, 0.2, 0.2], "at": [9, 0.1, 0], "yaw": 0.0}},
		{"model": "models/a.mdl", "stand_in": "ell", "at": [7, 0, 0], "solid": 6, "phys": phys, "sky3d": true}]
	_check(world.phys_props().size() == 2, "phys_props lists the props with a phys record, not the 3D sky's: %d" % world.phys_props().size())
	var all := world.build_prop_collision(scene_for)
	var rows := [{"model": "models/can.mdl", "at": [9, 0, 0]}, {"model": "models/a.mdl", "at": [5.01, 0, 0]}, {"model": "models/gone.mdl", "at": [0, 0, 0]}]
	_check(world.skip_props(rows) == 2, "skip_props matches by model and place")
	var left := world.build_prop_collision(scene_for)
	var stray := left.get_children().filter(func(c: Node) -> bool: return (c as Node3D).position.x > 3.0 and (c as Node3D).position.x < 6.5)
	_check(left.get_child_count() < all.get_child_count() and stray.is_empty(), "a skipped prop leaves no static box behind")
	var drawn := world.build_props(scene_for)
	_check(drawn.get_child_count() == 2, "...and is not drawn: %d" % drawn.get_child_count())
	var own := world.prop_stand_ins(rows, scene_for)
	_check(own.size() == 3 and own[0]["node"] != null and (own[0]["boxes"] as Array).size() == 1 and (own[0]["boxes"][0]["size"] as Vector3).is_equal_approx(Vector3.ONE * 0.2),
			"a can too small for a static box still has one for its body")
	_check((own[1]["node"] as Node3D).position.is_equal_approx(Vector3(5, 0, 0)) and (own[1]["boxes"] as Array).size() >= 2, "a stand-in stands where the map drew it, with its boxes")
	_check(own[2]["node"] == null and (own[2]["boxes"] as Array).is_empty(), "a row with nothing to draw gives nothing, in its place in the list")
	var bare := world.prop_stand_ins(rows, scene_for, false)
	_check(bare[1]["node"] == null and (bare[1]["boxes"] as Array).size() == (own[1]["boxes"] as Array).size(), "a server gets the same boxes and no meshes")
	_check(world.skip_props([]) == 0 and world.kept_props().size() == 4, "an empty list puts them back")
	for n: Node in [all, left, drawn, own[0]["node"], own[1]["node"]]:
		n.free()
	world.manifest["props"] = before


func _test_env_sounds(world: GSMapBspMesh) -> void:
	var snd := world.build_sounds()
	_check(snd.get_child_count() == 1 and snd.get_child(0) is AudioStreamPlayer3D, "one sound: the others have no stand-in or no file")
	var pl := snd.get_child(0) as AudioStreamPlayer3D
	_check(pl.position == Vector3(1, 2, 3) and is_equal_approx(pl.max_distance, 20.0) and pl.stream != null, "placed with its radius and stream")
	_check(absf(pl.volume_db - linear_to_db(0.5)) < 0.01, "volume carried")
	var driver := GSMapSoundDriver.new()
	driver.root = snd
	_check(driver.handle("sound_fade", {"entity": 1, "name": "", "seconds": 0.0, "from": 0.0, "to": 1.0}) and absf(pl.volume_db) < 0.01, "sound_fade to 1 sets full volume by entity")
	_check(driver.handle("sound_spin", {"entity": 1, "seconds": 0.0, "from": 100.0, "to": 200.0}) and is_equal_approx(pl.pitch_scale, 2.0), "sound_spin sets the pitch")
	var _d := driver.handle("sound_spin", {"entity": 1, "seconds": 0.0, "from": 100.0, "to": 1.0e9})
	_check(is_equal_approx(pl.pitch_scale, 4.0), "an absurd pitch is clamped")
	_check(not driver.handle("sound_fade", {"entity": 99, "name": "nobody", "seconds": 1.0}) and not driver.handle("beat", {}), "an unknown player or event does nothing")
	_d = driver.handle("sound_fade", {"entity": 1, "seconds": NAN, "from": NAN, "to": INF})
	_check(is_finite(pl.volume_db) and is_finite(pl.pitch_scale), "NaN and infinite event values are replaced, never tweened")
	add_child(snd)
	_d = driver.handle("sound_fade", {"entity": 1, "seconds": 5.0, "from": 1.0, "to": 0.5})
	_check(driver._tweens.size() == 1, "a timed fade keeps one tween")
	pl.free()
	_d = driver.handle("sound_fade", {"entity": 99, "seconds": 1.0})
	driver._prune()
	_check(driver._tweens.is_empty(), "the tween of a freed player is dropped")
	snd.free()
	driver.free()
	var hooked := []
	var snd2 := world.build_sounds(func(_id: String) -> AudioStream: return AudioStreamGenerator.new(),
			func(rec: Dictionary, _s: AudioStream) -> Node:
				hooked.append(rec["entity"])
				return Node3D.new())
	_check(hooked == [1, 3] and snd2.get_child_count() == 2, "stream and node hooks replace the defaults: %s" % [hooked])
	snd2.free()


## Every body's shapes under a world, as "kind:shape-class:points" strings in tree order.
func _collision_signature(root: Node) -> PackedStringArray:
	var out := PackedStringArray()
	for cs: Node in root.find_children("*", "CollisionShape3D", true, false):
		var shape: Shape3D = (cs as CollisionShape3D).shape
		var pts := PackedVector3Array()
		if shape is ConvexPolygonShape3D:
			pts = (shape as ConvexPolygonShape3D).points
		elif shape is ConcavePolygonShape3D:
			pts = (shape as ConcavePolygonShape3D).get_faces()
		out.append("%s:%s:%d:%s" % [cs.get_parent().get_meta(&"hull_kind", ""), shape.get_class(), pts.size(), str(pts.slice(0, 6))])
	return out


const SOURCE := {"format": "gs-bsp-source", "version": 1, "entities": []}


func _test_rebuild() -> void:
	_section("a rebuilt world has identical collision, from cached meshes and shapes")
	GSMapBspMesh.clear_cache()
	var first := GSMapWorld.build(FIXTURE, {}, {"doc": SOURCE, "environment": false, "draw": true})
	_check(first.ok, "the first build: %s" % (first.error.message if not first.ok else ""))
	if not first.ok:
		_done()
		return
	var a: GSMapWorld = first.value
	var second := GSMapWorld.build(FIXTURE, {}, {"doc": SOURCE, "environment": false})
	_check(second.ok, "the rebuild")
	var b: GSMapWorld = second.value
	_check(a.mesh == b.mesh, "the rebuild reuses the loaded mesh")
	var sig := _collision_signature(a)
	_check(not sig.is_empty(), "the world has collision shapes")
	_check(sig == _collision_signature(b), "the rebuilt collision is identical")
	_check(a.mesh.hull_shapes(0)[0]["shape"] == b.mesh.hull_shapes(0)[0]["shape"], "the shapes are shared")
	_check(not a.visual.find_children("*", "MeshInstance3D", true, false).is_empty(), "draw true builds the meshes")
	var bare := GSMapWorld.build(FIXTURE, {}, {"doc": SOURCE, "environment": false, "draw": false})
	_check(bare.ok and (bare.value as GSMapWorld).visual.find_children("*", "MeshInstance3D", true, false).is_empty(),
			"draw false builds no meshes")
	_check(bare.ok and _collision_signature(bare.value) == sig, "draw false keeps the same collision")
	var mo := GSMapWorld.build(FIXTURE, {}, {"doc": SOURCE, "environment": false, "draw": true, "movers_only": true})
	_check(mo.ok and _collision_signature(mo.value).size() < sig.size(), "movers_only leaves the world model's collision to the caller")
	var wnode: Node = (mo.value as GSMapWorld).visual.get_node_or_null("world") if mo.ok else null
	_check(wnode != null and wnode.get_child_count() == 0, "movers_only draws no world model")
	if mo.ok:
		(mo.value as Node).free()
	GSMapBspMesh.cache_meshes = false
	var fresh := GSMapBspMesh.load_prefix(FIXTURE)
	GSMapBspMesh.cache_meshes = true
	_check(fresh.ok and fresh.value != a.mesh, "the cache can be switched off")
	for w: Variant in [a, b, bare.value if bare.ok else null]:
		if w != null:
			(w as Node).free()
	_done()


func _test_collide(world: GSMapBspMesh) -> void:
	_section("hulls collide where the brushes are")
	var body := StaticBody3D.new()
	add_child(body)
	var shapes := world.hull_shapes(0)
	_check(shapes.size() == 2 and shapes.all(func(s: Dictionary) -> bool: return s["kind"] == "solid"), "two solid world hulls")
	for s: Dictionary in shapes:
		var cs := CollisionShape3D.new()
		cs.shape = s["shape"]
		body.add_child(cs)
	var door := AnimatableBody3D.new()
	door.position = world.model_origin(1)
	add_child(door)
	var ds := world.hull_shapes(1)
	_check(ds.size() == 1, "one door hull")
	for s: Dictionary in ds:
		var cs := CollisionShape3D.new()
		cs.shape = s["shape"]
		door.add_child(cs)
	_check(world.hull_shapes(0, PackedStringArray(["clip"])).is_empty(), "the kind filter")
	_check(world.concave_shapes(0).is_empty(), "no displacement, no triangle shape")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(2, 5, -2), Vector3(2, -5, -2)))
	_check(not hit.is_empty() and absf(hit["position"].y - 16 * U) < 0.01, "a ray down lands on the floor's top: %s" % hit.get("position"))
	hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(1, 1, -256 * U), Vector3(9, 1, -256 * U)))
	_check(not hit.is_empty() and absf(hit["position"].x - 252 * U) < 0.01 and hit["collider"] == door,
			"a ray across hits the door's face: %s" % hit.get("position"))
	door.position += Vector3(0, 3, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(1, 1, -256 * U), Vector3(9, 1, -256 * U)))
	_check(hit.is_empty(), "a raised door lets the ray through: %s" % hit.get("position"))
	hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(5, 1, -1), Vector3(5, 1, -11)))
	_check(not hit.is_empty() and absf(hit["position"].z + 496 * U) < 0.01, "the wall stops a ray at its face: %s" % hit.get("position"))
	_done()


func _test_fence() -> void:
	_section("a fence stops bodies and not shots; a wall stops both; the probe sees every solid")
	var clip_layer := 1 << 8
	var made := GSMapWorld.build(GLASS, {}, {"doc": SOURCE, "environment": false, "draw": false, "layers": {"fence": clip_layer}})
	_check(made.ok, "the world builds")
	if not made.ok:
		_done()
		return
	var w: GSMapWorld = made.value
	var holder := Node3D.new()
	add_child(holder)
	holder.add_child(w)
	var bodies := w.find_children("col_fence", "StaticBody3D", true, false)
	_check(bodies.size() == 1, "one fence body: %d" % bodies.size())
	if bodies.size() != 1:
		_done()
		return
	var fb: StaticBody3D = bodies[0]
	_check(fb.collision_layer == clip_layer and fb.get_meta(&"gs_material") == &"fence", "it sits on the fence layer, as a fence")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(Vector3(100 * U, 50 * U, 20 * U), Vector3(100 * U, 50 * U, -600 * U))
	ray.collision_mask = 1
	var shot := space.intersect_ray(ray)
	_check(shot.has("collider") and shot["position"].z < -400 * U, "a shot passes (%s) the fence and stops at the wall behind it" % [shot])
	ray.collision_mask = 1 | clip_layer
	var probe := space.intersect_ray(ray)
	_check(probe.get("collider") == fb, "a probe on the shot and clip layers stops at the fence")
	ray.collision_mask = clip_layer
	_check(space.intersect_ray(ray).get("collider") == fb, "a body mask stops at the fence")
	holder.queue_free()
	_done()


func _test_legacy_split() -> void:
	_section("legacy hulls split by kind: a shot passes clip, stops at solid; a body is still stopped by clip")
	# The glass fixture's brush 2 renamed a clip hull, in a copy the loader reads.
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GLASS + ".json"))
	for h: Dictionary in doc["hulls"]:
		if int(h["brush"]) == 2:
			h["kind"] = "clip"
	DirAccess.make_dir_recursive_absolute("user://legacy_split")
	var f := FileAccess.open("user://legacy_split/clipfix.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	DirAccess.copy_absolute(GLASS + ".bin", "user://legacy_split/glass.bin")
	var res := GSMapBspMesh.load_prefix("user://legacy_split/clipfix")
	_check(res.ok, "the clip fixture reads")
	if not res.ok:
		_done()
		return
	var m: GSMapBspMesh = res.value
	var blob := StaticBody3D.new()
	blob.collision_layer = 1
	for h: Dictionary in m.hull_shapes(0):
		var cs := CollisionShape3D.new()
		cs.shape = h["shape"]
		blob.add_child(cs)
	var clip_hulls := m.hull_shapes(0, PackedStringArray(["clip"])).size()
	var total := blob.get_child_count()
	var clip_layer := 1 << 5
	var npc_layer := 1 << 6
	var moved := m.split_legacy_hulls(blob, {"clip": clip_layer})
	_check(clip_hulls == 1 and int(moved.get("clip", 0)) == clip_hulls, "one clip hull moved: %s" % [moved])
	var clip_body: StaticBody3D = blob.get_node_or_null("ImportedClip")
	_check(clip_body != null and clip_body.collision_layer == clip_layer and clip_body.collision_mask == 0, "it sits on its own layer")
	_check(blob.get_child_count() == total - clip_hulls + 1, "the others stay in the legacy body")
	_check(m.split_legacy_hulls(blob, {"clip": npc_layer}).get("clip", -1) == 0, "a second split finds nothing left to move")
	var holder := Node3D.new()
	add_child(holder)
	holder.add_child(blob)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(Vector3(100 * U, 50 * U, 20 * U), Vector3(100 * U, 50 * U, -600 * U))
	ray.collision_mask = 1
	var shot := space.intersect_ray(ray)
	_check(shot.has("collider") and shot["collider"] == blob and shot["position"].z < -400 * U, "a shot passes the clip hull and stops at the solid behind it (%s)" % [shot])
	ray.collision_mask = 1 | clip_layer
	_check(space.intersect_ray(ray).get("collider") == clip_body, "a mask with the clip layer stops at the clip hull")
	var solid_ray := PhysicsRayQueryParameters3D.create(Vector3(100 * U, 50 * U, -300 * U), Vector3(100 * U, 50 * U, -700 * U))
	solid_ray.collision_mask = 1
	_check(space.intersect_ray(solid_ray).get("collider") == blob, "a shot at solid stops")
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.0
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = capsule
	var cbox := _points_aabb((m.hull_shapes(0, PackedStringArray(["clip"]))[0]["shape"] as ConvexPolygonShape3D).points)
	q.transform = Transform3D(Basis(), cbox.get_center())
	q.collision_mask = clip_layer
	var hit_clip := space.intersect_shape(q, 4)
	q.collision_mask = 1
	var hit_legacy := space.intersect_shape(q, 4)
	_check(hit_clip.size() > 0 and hit_legacy.is_empty(), "a capsule in the clip hull is blocked on the clip layer and not on the shot layer (%d, %d)" % [hit_clip.size(), hit_legacy.size()])
	holder.queue_free()
	_done()


func _points_aabb(points: PackedVector3Array) -> AABB:
	var box := AABB(points[0], Vector3.ZERO)
	for p in points:
		box = box.expand(p)
	return box


func _test_decals() -> void:
	_section("a decal record is drawn alpha-blended in its own shadowless mesh")
	var res := GSMapBspMesh.load_prefix(GLASS)
	_check(res.ok, "the glass fixture reads")
	if not res.ok:
		_done()
		return
	var world: GSMapBspMesh = res.value
	var floor_rec: Dictionary = world.surfaces.filter(func(r: Dictionary) -> bool: return not r.has("glass") and int(r["model"]) == 0)[0]
	floor_rec["decal"] = "decal_lines"
	floor_rec["colour"] = [0.2, 0.4, 0.6]
	var asked: Array = []
	var plain := func(rec: Dictionary) -> Material:
		asked.append(rec.get("decal", ""))
		return StandardMaterial3D.new()
	var root := world.build_node(plain)
	var decals: Array = []
	for model in root.get_children():
		for mi: MeshInstance3D in model.get_children():
			if str(mi.name).begins_with("decal_"):
				decals.append(mi)
	_check(decals.size() == 1, "the decal sits in its own mesh instance: %d" % decals.size())
	_check(asked.has("decal_lines"), "the game's callback is asked first")
	var di: MeshInstance3D = decals[0] if not decals.is_empty() else null
	_check(di != null and di.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "a decal casts no shadow")
	var mat: Material = di.mesh.surface_get_material(0) if di != null else null
	_check(GSMapBspMesh.is_decal_material(mat) and not GSMapBspMesh.is_decal_material(StandardMaterial3D.new()),
			"a plain material from the game is replaced by the built-in decal material")
	_check(mat is ShaderMaterial and is_equal_approx(float((mat as ShaderMaterial).get_shader_parameter("depth_bias")), GSMapBspMesh.decal_depth_bias),
			"it is pulled toward the camera by decal_depth_bias")
	_check(GSMapBspMesh.decal_material(&"decal_patch", [0.2, 0.4, 0.6]).get_shader_parameter("colour").is_equal_approx(Color(0.2, 0.4, 0.6, 0.9))
			and GSMapBspMesh.decal_material(&"decal_lines", [0.2, 0.4, 0.6]) == GSMapBspMesh.decal_material(&"decal_lines"),
			"a patch takes the record's colour, painted lines keep their own (shared)")
	var lines := GSMapBspMesh.decal_texture(&"lines").get_image()
	_check(lines.get_pixel(15, 128).a > 0.3 and lines.get_pixel(128, 128).a == 0.0, "the lines texture is two side stripes over clear")
	var fade := GSMapBspMesh.decal_texture(&"fade").get_image()
	_check(fade.get_pixel(5, 0).a > 0.95 and fade.get_pixel(5, 255).a < 0.05, "the fade is opaque at the top and clear at the bottom")
	root.free()
	_done()


func _test_glass() -> void:
	_section("glass is transparent, shadowless and breakable")
	var res := GSMapBspMesh.load_prefix(GLASS)
	_check(res.ok, "the glass fixture reads")
	if not res.ok:
		_done()
		return
	var world: GSMapBspMesh = res.value
	var glass_recs := world.surfaces.filter(func(r: Dictionary) -> bool: return r.has("glass"))
	_check(glass_recs.size() == 4, "four glass surfaces (the pane wall, the breakable and the fence in two cells): %d" % glass_recs.size())
	_check(world.surfaces.any(func(r: Dictionary) -> bool: return not r.has("glass")), "the floor is not glass")
	var seen: Array = []
	var plain := func(rec: Dictionary) -> Material:
		seen.append(rec.get("glass", ""))
		return StandardMaterial3D.new()
	var root := world.build_node(plain)
	add_child(root)
	_check(not seen.has("glass"), "a glass surface never asks the game's callback")
	var glass_nodes: Array = []
	var other_nodes: Array = []
	for model in root.get_children():
		for mi: MeshInstance3D in model.get_children():
			(glass_nodes if str(mi.name).begins_with("glass_") else other_nodes).append(mi)
	_check(glass_nodes.size() == 3 and not other_nodes.is_empty(), "glass sits in its own mesh instances: %d" % glass_nodes.size())
	var gi: MeshInstance3D = glass_nodes[0]
	_check(gi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "glass casts no shadow")
	var proxies := other_nodes.filter(func(m: MeshInstance3D) -> bool: return str(m.name).begins_with("shadow_"))
	var visuals := other_nodes.filter(func(m: MeshInstance3D) -> bool: return not str(m.name).begins_with("shadow_"))
	_check(not proxies.is_empty() and proxies.all(func(m: MeshInstance3D) -> bool:
			return m.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and m.mesh.get_surface_count() == 1),
			"walls cast through one shadows-only surface each: %d" % proxies.size())
	_check(visuals.all(func(m: MeshInstance3D) -> bool: return m.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF),
			"the visual meshes cast none themselves")
	var tris := 0
	for m: MeshInstance3D in proxies:
		tris += (m.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
	_check(tris > 0, "the proxies hold the walls' triangles: %d" % tris)
	var mat := gi.mesh.surface_get_material(0) as StandardMaterial3D
	_check(mat != null and mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and mat.albedo_color.a < 0.5,
			"glass is alpha-blended and see-through")
	_check(GSMapBspMesh.glass_material(&"glass_frosted").albedo_color.a > GSMapBspMesh.glass_material(&"glass").albedo_color.a,
			"frosted is more opaque than clear")
	_test_cutouts(world)
	var panes := world.build_breakables(root)
	_check(panes.size() == 1 and panes[0].health == 20.0 and panes[0].model == 1, "a pane with the map's health")
	var pane: GSMapGlass = panes[0]
	_check(world.hull_shapes(1)[0]["kind"] == "glass", "its hull has kind glass")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(Vector3(1, 1, -256 * U), Vector3(9, 1, -256 * U))
	_check(space.intersect_ray(ray).get("collider") == pane, "the pane stops a ray")
	var events: Array = []
	pane.broken.connect(func(at: Vector3, by: StringName) -> void: events.append(by))
	_check(not pane.hurt(5.0, Vector3(1, 1, -5), &"u1") and not pane.is_broken(), "a light hit does not break it")
	pane.authoritative = false
	_check(not pane.hurt(99.0) and not pane.is_broken(), "a client cannot break it")
	pane.authoritative = true
	_check(pane.hurt(15.0, Vector3(0.2, 1, -5), &"u2") and pane.is_broken() and events == [&"u2"], "enough damage breaks it once")
	_check(not pane.hurt(9.0) and events.size() == 1, "a broken pane breaks no more")
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(not (pane.visual as Node3D).visible, "it is hidden")
	_check(not space.intersect_ray(ray).has("collider"), "a ray goes through where it stood")
	_check(root.get_children().any(func(c: Node) -> bool: return c is CPUParticles3D), "shards were spawned")
	var twin := GSMapGlass.new()
	add_child(twin)
	twin.apply_broken(Vector3.ONE, &"host")
	_check(twin.is_broken(), "the host's word breaks it on a client")
	_done()


func _test_cutouts(world: GSMapBspMesh) -> void:
	var fence_tex := GSMapBspMesh.cutout_texture(&"diamond")
	var fence_img := fence_tex.get_image()
	var covered := func(level: int) -> float:
		var lvl := Image.create_from_data(fence_img.get_width(), fence_img.get_height(), true, fence_img.get_format(), fence_img.get_data())
		var n := 0
		var w := maxi(fence_img.get_width() >> level, 1)
		var off := lvl.get_mipmap_offset(level)
		var d := lvl.get_data()
		for i in w * w:
			if d[off + i * 4 + 3] >= 128:
				n += 1
		return float(n) / float(w * w)
	_check(absf(covered.call(1) - covered.call(0)) < 0.12 and covered.call(2) > 0.1,
			"a thin cutout keeps its coverage in the mips, so a fence does not vanish at distance (%.2f, %.2f vs %.2f)" % [covered.call(1), covered.call(2), covered.call(0)])
	var leaf_img := GSMapBspMesh.cutout_texture(&"leaves").get_image()
	var leaf_solid := 0
	for ly in leaf_img.get_height():
		for lx in leaf_img.get_width():
			if leaf_img.get_pixel(lx, ly).a >= 0.5:
				leaf_solid += 1
	var leaf_share := float(leaf_solid) / float(leaf_img.get_width() * leaf_img.get_height())
	_check(leaf_share > 0.8 and leaf_share < 1.0, "a foliage card is mostly leaf, with small gaps and no black sky patches (%.2f)" % leaf_share)
	_check(GSMapBspMesh.glass_material(&"fence").alpha_antialiasing_mode == BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE, "cutouts use alpha to coverage")
	_check(GSMapBspMesh.glass_material(&"nonsense") == GSMapBspMesh.glass_material(&"glass"), "an unknown kind is clear glass, shared")
	_check(world.breakables().size() == 1 and str(world.breakables()[0]["glass"]) == "glass", "one breakable glass model")


func _test_mesh_lods() -> void:
	_section("a heavy library mesh gets LOD levels and a triangle cap")
	var sphere := SphereMesh.new()
	sphere.radial_segments = 128
	sphere.rings = 64
	var arrays := sphere.get_mesh_arrays()
	var whole := (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	var plain := ArrayMesh.new()
	plain.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = plain
	root.add_child(mi)
	_check(GSMapBspMesh.add_mesh_lods(root, 0) == 0 and mi.mesh == plain, "a minimum of 0 leaves the mesh alone")
	_check(GSMapBspMesh.add_mesh_lods(root, whole + 1) == 0 and mi.mesh == plain, "a mesh under the minimum is left alone")
	_check(GSMapBspMesh.add_mesh_lods(root, 1000) == 1 and mi.mesh != plain, "a mesh over it is replaced")
	var lod_mesh := mi.mesh as ArrayMesh
	var capped_root := Node3D.new()
	var capped := MeshInstance3D.new()
	capped.mesh = plain
	capped_root.add_child(capped)
	var _n := GSMapBspMesh.add_mesh_lods(capped_root, 1000, whole / 4)
	var kept := ((capped.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	_check(lod_mesh != null and ((lod_mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3) == whole, "without a cap the first level keeps every triangle (%d)" % whole)
	_check(kept <= whole / 4 and kept > 0, "a cap of a quarter starts from a level of at most that many: %d of %d" % [kept, whole])
	root.free()
	capped_root.free()
	_done()


func _test_lightmap() -> GSMapBspMesh:
	_section("lightmap: a v2 surface with a second UV set, an atlas page and an ambient cube")
	# one triangle, positions then normals then uv then uv2 then indices, then a 2x1 RGB9E5 page, then one ambient sample
	var blob := PackedByteArray()
	var pos := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, -1)])
	var nor := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
	var uv := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0, 1)])
	var uv2 := PackedVector2Array([Vector2(0.25, 0.5), Vector2(0.75, 0.5), Vector2(0.25, 0.5)])
	var offs := []
	for a: PackedByteArray in [pos.to_byte_array(), nor.to_byte_array(), uv.to_byte_array(), uv2.to_byte_array(),
			PackedInt32Array([0, 1, 2]).to_byte_array()]:
		offs.append(blob.size())
		blob.append_array(a)
	var page_at := blob.size()
	# 1.0 white: mantissa 256 at exponent 15 + 1 - 9 + ... = (256 * 2^-8) -> shared exponent field 16 holds 2^(16-15-9)*256 = 1.0
	var texel := 256 | (256 << 9) | (256 << 18) | (16 << 27)
	var page := PackedByteArray()
	page.resize(8)
	page.encode_u32(0, texel)
	page.encode_u32(4, texel)
	blob.append_array(page)
	var amb_at := blob.size()
	var cube := PackedFloat32Array([1, 2, 3])
	for face in 6:
		cube.append_array(PackedFloat32Array([0.1 * (face + 1), 0.0, 0.0]))
	blob.append_array(cube.to_byte_array())
	var doc := {"format": "gs-bsp-mesh", "version": 2, "bin": {"bytes": blob.size()},
			"lightmap": {"format": "rgbe9995", "scale": 1.0, "pages": [{"offset": page_at, "width": 2, "height": 1}],
					"ambient": {"offset": amb_at, "count": 1}},
			"surfaces": [{"model": 0, "material": "m", "vertex_count": 3, "position_offset": offs[0], "normal_offset": offs[1],
					"uv_offset": offs[2], "uv2_offset": offs[3], "index_offset": offs[4], "index_count": 3,
					"lightmap_page": 0}], "hulls": []}
	var legacy := doc.duplicate(true)
	legacy["format"] = "dot-bsp-mesh"  # gs-rename: keep
	_check(GSMapBspMesh.from_data(legacy, blob).ok, "a legacy-format manifest still loads (with a deprecation warning)")
	var bad := doc.duplicate(true)
	bad["format"] = "other-mesh"
	_check(not GSMapBspMesh.from_data(bad, blob).ok, "an unknown format is refused")
	var r := GSMapBspMesh.from_data(doc, blob)
	_check(r.ok, "a v2 map loads: %s" % (r.error if not r.ok else ""))
	var w: GSMapBspMesh = r.value
	_check(w.has_lightmap() and w.lightmap_page(1) == null, "it has a lightmap, one page")
	var tex := w.lightmap_page(0)
	_check(tex != null and tex.get_width() == 2 and tex.get_height() == 1, "the page is a 2x1 texture")
	_check(tex.get_image().get_format() == Image.FORMAT_RGBE9995, "stored as RGB9E5")
	_check(tex.get_image().get_pixel(0, 0).is_equal_approx(Color(1, 1, 1)), "the white texel reads as 1.0: %s" % tex.get_image().get_pixel(0, 0))
	var a := w.surface_arrays(doc["surfaces"][0])
	_check((a[Mesh.ARRAY_TEX_UV2] as PackedVector2Array)[1].is_equal_approx(Vector2(0.75, 0.5)), "the second UV set is read")
	var bad_uv := doc.duplicate(true)
	(bad_uv["surfaces"][0] as Dictionary)["uv2_offset"] = blob.size()
	_check(not GSMapBspMesh.from_data(bad_uv, blob).ok, "a uv2 block past the data is refused")
	var built := w.build_meshes(0)
	var arrays: Array = (built[0]["mesh"] as ArrayMesh).surface_get_arrays(0)
	_check(built.size() == 1 and arrays[Mesh.ARRAY_TEX_UV2] != null, "the built mesh keeps UV2")
	_check(w.ambient_at(Vector3(1, 2, 3), Vector3.UP).is_equal_approx(Color(0.3, 0, 0)), "ambient: the +y face for an up normal: %s" % w.ambient_at(Vector3(1, 2, 3), Vector3.UP))
	_check(w.ambient_at(Vector3(1, 2, 3), Vector3.DOWN).is_equal_approx(Color(0.4, 0, 0)), "ambient: the -y face for a down normal")
	_done()
	return w


func _test_ambient_nearest() -> void:
	_section("ambient: the grid's nearest sample is the full scan's (seeded, with duplicates for ties)")
	var rng := RandomNumberGenerator.new()
	rng.seed = 14229
	var n := 6000
	var amb := PackedFloat32Array()
	for i in n:
		var p := Vector3(rng.randf_range(-80, 80), rng.randf_range(-6, 30), rng.randf_range(-120, 40))
		if i % 97 == 5:    # an exact duplicate of an earlier sample: the lower index must win
			var j := rng.randi_range(0, i - 1)
			p = Vector3(amb[21 * j], amb[21 * j + 1], amb[21 * j + 2])
		amb.append_array(PackedFloat32Array([p.x, p.y, p.z]))
		for k in 18:
			amb.append(rng.randf())
	var blob := amb.to_byte_array()
	var doc := {"format": "gs-bsp-mesh", "version": 2, "bin": {"bytes": blob.size()},
			"lightmap": {"format": "rgbe9995", "scale": 1.0, "pages": [], "ambient": {"offset": 0, "count": n}},
			"surfaces": [], "hulls": []}
	var r := GSMapBspMesh.from_data(doc, blob)
	_check(r.ok, "an ambient-only map loads: %s" % (r.error if not r.ok else ""))
	if not r.ok:
		return
	var w: GSMapBspMesh = r.value
	var points := PackedVector3Array()
	for q in 3000:
		if q % 10 == 0:    # well outside the samples' box
			points.append(Vector3(rng.randf_range(-300, 300), rng.randf_range(-60, 90), rng.randf_range(-300, 200)))
		else:
			points.append(Vector3(rng.randf_range(-90, 90), rng.randf_range(-10, 35), rng.randf_range(-130, 50)))
	for q in 200:    # exactly on a sample, and on the duplicated ones
		var j := rng.randi_range(0, n - 1)
		points.append(Vector3(amb[21 * j], amb[21 * j + 1], amb[21 * j + 2]))
	var bad := 0
	for p in points:
		if w.ambient_nearest(p) != w.ambient_nearest_scan(p):
			bad += 1
	_check(bad == 0, "grid == scan at %d points (%d differ)" % [points.size(), bad])
	var t0 := Time.get_ticks_usec()
	for q in 200:
		w.ambient_nearest(points[q])
	var t1 := Time.get_ticks_usec()
	for q in 200:
		w.ambient_nearest_scan(points[q])
	var t2 := Time.get_ticks_usec()
	print("ambient nearest over %d samples: grid %.1f us/call, scan %.1f us/call" % [n, (t1 - t0) / 200.0, (t2 - t1) / 200.0])
	_done()


func _test_drawn(world: GSMapBspMesh, lit_world: GSMapBspMesh) -> void:
	_section("drawn world: model 0 only, moved into a game's frame, lit by the bake")
	var host := Node3D.new()
	add_child(host)
	var at := Transform3D(Basis.IDENTITY, Vector3(10, 0, 5))
	var drawn := GSMapDrawnWorld.attach(host, world, {"transform": at, "probes": 0, "cull": false})
	_check(drawn.root != null and drawn.root.name == "World" and drawn.root.get_parent() == host, "the node is World under the host")
	var names := drawn.root.get_children().map(func(c: Node) -> String: return String(c.name))
	_check(names == ["world"], "only the world model is drawn, no brush entity: %s" % [names])
	var chunk := drawn.root.get_node("world").get_child(0) as MeshInstance3D
	var box := chunk.global_transform * chunk.get_aabb()
	_check(is_equal_approx(box.position.x, chunk.get_aabb().position.x + 10.0), "the meshes are drawn in the game's frame: %s" % box)
	var all := GSMapDrawnWorld.attach(host, world, {"only_world": false, "probes": 0, "cull": false})
	_check(all.root.get_child_count() == 2, "only_world off keeps the door")
	var env := Environment.new()
	var lamp := OmniLight3D.new()
	host.add_child(lamp)
	var lit := GSMapDrawnWorld.attach(host, lit_world, {"transform": at, "environment": env, "lamps": [lamp], "probes": 0, "cull": false})
	_check(lit.lit != null and lit.lit.frame == lit.root, "a lightmapped world gets the ambient driver, in the drawn node's frame")
	_check(lamp.is_queued_for_deletion(), "the lamps the bake holds are freed")
	drawn.detach()
	_check(drawn.root == null and not is_instance_valid(drawn.lit), "detach lets go of the node")
	host.queue_free()
	_done()

