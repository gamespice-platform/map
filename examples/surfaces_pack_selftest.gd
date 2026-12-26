extends Node

## The surface textures left out of the client shell's pck still resolve once a pack carrying them is mounted and listed in
## GSMapSurfaces.fallback_roots. The pack is built here (PCKPacker, three 4x4 textures for one kind); no CDN, no GameSpice Cloud.

const POOL := "res://gs_cloud/synth/1/surfaces"
const MISSING_ROOT := "res://shell_without_surfaces"


## What the lit material reads of a drawn world.
class LitWorld extends RefCounted:
	var floor_lift := 1.0
	var lightmap_max_chroma_ratio := 0.0

	func lightmap_page(_page: int) -> Texture2D:
		return null

	func lightmap_scale() -> float:
		return 1.0

	func light_floor() -> Color:
		return Color.BLACK

	func flat_shade() -> float:
		return 0.0


var _passed := 0
var _failed := 0


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		print("FAIL ", what)


func _run() -> void:
	print("gs-map surfaces pack")
	var pck := _build_pack()
	_check(not pck.is_empty(), "synthetic pack built")

	var s := GSMapSurfaces.new(MISSING_ROOT)
	_check(not s.try_material(&"brick").ok, "before the mount: the shell has no textures and says io")
	_check(s.try_material(&"brick").code() == GSError.CODE_IO, "before the mount: the failure code is io")
	_check(GSMapSurfaces.fallback_roots.is_empty(), "no fallback root by default")

	_check(ProjectSettings.load_resource_pack(pck), "synthetic pack mounts")
	var plain := GSMapSurfaces.new(MISSING_ROOT)
	_check(not plain.try_material(&"brick").ok, "mounted but not listed: still not found (the root is explicit)")

	GSMapSurfaces.fallback_roots = PackedStringArray([POOL])
	var fresh := GSMapSurfaces.new(MISSING_ROOT)
	var res := fresh.try_material(&"brick")
	_check(res.ok, "listed: the kind resolves through the mounted pack")
	if res.ok:
		var m: StandardMaterial3D = res.value
		_check(m.albedo_texture != null and m.albedo_texture.get_width() == 4, "albedo came from the pack")
		_check(m.normal_texture != null and m.roughness_texture != null, "normal and roughness came from the pack")
	_check(not fresh.try_material(&"concrete").ok, "a kind the pack lacks still fails")
	var grid := GSMapSurfaces.new()
	grid.stand_in_texture = ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGB8))
	grid.use_lightmap = false
	var sm := grid._stand_in_material(RefCounted.new(), {"colour": [0.2, 0.4, 0.6]}, {"kind": &"brick"}, {}) as StandardMaterial3D
	_check(sm != null and sm.albedo_texture == grid.stand_in_texture and sm.albedo_color.is_equal_approx(Color(0.2, 0.4, 0.6)), "stand_in_texture replaces the photo kind, tinted to the face colour")

	# Pale originals (cp-gallery-b1 cream walls) must not push the tint to a blown-out wall.
	_check(is_equal_approx(GSMapSurfaces.soft_ceiling(0.4), 0.4), "soft_ceiling leaves a mid grey alone")
	_check(absf(GSMapSurfaces.soft_ceiling(0.8) - 0.61) < 0.02, "soft_ceiling pulls a 0.8 original to about 0.61")
	_check(GSMapSurfaces.soft_ceiling(5.0) <= GSMapSurfaces.PALE_CEILING + 0.001, "soft_ceiling never passes the ceiling")

	var pale := Image.create(4, 4, false, Image.FORMAT_RGB8)
	pale.fill(Color(0.85, 0.85, 0.85))
	_check(GSMapSurfaces.pale_set_tint(ImageTexture.create_from_image(pale)).r < 0.8, "a near-white PBR albedo gets a grey tint under 0.8")
	var mid := Image.create(4, 4, false, Image.FORMAT_RGB8)
	mid.fill(Color(0.4, 0.4, 0.4))
	_check(GSMapSurfaces.pale_set_tint(ImageTexture.create_from_image(mid)) == Color.WHITE, "a mid albedo keeps a white tint")

	# A map pin's tint on its library set multiplies it, unless that takes it away from the original.
	var white := Image.create(4, 4, false, Image.FORMAT_RGB8)
	white.fill(Color(0.6, 0.6, 0.6))
	var set_tex := ImageTexture.create_from_image(white)
	var door := {"generic": "pbr_planks", "free": "pbr:pbr_planks", "tint": [0.55, 0.7, 0.42], "colour": [0.33, 0.42, 0.25]}
	_check(GSMapSurfaces.pin_tint(door, set_tex).is_equal_approx(Color(0.55, 0.7, 0.42)), "a pinned tint is drawn")
	door["colour"] = [0.6, 0.6, 0.6]
	_check(GSMapSurfaces.pin_tint(door, set_tex) == Color.WHITE, "a tint that leaves the original's colour is not")
	door.erase("colour")
	var verge := {"generic": "pbr_grass+pbr_gravel", "free": "pbr:pbr_grass", "free2": "pbr:pbr_gravel", "tint": [0.55, 0.7, 0.42]}
	_check(GSMapSurfaces.pin_tint(verge, set_tex).is_equal_approx(Color(0.55, 0.7, 0.42)), "a two-set blend pin's tint is drawn")
	verge["free2"] = "pbr:pbr_rock"
	_check(GSMapSurfaces.pin_tint(verge, set_tex) == Color.WHITE, "a blend whose second layer is not the pin's keeps white")
	door["generic"] = "plaster"
	_check(GSMapSurfaces.pin_tint(door, set_tex) == Color.WHITE, "a generic look's tint stays off a library set")

	# A missing set drawn as the pack's small albedo keeps the pin's tint.
	door["generic"] = "pbr_planks"
	var small := ProjectSettings.globalize_path("user://fb_pbr_planks.png")
	white.save_png(small)
	var fallback := grid._stand_in_material(RefCounted.new(), door, {"file": small}, {}) as StandardMaterial3D
	_check(fallback != null and fallback.albedo_color.is_equal_approx(Color(0.55, 0.7, 0.42)), "a pack fallback albedo takes the pinned tint")

	_check_second_layer(white)

	GSMapSurfaces.fallback_roots = PackedStringArray()
	print("RESULT %d passed, %d failed" % [_passed, _failed])
	get_tree().quit(1 if _failed > 0 else 0)


