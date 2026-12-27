extends Node

## [GSMapTextureTier]: video quality picks the texture cap, and the browser quota steps it down loudly.

var _passed := 0
var _failed := 0


func _check(ok: bool, what: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		print("FAIL: ", what)


## Real folders: the set's tier follows the quality across every library, and falls back to what is there.
func _tier_folders_on_disk() -> void:
	var base := "user://tier_selftest"
	for folder in ["map/a/1k", "shared/a/2k", "shared/a/4k"]:
		var path := base.path_join(folder)
		DirAccess.make_dir_recursive_absolute(path)
		Image.create(4, 4, false, Image.FORMAT_RGB8).save_webp(path.path_join("albedo.webp"))
	var t := {"file": "pbr/a", "tier": "1k"}
	var expected := {-1: "map/a/1k", 0: "map/a/1k", 1: "map/a/1k", 2: "shared/a/2k", 4: "shared/a/4k", 3: "shared/a/4k"}
	for quality: int in expected:
		var s := GSMapSurfaces.new()
		s.pbr_libraries = PackedStringArray([base.path_join("map"), base.path_join("shared")])
		s.pbr_library = base.path_join("shared")
		s.tier_quality = quality
		var got := s._pbr_dir("res://m", "", t)
		_check(got == base.path_join(expected[quality]), "quality %d reads %s, got %s" % [quality, expected[quality], got])
	var none := GSMapSurfaces.new()
	none.pbr_library = base.path_join("shared")
	none.tier_quality = 3
	_check(none._pbr_dir("res://m", "", {"file": "pbr/absent", "tier": "2k"}) == base.path_join("shared/absent/2k"), "a set nowhere keeps the manifest's tier")


## A model's tier is a sibling file of its 1k glTF; the texture cap follows it.
func _tiered_models() -> void:
	var dir := "user://tier_selftest/models/crate"
	DirAccess.make_dir_recursive_absolute(dir)
	for file in ["crate.gltf", "crate.2k.gltf", "crate.4k.gltf"]:
		FileAccess.open(dir.path_join(file), FileAccess.WRITE).store_string("{}")
	var base := dir.path_join("crate.gltf")
	var expected := {-1: "crate.gltf", 0: "crate.gltf", 1: "crate.gltf", 2: "crate.2k.gltf", 4: "crate.4k.gltf", 3: "crate.4k.gltf"}
	for quality: int in expected:
		var got := GSMapBspMesh.tiered_model_path(base, quality)
		_check(got == dir.path_join(expected[quality]), "model quality %d reads %s, got %s" % [quality, expected[quality], got])
	_check(GSMapBspMesh.tiered_model_path(dir.path_join("lamp.glb"), 3) == dir.path_join("lamp.glb"), "a glb without siblings stands")
	_check(GSMapBspMesh.tiered_model_path(dir.path_join("crate.glb"), 2) == dir.path_join("crate.2k.gltf"), "a glb takes its glTF siblings")
	_check(GSMapBspMesh.tiered_model_path(dir.path_join("crate.glb"), 1) == dir.path_join("crate.glb"), "medium keeps the glb")
	_check(GSMapBspMesh.model_cap(dir.path_join("crate.4k.gltf")) == 4096, "a 4k sibling raises the default cap")
	_check(GSMapBspMesh.model_cap(base) == GSMapBspMesh.model_texture_max, "the 1k file keeps the cap")
	var saved := GSMapBspMesh.model_texture_max
	GSMapBspMesh.model_texture_max = 256
	_check(GSMapBspMesh.model_cap(dir.path_join("crate.4k.gltf")) == 256, "a cap somebody set stands")
	GSMapBspMesh.model_texture_max = saved


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	print("gs-map texture tier")
	var s := GSMapSurfaces.new()
	var r := GSMapTextureTier.apply(s, 0)
	_check(s.max_texture_size == 512 and s.half_res_masks and s.half_res_normals and r["quality"] == 0, "low caps at 512")
	GSMapTextureTier.apply(s, 1)
	_check(s.max_texture_size == 1024, "medium caps at 1024")
	GSMapTextureTier.apply(s, 3)
	_check(s.max_texture_size == 0 and not s.half_res_masks and not s.half_res_normals, "ultra is unlimited, full masks")
	_check(GSMapTextureTier.apply(s, 3, 1 << 30, -1)["quality"] == 3, "unmeasured free space never steps down")
	var gib := 1 << 30
	var f := GSMapTextureTier.fit(2, int(1.5 * gib), 760 * (1 << 20))
	_check(f["quality"] == 1 and f["fits"], "1.5 GiB of art in 760 MiB drops high to medium: %s" % f)
	f = GSMapTextureTier.fit(2, 10 * gib, 100 * (1 << 20))
	_check(f["quality"] == 0 and not f["fits"], "hopeless art lands on low and reports it does not fit: %s" % f)
	f = GSMapTextureTier.fit(2, 10 * gib, 100)
	GSMapTextureTier.quota_share = 0.0
	_check(GSMapTextureTier.fit(2, 10 * gib, 100)["quality"] == 2, "quota_share 0 turns the check off")
	GSMapTextureTier.quota_share = 0.8
	# The setting's order is 0, 1, 2, 4 (very high), 3 (ultra).
	GSMapTextureTier.apply(s, 4)
	_check(s.max_texture_size == 4096 and s.tier_quality == 4 and not s.half_res_normals, "very high caps at 4096")
	f = GSMapTextureTier.fit(3, gib, 6 * gib)
	_check(f["quality"] == 4, "ultra steps down to very high first: %s" % f)
	f = GSMapTextureTier.fit(4, gib, 2 * gib)
	_check(f["quality"] == 2, "very high steps down to high: %s" % f)
	GSMapTextureTier.apply(s, 4, gib, 2 * gib)
	_check(s.tier_quality == 2 and s.max_texture_size == 2048, "the quota step-down picks the folder too")
	_check(GSMapTextureTier.tier_folders(0) == PackedStringArray(["512", "1k", "2k", "4k", "8k"]), "low falls upwards")
	_check(GSMapTextureTier.tier_folders(4) == PackedStringArray(["4k", "2k", "1k", "512", "8k"]), "very high falls to lower tiers before ultra")
	_check(GSMapTextureTier.tier_folders(3) == PackedStringArray(["8k", "4k", "2k", "1k", "512"]), "ultra takes the best below it")
	_tier_folders_on_disk()
	_tiered_models()
	var before := s.max_texture_size
	_check(GSMapTextureTier.apply(s, 9).is_empty() and s.max_texture_size == before, "a bad level is refused and changes nothing")
	var saved := GSMapTextureTier.max_sides
	GSMapTextureTier.max_sides = [1, 2] as Array[int]
	_check(GSMapTextureTier.settings(0).is_empty(), "a short table is refused")
	GSMapTextureTier.max_sides = saved
	# follow(): a store's texture_quality drives current_quality and the surfaces the library builds.
	var store := _Store.new()
	GSMapTextureTier.current_quality = -1
	_check(GSMapTextureTier.apply_current(GSMapSurfaces.new()).is_empty(), "no current quality changes nothing")
	GSMapTextureTier.follow(store)
	_check(GSMapTextureTier.current_quality == 0, "follow reads the store (low)")
	var s2 := GSMapSurfaces.new()
	GSMapTextureTier.apply_current(s2)
	_check(s2.max_texture_size == 512, "apply_current uses the followed quality")
	store.set_value(&"texture_quality", 3)
	_check(GSMapTextureTier.current_quality == 3, "a change of texture_quality is followed")
	store.set_value(&"other", 0)
	_check(GSMapTextureTier.current_quality == 3, "other keys are ignored")
	store.set_value(&"texture_quality", 4)
	_check(GSMapTextureTier.current_quality == 4, "very high is not clamped to ultra")
	store.set_value(&"texture_quality", 3)
	_check(GSMapLocalMaps.surfaces_for({}).max_texture_size == 0, "GSMapLocalMaps.surfaces_for takes the tier (ultra unlimited)")
	GSMapTextureTier.current_quality = -1
	print("%d passed, %d failed" % [_passed, _failed])
	get_tree().quit(1 if _failed > 0 else 0)


class _Store extends RefCounted:
	signal changed(key: StringName, value: Variant, why: StringName)
	var values := {&"texture_quality": 0}

	func get_value(key: StringName) -> Variant:
		return values.get(key)

	func set_value(key: StringName, v: Variant) -> void:
		values[key] = v
		changed.emit(key, v, &"test")
