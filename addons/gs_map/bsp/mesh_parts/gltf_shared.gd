class_name GSMapGltfShared
extends RefCounted
## Reads a glTF whose images other models carry too, decoding each distinct image once. A converted map's generated boxes embed
## the same few 1024 px images in thousands of glbs: rp_asheville's 7769 embedded images are 40 distinct ones, 41 GB decoded per
## model against 60 MB decoded once. The engine is handed a one-pixel stand-in for each image, and
## [method GSMapBspMesh.slim_model_textures] puts the shared texture in its place through [method sources_of].

const PIXEL := "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4//8/AAX+Av4N70a4AAAAAElFTkSuQmCC"
const META := &"gs_map_image_sources"
const GLB_MAGIC := 0x46546C67

static var _decoded: Dictionary = {}  # sha256 of the encoded bytes -> Image, until [method drop_decoded]
static var _claimed: Dictionary = {}  # hashes some worker has decoded or is decoding
static var _mutex := Mutex.new()
## Images decoded in this process; the suite reads it.
static var decodes := 0


## The parsed state of the glTF at [param path] with its images left out, or null when it has none to share or cannot be read
## this way; the caller then parses the file whole. Safe on a worker.
static func parse(path: String) -> GLTFState:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 20:
		return null
	var glb := bytes.decode_u32(0) == GLB_MAGIC
	var from := 20 if glb else 0
	var length := bytes.decode_u32(12) if glb else bytes.size()
	if from + length > bytes.size():
		return null
	var text := bytes.slice(from, from + length).get_string_from_utf8()
	var json: Variant = JSON.parse_string(text) if text.strip_edges().begins_with("{") else null
	# Specular-glossiness is converted from the pixels while parsing, so those files need the real images.
	if not json is Dictionary or "KHR_materials_pbrSpecularGlossiness" in (json as Dictionary).get("extensionsUsed", []):
		return null
	var images: Array = (json as Dictionary).get("images", [])
	var sources: Array[Dictionary] = []
	var shared := 0
	for i in images.size():
		var src := _source(path, images[i], json, bytes, from + length + 8 if glb else -1)
		sources.append(src)
		if not src.is_empty():
			images[i] = {"name": str((images[i] as Dictionary).get("name", str(i))), "uri": PIXEL}
			shared += 1
	if shared == 0:
		return null
	var body := JSON.stringify(json, "", false, true).to_utf8_buffer()
	if glb:
		while body.size() % 4 != 0:
			body.append(0x20)
		var head := bytes.slice(0, 20)
		head.encode_u32(8, 20 + body.size() + bytes.size() - from - length)
		head.encode_u32(12, body.size())
		body = head + body + bytes.slice(from + length)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	state.filename = path.get_file().get_basename()
	if doc.append_from_buffer(body, path, state) != OK or state.get_images().size() != sources.size():
		return null
	state.set_meta(&"doc", doc)
	state.set_meta(META, sources)
	return state


## Each texture of [param state] that stands for a shared image, to that image's source; empty for a file parsed whole.
static func sources_of(state: GLTFState) -> Dictionary:
	var out := {}
	if state.has_meta(META):
		var sources: Array[Dictionary] = state.get_meta(META)
		var images := state.get_images()
		for i in images.size():
			if images[i] != null and not sources[i].is_empty():
				out[images[i]] = sources[i]
	return out


## The decoded image of [param src], read again from its file when it was dropped; null when the file no longer has it.
static func image(src: Dictionary) -> Image:
	_mutex.lock()
	var hit: Image = _decoded.get(src["hash"])
	_mutex.unlock()
	if hit != null:
		return hit
	var file := FileAccess.open(str(src["path"]), FileAccess.READ)
	if file == null:
		return null
	file.seek(int(src["at"]))
	return _decode(file.get_buffer(int(src["length"])), str(src["hash"]))


## Frees the decoded images; one needed again is decoded again.
static func drop_decoded() -> void:
	_mutex.lock()
	_decoded.clear()
	_mutex.unlock()


static func clear() -> void:
	_mutex.lock()
	_decoded.clear()
	_claimed.clear()
	_mutex.unlock()


## Where glTF image [param entry]'s bytes are, with their hash, or empty when the engine has to read it itself (a data URI, a
## view of an outside buffer, an imported texture, a format this does not decode). The first to meet a hash decodes it.
static func _source(path: String, entry: Dictionary, json: Dictionary, bytes: PackedByteArray, bin_at: int) -> Dictionary:
	var file := path
	var at := 0
	var data: PackedByteArray
	if entry.has("uri"):
		var uri := str(entry["uri"])
		if uri.begins_with("data:"):
			return {}
		file = path.get_base_dir().path_join(uri.uri_decode()).simplify_path()
		if file.begins_with("res://") and ResourceLoader.exists(file):
			return {}
		data = FileAccess.get_file_as_bytes(file)
	else:
		var views: Array = json.get("bufferViews", [])
		var n := int(entry.get("bufferView", -1))
		if bin_at < 0 or n < 0 or n >= views.size() or int(views[n].get("buffer", 0)) != 0 or (json["buffers"][0] as Dictionary).has("uri"):
			return {}
		at = bin_at + int(views[n].get("byteOffset", 0))
		data = bytes.slice(at, at + int(views[n].get("byteLength", 0)))
	if _format(data) == "":
		return {}
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	var key := ctx.finish().hex_encode()
	_mutex.lock()
	var first := not _claimed.has(key)
	_claimed[key] = true
	_mutex.unlock()
	if first:
		_decode(data, key)
	return {"hash": key, "path": file, "at": at, "length": data.size()}


static func _format(data: PackedByteArray) -> String:
	if data.size() < 16:
		return ""
	if data.decode_u32(0) == 0x474E5089:
		return "png"
	if data[0] == 0xFF and data[1] == 0xD8:
		return "jpg"
	return "webp" if data.decode_u32(0) == 0x46464952 and data.decode_u32(8) == 0x50424557 else ""


static func _decode(data: PackedByteArray, key: String) -> Image:
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	match _format(data):
		"png":
			err = img.load_png_from_buffer(data)
		"jpg":
			err = img.load_jpg_from_buffer(data)
		"webp":
			err = img.load_webp_from_buffer(data)
	if err != OK or img.is_empty():
		return null
	_mutex.lock()
	_decoded[key] = img
	decodes += 1
	_mutex.unlock()
	return img