## An internal pack's terrain draws both of its own textures, mixed by the vertex weight; one without a second stays plain.
func _check_second_layer(img: Image) -> void:
	var dir := ProjectSettings.globalize_path("user://")
	for f: String in ["orig_a.png", "orig_b.png"]:
		img.save_png(dir.path_join(f))
	var own := GSMapSurfaces.new()
	var two := {"orig": "orig_a.png", "orig2": "orig_b.png", "alpha_offset": 0}
	var cache := {}
	var unlit := own._original_material(RefCounted.new(), two, dir, false, cache) as ShaderMaterial
	_check(unlit != null and unlit.get_shader_parameter("use_uv") == true and unlit.get_shader_parameter("albedo2_tex") != null, "an unlit original terrain draws its second texture")
	_check(own._original_material(RefCounted.new(), {"orig": "orig_a.png"}, dir, false, cache) is StandardMaterial3D, "the same first texture without a second stays a plain material")
	var world := LitWorld.new()
	two["lightmap_page"] = 0
	var lit := own._original_material(world, two, dir, true, cache) as ShaderMaterial
	_check(lit != null and lit.get_shader_parameter("has_blend") == true and lit.get_shader_parameter("use_uv") == true and lit.get_shader_parameter("albedo2_tex") != null, "a lit original terrain draws its second texture")


func _build_pack() -> String:
	var stage := ProjectSettings.globalize_path("user://surf_stage")
	DirAccess.make_dir_recursive_absolute(stage)
	var packer := PCKPacker.new()
	var out := ProjectSettings.globalize_path("user://surfaces_synth.pck")
	if packer.pck_start(out) != OK:
		return ""
	var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
	img.fill(Color(0.5, 0.4, 0.3))
	for f in ["albedo", "normal", "roughness"]:
		var res_path := "%s/%s.res" % [stage, f]
		ResourceSaver.save(ImageTexture.create_from_image(img), res_path)
		var imp := "%s/%s.jpg.import" % [stage, f]
		var fa := FileAccess.open(imp, FileAccess.WRITE)
		fa.store_string('[remap]\n\nimporter="keep"\npath="%s/brick/%s.res"\n' % [POOL, f])
		fa.close()
		packer.add_file("%s/brick/%s.res" % [POOL, f], res_path)
		packer.add_file("%s/brick/%s.jpg.import" % [POOL, f], imp)
	if packer.flush() != OK:
		return ""
	return out
