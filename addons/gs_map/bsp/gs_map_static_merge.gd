class_name GSMapStaticMerge
extends GSMapPropBatch
## Draws a built scene's small static meshes as merged chunks: a surface per material per [member cell], instead of one node per piece (a route of rubble heaps, stones, planks and posts is hundreds of box draws).
## [method merge] bakes every plain mesh under a root, including meshes on a [StaticBody3D] (the collision shapes stay where they are), of at most [member max_tris] triangles into [ArrayMesh] chunks added to the root. Nodes that process each frame, groups, skins, moving bodies, hidden nodes and meshes with a visibility range are left alone.

## Chunks made by the last [method merge], and the meshes folded into them.
var merged_chunks: int = 0
var merged_meshes: int = 0


## Bakes the plain static meshes under [param root] into chunks; returns the number of chunks made.
func merge(root: Node3D) -> int:
	merged_chunks = 0
	merged_meshes = 0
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
	GSLog.info(CHANNEL, "static meshes merged", {"root": String(root.name), "meshes": merged_meshes, "chunks": merged_chunks, "cell": cell})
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
			out.append({"mi": mi, "xf": xf})
		return
	if cls != "Node3D" and cls != "StaticBody3D":
		return
	for c in n.get_children():
		if c is Node3D:
			_gather(c as Node3D, xf * (c as Node3D).transform, out)
