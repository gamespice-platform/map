class_name GSMapPropBatch
extends RefCounted
## Draws a world's small static props as merged meshes, one surface per material per [member cell], instead of one node per prop (Fork: 4,300 props, 371 materials, 4,800 draws from one overlook).
## [method batch] bakes every plain prop under a world's [code]Props[/code] node (no script, skin, blend shapes or group; an idle [AnimationPlayer] is fine) of at most [member max_tris] triangles into one [ArrayMesh] per cell; larger meshes keep their LOD levels as one [MultiMeshInstance3D] per [member instance_cell], and a lone copy keeps its node.
## Chunks stay direct children of [code]Props[/code] so [GSMapVisibility] culls them; props group by fade distance (a quarter octave) and a chunk fades at its members' furthest reach. Collision bodies, proxies (meta [code]gs_map_proxy[/code]) and anything with behaviour are left as they are.

const CHANNEL := "gs_map.batch"

## The edge of a batching cell, metres. Smaller keeps frustum, occlusion and fade culling finer; larger folds more props into one draw.
var cell: float = 64.0
## Most triangles a prop's mesh may have to be merged; larger meshes stay their own node. 0 merges none.
var max_tris: int = 4096

## The edge of an instancing cell, metres: copies of one larger mesh within a cell are drawn as one [MultiMeshInstance3D]. 0 instances none.
var instance_cell: float = 256.0

## Props the last [method batch] folded meshes of.
var batched_props: int = 0
## Mesh copies folded, and the chunks drawn for them.
var batched_meshes: int = 0
var chunks: int = 0
## Larger mesh copies drawn as instances by the last [method batch], and the [MultiMeshInstance3D]s drawing them.
var instanced_meshes: int = 0
var multimeshes: int = 0


static var _batcher: RefCounted = GSNativeHooks.make(&"GSSimMapPropBatch", "static props keep their own meshes")


## Bakes small props into chunks and instances the larger copies that share a mesh.
# native-twin: GSSimMapPropBatch.batch
func batch(props: Node3D) -> int:
	var made: int = _batcher.batch(self, props)
	if max_tris > 0:
		GSLog.info(CHANNEL, "props batched", {"props": batched_props, "meshes": batched_meshes, "chunks": chunks,
				"cell": cell, "max_tris": max_tris, "instanced": instanced_meshes, "multimeshes": multimeshes})
	return made


## Each copy's transform relative to its instance node.
static func instance_transforms(list: Array, centre: Vector3) -> Array[Transform3D]:
	return _batcher.instance_transforms(list, centre)


## The static scene merge and shadow proxy builder share the native prop selection and mesh tools.
static func _plain(n: Node) -> bool:
	return _batcher.plain(n)


static func _collect(n: Node3D, parent_xf: Transform3D, own: Transform3D, out: Array[Dictionary]) -> void:
	out.append_array(_batcher.collect(n, parent_xf * own))


static func _small(mesh: Mesh, tris_of: Dictionary, most: int) -> bool:
	return _batcher.small(mesh, tris_of, most)


static func _material(mi: MeshInstance3D, s: int) -> Material:
	return _batcher.material(mi, s)


static func _arrays(mesh: Mesh, s: int) -> Array:
	return _batcher.arrays(mesh, s)


static func _format(mesh: Mesh, s: int) -> int:
	return _batcher.format(mesh, s)


static func _fade_bucket(end: float) -> int:
	return _batcher.fade_bucket(end)


static func _fade_like(node: GeometryInstance3D, list: Array, centre: Vector3) -> void:
	_batcher.fade_like(node, list, centre)


static func _chunk(list: Array) -> MeshInstance3D:
	return _batcher.chunk(list)


static func _flipped(idx: PackedInt32Array) -> PackedInt32Array:
	return _batcher.flipped(idx)
