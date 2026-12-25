class_name GSMapDoorStandIn
extends RefCounted

## The drawn panel of a prop_door_rotating, which is a placed model with no brush: a node at the hinge, yawed
## by the entity's [code]angles[/code], with a box panel that lies along the entity's local +Y (source axes)
## and a body of its own. [GSMapMoverNode] swings the node, so the panel and its collision turn with it.

## Width, height, thickness in metres.
const SIZE := Vector3(1.02, 2.13, 0.07)

static var _wood: ImageTexture


## Dark planks with a grain: a panel in one flat colour reads as a missing model.
static func wood_texture() -> ImageTexture:
	if _wood == null:
		var img := Image.create_empty(64, 64, false, Image.FORMAT_RGB8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 1
		for x in 64:
			var tone := rng.randf_range(0.85, 1.1)
			for y in 64:
				var k := 0.45 if x % 16 == 0 else tone * rng.randf_range(0.92, 1.08)
				img.set_pixel(x, y, Color(0.45 * k, 0.31 * k, 0.19 * k))
		img.generate_mipmaps()
		_wood = ImageTexture.create_from_image(img)
	return _wood


## The node for [param mover] (a prop_door_rotating record) with [param yaw_degrees] from the
## entity's angles. [param size] overrides [constant SIZE]; [param layer] is the collision layer.
static func build(mover: GSMapMover, yaw_degrees: float, size: Vector3 = SIZE, layer: int = 1) -> Node3D:
	if not is_nan(mover.panel_yaw):
		yaw_degrees = mover.panel_yaw
		if mover.panel_width > 0.1:
			size.x = mover.panel_width
	var root := Node3D.new()
	root.name = ("Door_%d" % mover.entity)
	root.position = mover.origin
	root.rotation.y = deg_to_rad(yaw_degrees)
	var panel := MeshInstance3D.new()
	panel.name = "Panel"
	var box := BoxMesh.new()
	box.size = Vector3(size.z, size.y, size.x)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = wood_texture()
	mat.uv1_triplanar = true
	mat.roughness = 0.8
	box.material = mat
	panel.mesh = box
	panel.position = Vector3(0.0, size.y * 0.5, -size.x * 0.5)
	root.add_child(panel)
	if mover.solid:
		var body := AnimatableBody3D.new()
		body.sync_to_physics = false
		body.name = "col_solid"
		body.collision_layer = layer
		body.collision_mask = 0
		body.set_meta(&"hull_kind", "solid")
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = box.size
		cs.shape = shape
		cs.position = panel.position
		body.add_child(cs)
		root.add_child(body)
	return root
