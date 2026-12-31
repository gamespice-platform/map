class_name GSMapPropQuery
extends RefCounted

## The two prop questions a box map answers about a shot: which prop a physics hit landed on, and which prop a
## point is inside. [GSMapBoxWorld] and a game's own box map call these with their furniture body and prop list.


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
	var table := GSSimPropBoxes.new()
	table.fill(props, catalogue)
	return table.containing_live(point, margin, live)
