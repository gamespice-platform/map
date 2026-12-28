class_name GSMapBspMesh
extends "mesh_parts/mesh_props.gd"

## A converted map's drawn world and collision: the [code]gs-bsp-mesh[/code] files [code]gs-map-convert/bsp.py mesh[/code] writes ([code]<id>.json[/code] + [code]<id>.bin[/code]), read back into meshes, convex shapes and mover and volume records; start at [code]GSMapBspMesh.load_prefix(path)[/code] then [method build_node].
## Game-neutral: [method build_node] asks a callback for each surface's [Material]; [method hull_shapes] returns shapes with their kind and the game makes the bodies. Positions are metres in Godot axes, and every brush entity gets its own node at its origin so a door turns about its hinge.
## The .bin is planar and gzip'd, read synchronously with no thread (it runs in a browser), and its sha256 is checked against the manifest first.

## Forgets every static this class and the helpers it builds with hold (mesh, glass, decal, prop and surface caches), for a
## process that quits: a script's static var keeps its resources, and the exit check counts them as leaked. A running game never calls it.
static func release_statics() -> void:
	clear_cache()
	_glass_cache.clear()
	_cutouts.clear()
	_decal_shaders.clear()
	_decal_cache.clear()
	_decal_textures.clear()
	_support_material = null
	_tinted.clear()
	_warm_props.clear()
	GSMapSurfaces.clear_cache()
	GSMapOneWayGlass.clear_cache()
	GSMapCommand.clear_cache()


## One static body with a box per solid prop (see [constant SOLID_BOX]), in world space and with no meshes, for a
## server that draws nothing and a client that draws [method build_props] without [code]collide_fn[/code].
## The boxes match [method build_props]'s own solid bodies. Null when no prop is solid.
func build_prop_collision(scene_for: Callable = Callable()) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "SolidProps"
	var cache := {}
	var longest_of := {}
	for rec: Dictionary in kept_props():
		if not int(rec.get("solid", 0)) in SOLID_BOX:
			continue
		var n: Node3D = null
		if not rec.has("box"):
			n = _place_prop(rec, scene_for, cache, longest_of)
			if n == null and not rec.has("collide"):
				continue
		for box in _solid_boxes(rec, n):
			var shape := BoxShape3D.new()
			shape.size = box["size"]
			var cs := CollisionShape3D.new()
			cs.shape = shape
			cs.transform = box["transform"]
			body.add_child(cs)
		if n != null:
			n.free()
	_free_templates(cache)
	_decompose_cache.clear()
	if body.get_child_count() == 0:
		body.free()
		return null
	return body


## The manifest's props that carry a `phys` record: the rows of a game with no `phys_props` of its own. Props of the 3D sky are scenery.
func phys_props() -> Array:
	return (manifest.get("props", []) as Array).filter(func(rec: Dictionary) -> bool:
		return rec.get("phys") is Dictionary and not rec.get("sky3d", false))


## What to hang on a body of the game's own, per row of [param rows] and in their order, in the map's space: `node`, the
## drawn stand-in, not in a tree and the caller's to free (null for nothing to draw, or [param drawn] off), and `boxes`, its
## solid parts as {size, transform}. Call [method skip_props] with the same rows too. See docs/content.md.
func prop_stand_ins(rows: Array, scene_for: Callable = Callable(), drawn: bool = true) -> Array[Dictionary]:
	var recs := _records_of(rows)
	var build := _props_build(null, {}, scene_for, Callable())
	_preload_library_models(_library_ids(recs), scene_for, build["cache"])
	var out: Array[Dictionary] = []
	for rec: Dictionary in recs:
		out.append(_stand_in(build, rec, drawn))
	_stand_ins_end(build)
	return out


