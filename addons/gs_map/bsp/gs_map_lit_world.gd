class_name GSMapLitWorld
extends Node
## Keeps a lightmapped world's actors lit like the baked scene: the author's per-leaf ambient at the camera drives the Environment's ambient, and the live lamps that only duplicated the bake are freed.

var world: GSMapBspMesh = null
var environment: Environment = null
## The node the world is drawn under when it is moved: the camera is sampled in its frame.
var frame: Node3D = null
## The scene's sun, raised to [member min_sun_energy] so shadowed interiors of a dim map still read; null leaves it alone.
var sun: DirectionalLight3D = null
## Least energy [member sun] keeps (0: no floor).
var min_sun_energy: float = 0.0
## The frame, in GameSpice Sim: the ambient at the camera, five times a second.
var _native: RefCounted = GSNativeHooks.make(&"GSSimLitWorld", "actors keep the scene's ambient")


## Whether [param world] is drawn from its lightmap with [param enabled] on (a cvar or setting); the same test [member GSMapSurfaces.use_lightmap] applies.
static func wanted(world: GSMapBspMesh, enabled: bool = true) -> bool:
	return enabled and world != null and world.has_lightmap()


## Adds the driver under [param parent] for a world drawn lightmapped, freeing every node of [param lamps] (the lights the bake already holds; keep dynamic ones out of the list). [param p_frame] is the world's node when it is not at the origin. Returns null when the world is not lit this way.
static func attach(parent: Node, world: GSMapBspMesh, environment: Environment, lamps: Array = [], enabled: bool = true, p_frame: Node3D = null) -> GSMapLitWorld:
	if not wanted(world, enabled):
		return null
	for lamp: Node in lamps:
		if is_instance_valid(lamp):
			lamp.queue_free()
	var node := GSMapLitWorld.new()
	node.name = "LitWorld"
	node.world = world
	node.environment = environment
	node.frame = p_frame
	parent.add_child(node)
	return node


## An actor's ambient [param c] after the visibility floor, its brightest channel at most 1.5 times its dimmest (one sample lights
## every prop on screen: next to a coloured lamp it painted them all red or blue) and, when set, within [member GSMapBspMesh.lightmap_max_chroma_ratio].
# native-twin: GSSimLitWorld.lifted
static func lifted(c: Color) -> Color:
	return ClassDB.class_call_static(&"GSSimLitWorld", &"lifted", c, GSMapBspMesh.visibility_floor, GSMapBspMesh.lightmap_max_chroma_ratio)


# native-twin: GSSimLitWorld.frame
func _process(delta: float) -> void:
	if _native != null:
		_native.frame(self, delta)
