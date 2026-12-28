extends "mesh_env.gd"

## How [GSMapBspMesh] caps, halves, compresses and shares its library models' textures.

## Longest side a library model's texture keeps (a glTF read at run time decodes to raw RGBA with mips, 85 MB for a 4k map); 0 keeps the model's own size, and every one is VRAM-compressed either way; below 0 leaves the textures as the glTF made them (the manor's static memory is 1624 MB uncapped, 400 MB at 2048). [method apply_config] layers it: this value, then `model_texture_max` in `cfg/addon/gs_map/*.yml`, then `GS_MAP_MODEL_TEXTURE_MAX`, then `--gs-map.model_texture_max=`.
static var model_texture_max: int = 2048


## Applies the operator's layers over [member model_texture_max]; [method build_props] calls it, so a game's own assignment is the weakest layer.
static func apply_config() -> void:
	var res := GSAddonConfig.load_dir("gs-map", {"model_texture_max": model_texture_max})
	if res.ok:
		model_texture_max = int((res.value as Dictionary).get("model_texture_max", model_texture_max))


## Whether [method slim_model_textures] halves a model's roughness, metallic and AO maps (the glTF ORM image); the diff against full size is in docs/surfaces.md.
static var model_half_masks: bool = true

## Whether [method slim_model_textures] halves a model's normal maps.
static var model_half_normals: bool = true


## Whether a material slot is cut to half size under the two options; albedo and emission never are.
static func slot_halves(slot: int, masks: bool, normals: bool) -> bool:
	return (masks and slot in [BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_METALLIC, BaseMaterial3D.TEXTURE_AMBIENT_OCCLUSION]) \
			or (normals and slot == BaseMaterial3D.TEXTURE_NORMAL)


## [param tex] at half size: a decoded image is resized before it is capped, mip-mapped and compressed; a compressed one loses its top mip, with no re-encode.
static func half_model_texture(tex: ImageTexture, max_size: int) -> ImageTexture:
	var img := tex.get_image()
	if img.is_compressed():
		return GSMapImagePrep.without_top_mip(tex) as ImageTexture
	if mini(img.get_width(), img.get_height()) >= 8:
		img.resize(img.get_width() / 2, img.get_height() / 2, Image.INTERPOLATE_LANCZOS)
	GSMapImagePrep.prepare_image(img, "model.png", max_size)
	return ImageTexture.create_from_image(img)


## Models that embed the same bytes get one slimmed texture; the key holds the source hash and the target, and [param img] is only read.
static func _slimmed_shared(tex: ImageTexture, img: Image, half: bool, max_size: int) -> ImageTexture:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(img.get_data())
	var key := "%s|%d|%d|%d|%d|%d" % [ctx.finish().hex_encode(), img.get_width(), img.get_height(), img.get_format(), int(half), max_size]
	_slim_mutex.lock()
	var hit: ImageTexture = _slim_shared.get(key)
	_slim_mutex.unlock()
	if hit != null:
		return hit
	var out: ImageTexture
	if half:
		out = half_model_texture(tex, max_size)
	elif img.is_compressed():
		out = tex
	else:
		var copy := img.duplicate() as Image
		GSMapImagePrep.prepare_image(copy, "model.png", max_size)  # a part-less name: every channel stays
		out = ImageTexture.create_from_image(copy)
	_slim_mutex.lock()
	if _slim_shared.has(key):
		out = _slim_shared[key]
	else:
		_slim_shared[key] = out
	_slim_mutex.unlock()
	return out


## [method _slimmed_shared] for an image [GSMapGltfShared] read, found by the hash of its encoded bytes; null when it is unreadable.
static func _slimmed_source(src: Dictionary, half: bool, max_size: int) -> ImageTexture:
	var key := "src:%s|%d|%d" % [src["hash"], int(half), max_size]
	_slim_mutex.lock()
	var hit: ImageTexture = _slim_shared.get(key)
	_slim_mutex.unlock()
	if hit != null:
		return hit
	var img := GSMapGltfShared.image(src)
	if img == null:
		return null
	var out := _slimmed_shared(ImageTexture.create_from_image(img), img, half, max_size)
	_slim_mutex.lock()
	_slim_shared[key] = out
	_slim_mutex.unlock()
	return out


## Replaces every texture of the materials under [param root] with a capped, mip-mapped, compressed copy (once per texture, so a
## texture two materials share stays shared) and frees the raw image; returns how many were replaced. Roughness, metallic, AO and
## normal maps are halved first under [member model_half_masks] and [member model_half_normals]. [param sources] names the
## textures that only stand for a shared image ([method GSMapGltfShared.sources_of]).
static func slim_model_textures(root: Node, max_size: int, sources := {}) -> int:
	var done := {}
	var halved := {}
	var meshes := {}
	var changed := 0
	for found in root.find_children("*", "MeshInstance3D", true, false):
		var mi := found as MeshInstance3D
		if mi.mesh == null or meshes.has(mi.mesh):
			continue
		meshes[mi.mesh] = true
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if m == null or done.has(m):
				continue
			done[m] = true
			for slot in BaseMaterial3D.TEXTURE_MAX:
				var tex := m.get_texture(slot as BaseMaterial3D.TextureParam) as ImageTexture
				if tex == null:
					continue
				var half := slot_halves(slot, model_half_masks, model_half_normals)
				var seen := halved if half else done
				if not seen.has(tex) and sources.has(tex):
					seen[tex] = _slimmed_source(sources[tex], half, max_size)
				elif not seen.has(tex):
					var img := tex.get_image()
					seen[tex] = tex if img == null else _slimmed_shared(tex, img, half, max_size)
				if seen[tex] != tex:
					m.set_texture(slot as BaseMaterial3D.TextureParam, seen[tex])
					changed += 1
	return changed
