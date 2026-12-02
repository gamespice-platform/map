class_name GSMapStaticMerge
extends GSMapPropBatch
## Draws a built scene's small static meshes as merged chunks: a surface per material per [member cell], instead of one node per piece (a route of rubble heaps, stones, planks and posts is hundreds of box draws).
## [method merge] bakes every plain mesh under a root, including meshes on a [StaticBody3D] (the collision shapes stay where they are), of at most [member max_tris] triangles into [ArrayMesh] chunks added to the root. Nodes that process each frame, groups, skins, moving bodies, hidden nodes and meshes with a visibility range are left alone, and so are meshes whose material reads the object's own space ([method object_space]) and cannot be redrawn from custom vertex data ([GSMapObjectSpace]): a chunk moves a mesh's origin, so such a texture would shift. A plain triplanar material is redrawn that way, so its texture stays where it was.

## Chunks made by the last [method merge], and the meshes folded into them.
var merged_chunks: int = 0
var merged_meshes: int = 0
## Meshes the last [method merge] left alone because their material works in object space and [GSMapObjectSpace] cannot reproduce it.
var skipped_object_space: int = 0
## Meshes folded into chunks with an object-space material redrawn from custom vertex data.
var rebaked_object_space: int = 0

var _object_space_of := {}   # material instance id -> bool


## Bakes the plain static meshes under [param root] into chunks; returns the number of chunks made.
func merge(root: Node3D) -> int:
	merged_chunks = 0
	merged_meshes = 0
	skipped_object_space = 0
	rebaked_object_space = 0
	_object_space_of.clear()
	if max_tris <= 0:
		return 0
	var tris_of := {}
	var parts: Array[Dictionary] = []
	for c in root.get_children():
		if c is Node3D:
			_gather(c as Node3D, (c as Node3D).transform, parts)
	var cells := {}
	for p in parts:
		var mi: MeshInstance3D = p["mi"]
		if not _small(mi.mesh, tris_of, max_tris):
			continue
		var at := (p["xf"] as Transform3D) * mi.get_aabb().get_center()
		var key := [Vector3i((at / cell).floor()), mi.cast_shadow, mi.layers, mi.gi_mode, mi.transparency, mi.material_overlay,
				mi.visibility_range_fade_mode, _fade_bucket(mi.visibility_range_end)]
		if not cells.has(key):
			cells[key] = []
		(cells[key] as Array).append(p)
	var done: Array[MeshInstance3D] = []
	for key: Array in cells:
		var list: Array = cells[key]
		# One mesh alone gains nothing from a chunk.
		if list.size() < 2:
			continue
		list = list.filter(_bake_object_space)
		if list.size() < 2:
			continue
		var node := _chunk(list)
		if node == null:
			continue
		node.name = "Merged"
		root.add_child(node)
		merged_chunks += 1
		for p: Dictionary in list:
			done.append(p["mi"])
	for mi in done:
		mi.get_parent().remove_child(mi)
		mi.free()
	merged_meshes = done.size()
	GSLog.info(CHANNEL, "static meshes merged", {"root": String(root.name), "meshes": merged_meshes, "chunks": merged_chunks, "cell": cell, "rebaked": rebaked_object_space, "skipped_object_space": skipped_object_space})
	return merged_chunks


## The mergeable meshes under [param n] (each [code]{mi, xf}[/code], [code]xf[/code] in the root's space).
func _gather(n: Node3D, xf: Transform3D, out: Array[Dictionary]) -> void:
	if not n.visible or n.has_meta(&"gs_map_proxy"):
		return
	var cls := n.get_class()
	# A script that never processes (a heap's make class, a gate's data) leaves its meshes static.
	if n.get_script() != null and (cls == "MeshInstance3D" or n.is_processing() or n.is_physics_processing()):
		return
	if cls == "MeshInstance3D":
		var mi := n as MeshInstance3D
		if mi.get_child_count() == 0 and mi.skin == null and mi.mesh != null and mi.visibility_range_begin <= 0.0 \
				and mi.visibility_parent.is_empty() and n.get_groups().is_empty():
			if object_space(mi):
				if not _rebakeable(mi):
					skipped_object_space += 1
					return
				out.append({"mi": mi, "xf": xf, "object_space": true})
				return
			out.append({"mi": mi, "xf": xf})
		return
	if cls != "Node3D" and cls != "StaticBody3D":
		return
	for c in n.get_children():
		if c is Node3D:
			_gather(c as Node3D, xf * (c as Node3D).transform, out)


## True when a material of [param mi] depends on the mesh's own origin, so baking it into a chunk (whose origin differs) would move its look: a triplanar uv1/uv2 without the world option, or a shader that reads VERTEX without MODEL_MATRIX (object-space position, displacement).
func object_space(mi: MeshInstance3D) -> bool:
	if _object_space_material(mi.material_override) or _object_space_material(mi.material_overlay):
		return true
	var mesh := mi.mesh
	for s in mesh.get_surface_count():
		var m: Material = mi.get_surface_override_material(s)
		if m == null:
			m = mesh.surface_get_material(s)
		if _object_space_material(m):
			return true
	return false


func _object_space_material(m: Material) -> bool:
	if m == null:
		return false
	var id := m.get_instance_id()
	if _object_space_of.has(id):
		return _object_space_of[id]
	var yes := false
	if m is BaseMaterial3D:
		var b := m as BaseMaterial3D
		yes = (b.uv1_triplanar and not b.uv1_world_triplanar) or (b.uv2_triplanar and not b.uv2_world_triplanar)
	elif m is ShaderMaterial:
		var sh := (m as ShaderMaterial).shader
		yes = sh != null and sh.code.contains("VERTEX") and not sh.code.contains("MODEL_MATRIX")
	if not yes and m.next_pass != null:
		yes = _object_space_material(m.next_pass)
	_object_space_of[id] = yes
	return yes


## True when every object-space material of [param mi] is one [GSMapObjectSpace] redraws (a mesh override or the mesh's own).
func _rebakeable(mi: MeshInstance3D) -> bool:
	if mi.material_overlay != null:
		return false
	if mi.material_override != null:
		return _surface_ok(mi.material_override)
	var mesh := mi.mesh
	for s in mesh.get_surface_count():
		var m: Material = mi.get_surface_override_material(s)
		if m == null:
			m = mesh.surface_get_material(s)
		if not _surface_ok(m):
			return false
	return true


func _surface_ok(m: Material) -> bool:
	return not _object_space_material(m) or GSMapObjectSpace.replacement(m) != null


## Gives part [param p] baked surfaces carrying the mesh-space position and normal its object-space materials read; false when a surface has no normals (the mesh keeps its node).
func _bake_object_space(p: Dictionary) -> bool:
	if not p.has("object_space"):
		return true
	var mi: MeshInstance3D = p["mi"]
	var mesh := mi.mesh
	var baked := {}
	for s in mesh.get_surface_count():
		var m := _material(mi, s)
		if not _object_space_material(m):
			continue
		var arrays := GSMapObjectSpace.bake(_arrays(mesh, s))
		if arrays.is_empty():
			return false
		baked[s] = [arrays, GSMapObjectSpace.replacement(m), _format(mesh, s) | GSMapObjectSpace.FORMAT]
	p["baked"] = baked
	rebaked_object_space += 1
	return true
