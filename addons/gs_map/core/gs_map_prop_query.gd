class_name GSMapPropQuery
extends RefCounted

## The two prop questions a box map answers about a shot: which prop a physics hit landed on, and which prop a
## point is inside. [GSMapBoxWorld] and a game's own box map call these with their furniture body and prop list.

const PROP_PIECES_SCRIPT := "res://addons/gs_props/core/gs_prop_pieces.gd"


## Which prop a physics query hit, from the collider and the shape index it reported; -1 for anything that is
## not a prop. [param meta] is the shape meta the map stored the prop index under.
static func from_hit(furniture: CollisionObject3D, meta: StringName, collider: Object, shape_index: int) -> int:
	if collider == null or collider != furniture:
		return -1

	var owner_id := furniture.shape_find_owner(shape_index)
	var node := furniture.shape_owner_get_owner(owner_id) as Node

	if node == null or not node.has_meta(meta):
		return -1

	return int(node.get_meta(meta))


## Which prop of [param props] [param point] is inside, within [param margin]: its catalogue pieces when it has
## some (gs-props' GSPropPieces; a shot through the gap under a tree's leaves hit no furniture), else its box.
## [param live] is an optional Callable(index) -> bool that skips a prop that is gone. -1 for none.
static func containing(props: Array, catalogue: Object, point: Vector3, margin: float, live: Callable = Callable()) -> int:
	var pieces_script: GDScript = load(PROP_PIECES_SCRIPT) as GDScript if ResourceLoader.exists(PROP_PIECES_SCRIPT) else null

	for index in range(props.size()):
		if live.is_valid() and not bool(live.call(index)):
			continue

		var prop: Dictionary = props[index]
		var size: Vector3 = prop["size"]
		var local: Vector3 = (prop["transform"] as Transform3D).affine_inverse() * point
		var half := size * 0.5 + Vector3.ONE * margin
		var pieces: Array = catalogue.call(&"pieces_of", prop["id"]) if catalogue != null else []

		if not pieces.is_empty() and pieces_script != null:
			if bool(pieces_script.call(&"contains", pieces, local, margin)):
				return index
			continue

		if absf(local.x) <= half.x and local.y >= -margin and local.y <= size.y + margin \
				and absf(local.z) <= half.z:
			return index

	return -1


## Fills [param table] (gs-sim's [code]GSSimPropBoxes[/code]) with [param props] in order, the pieces of each
## id once: what [method containing] reads, for a native walk of the same question.
static func fill(table: RefCounted, props: Array, catalogue: Object) -> void:
	table.call(&"clear")
	var kinds: Dictionary = {}
	var has_pieces := catalogue != null and ResourceLoader.exists(PROP_PIECES_SCRIPT)
	for prop: Dictionary in props:
		var id: Variant = prop["id"]
		if not kinds.has(id):
			var pieces: Array[PackedVector3Array] = []
			if has_pieces:
				pieces.assign(catalogue.call(&"pieces_of", id) as Array)
			kinds[id] = int(table.call(&"add_kind", pieces))
		table.call(&"add", prop["transform"], prop["size"], kinds[id])