## [method prop_stand_ins] that reads its models on loader threads and pauses with [param slice], so frames go on.
func prop_stand_ins_async(slice: GSFrameSlice, rows: Array, scene_for: Callable = Callable()) -> Array[Dictionary]:
	var recs := _records_of(rows)
	var build := _props_build(null, {}, scene_for, Callable())
	await _preload_library_models_async(_library_ids(recs), scene_for, build["cache"], slice)
	await _read_models_async(build, slice, recs)
	var out: Array[Dictionary] = []
	for rec: Dictionary in recs:
		if slice.due():
			await slice.pause()
		out.append(_stand_in(build, rec, true))
	_stand_ins_end(build)
	return out


func _records_of(rows: Array) -> Array:
	var by_model := {}
	for rec: Dictionary in manifest.get("props", []):
		(by_model.get_or_add(str(rec.get("model", "")), []) as Array).append(rec)
	var out := []
	for row: Dictionary in rows:
		var at := prop_at(row)
		var found := row
		for rec: Dictionary in by_model.get(str(row.get("model", "")), []):
			if prop_at(rec).distance_to(at) <= SAME_PROP:
				found = rec
				break
		if found.get("size") is Array:
			# A game's row has all three sides, a manifest's record the longest.
			found = found.duplicate()
			found["sides"] = found["size"]
			found["size"] = (found["sides"] as Array).max()
		out.append(found)
	return out


func _stand_in(build: Dictionary, rec: Dictionary, drawn: bool) -> Dictionary:
	var n: Node3D = null
	var boxes: Array[Dictionary] = []
	if rec.has("box"):
		n = _support_block(rec)
		boxes.append(_solid_shape(rec, null))
	else:
		n = _place_prop(rec, build["scene_for"], build["cache"], build["longest_of"])
		boxes = _solid_boxes(rec, n)
		if n == null:
			if rec.has("sides") and not rec.has("collide") and not rec.has("bounds"):
				var at := prop_at(rec) + Vector3.UP * float(rec["sides"][1]) * 0.5
				rec["collide"] = {"box": rec["sides"], "at": [at.x, at.y, at.z], "yaw": rec.get("yaw", 0.0)}
			n = _proxy_for(rec)
	if boxes.is_empty() or boxes[0].is_empty():
		boxes = _whole_box(rec, n)
	if n != null and not drawn:
		n.free()
		n = null
	return {"node": n, "boxes": boxes}


## The box of a prop too small (or too large) for a static body, which one that moves still needs: the measured one, else the drawn one.
func _whole_box(rec: Dictionary, n: Node3D) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var src: Variant = rec.get("collide", rec.get("bounds"))
	if src is Dictionary and (src as Dictionary).has("box"):
		var d: Array = src["box"]
		var at: Array = src.get("at", rec.get("at", [0, 0, 0]))
		out.append({"size": Vector3(d[0], d[1], d[2]), "transform": Transform3D(
				Basis(Vector3.UP, deg_to_rad(float(src.get("yaw", rec.get("yaw", 0.0))))), Vector3(at[0], at[1], at[2]))})
	elif n != null:
		var box := _local_aabb(n)
		out.append({"size": box.size * n.scale, "transform": Transform3D(n.basis.orthonormalized(), n.position + n.basis * box.get_center())})
	return out


func _stand_ins_end(build: Dictionary) -> void:
	_free_templates(build["cache"])
	_decompose_cache.clear()
	clear_slim_cache()

func counts() -> Dictionary:
	var tris := 0
	var verts := 0
	for rec: Dictionary in surfaces:
		tris += int(rec["index_count"]) / 3
		verts += int(rec["vertex_count"])
	return {"surfaces": surfaces.size(), "vertices": verts, "triangles": tris, "hulls": hulls.size(),
			"movers": _movers.size(), "bytes": _blob.size()}


func describe() -> Dictionary:
	var d := counts()
	d["name"] = manifest.get("name")
	d["path"] = source_path
	return d


func describe_lines() -> PackedStringArray:
	var c := counts()
	return PackedStringArray([
		"bsp mesh %s (%s)" % [manifest.get("name"), source_path],
		"  %d surfaces, %d vertices, %d triangles, %d hulls, %d movers, %d bytes" % [
			c["surfaces"], c["vertices"], c["triangles"], c["hulls"], c["movers"], c["bytes"]],
	])
