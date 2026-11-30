class_name GSMapShapeChunks
extends RefCounted

## Puts a static body's many shapes on several bodies of at most [member per_body] shapes each: the first
## [member per_body] on the root body itself, the rest on part bodies made under it (named [constant PART_NAME], with
## the root's layers, mask, priority, physics material, constant velocities, metadata and groups as they are when
## the part is made). Godot frees a body's shapes one at a time, each walking all the others, so one body of 65,000
## boxes (a converted Playlot map) took four minutes to free; the same boxes in bodies of 256 free in well under a
## second all told.
##
## Use it for a STATIC body only: a part body is a separate collider (a ray's collider is the part, which carries the
## root's metadata), so a moving body, a rigid body, or one whose shapes a game later moves between bodies, stays
## whole. After changing the root's layers call [method sync_parts]. Walks over the result must descend into children
## (find_children, a recursive walk and a navigation source parse all do). [method bodies_of] lists root and parts.
##
##     var chunks := GSMapShapeChunks.new(body)
##     for box in boxes:
##         chunks.add_shape(box_shape, box_transform)

## Shapes one body holds when a caller does not say. 0 = no limit (everything on the root body).
const DEFAULT_PER_BODY := 256
## The name every part body gets (Godot makes siblings' names unique).
const PART_NAME := &"ShapePart"
## Metadata (true) on every part body, which [method bodies_of] finds them by.
const META_PART := &"gs_shape_part"

## Process-wide shapes per body for callers that pass -1 (the default); a game or test may change it. 0 = no limit.
static var per_body_default := DEFAULT_PER_BODY

## The body the first shapes go on; parts are made as its children, at its origin.
var root: StaticBody3D = null
## Most shapes on one body. 0 = no limit.
var per_body := DEFAULT_PER_BODY
## Called with each new part body after it is set up and added (a game's own layer or group rules), when valid.
var on_part: Callable = Callable()
## Part bodies made so far.
var parts := 0
## Shapes added so far.
var shapes := 0

var _current: StaticBody3D = null
var _in_current := 0


## [param shapes_per_body] -1 takes [member per_body_default]. Shapes the root already holds count towards its share.
func _init(root_body: StaticBody3D, shapes_per_body: int = -1, part_fn: Callable = Callable()) -> void:
	root = root_body
	per_body = per_body_default if shapes_per_body < 0 else shapes_per_body
	on_part = part_fn
	_current = root_body
	_in_current = _direct_shapes(root_body) if root_body != null else 0


## The body the next shape goes on: the root until it is full, then a fresh part under it, and so on.
func body_for_next() -> StaticBody3D:
	if per_body > 0 and _in_current >= per_body:
		_current = _make_part()
		_in_current = 0
	_in_current += 1
	shapes += 1
	return _current


## Adds [param node] (a CollisionShape3D or CollisionPolygon3D, its transform in the root's space) to the next body.
func add(node: Node3D) -> void:
	body_for_next().add_child(node)


## A new CollisionShape3D holding [param shape] at [param at] (in the root's space), on the next body.
func add_shape(shape: Shape3D, at: Transform3D = Transform3D.IDENTITY) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = at
	body_for_next().add_child(cs)
	return cs


## [param body] and the part bodies under it, root first.
static func bodies_of(body: StaticBody3D) -> Array[StaticBody3D]:
	var out: Array[StaticBody3D] = []
	if body == null:
		return out
	out.append(body)
	for child in body.get_children():
		if child is StaticBody3D and bool(child.get_meta(META_PART, false)):
			out.append(child as StaticBody3D)
	return out


## The CollisionShape3D and CollisionPolygon3D nodes on [param body] and its parts.
static func shape_count(body: StaticBody3D) -> int:
	var n := 0
	for b in bodies_of(body):
		n += _direct_shapes(b)
	return n


## Copies the root's collision settings, metadata and groups onto its parts again, after a caller changed the root.
static func sync_parts(body: StaticBody3D) -> void:
	for b in bodies_of(body):
		if b != body:
			_copy_settings(body, b)


func _make_part() -> StaticBody3D:
	var part := StaticBody3D.new()
	part.name = PART_NAME
	_copy_settings(root, part)
	root.add_child(part)
	parts += 1
	if on_part.is_valid():
		on_part.call(part)
	return part


static func _copy_settings(from: StaticBody3D, to: StaticBody3D) -> void:
	to.collision_layer = from.collision_layer
	to.collision_mask = from.collision_mask
	to.collision_priority = from.collision_priority
	to.physics_material_override = from.physics_material_override
	to.constant_linear_velocity = from.constant_linear_velocity
	to.constant_angular_velocity = from.constant_angular_velocity
	to.disable_mode = from.disable_mode
	to.input_ray_pickable = from.input_ray_pickable
	for key: StringName in from.get_meta_list():
		to.set_meta(key, from.get_meta(key))
	to.set_meta(META_PART, true)
	for group: StringName in from.get_groups():
		if not String(group).begins_with("_"):
			to.add_to_group(group, true)


static func _direct_shapes(body: Node) -> int:
	var n := 0
	for child in body.get_children():
		if child is CollisionShape3D or child is CollisionPolygon3D:
			n += 1
	return n
