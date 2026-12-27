class_name GSMapTrail
extends Node3D

## An [code]env_spritetrail[/code]: a camera-facing additive ribbon behind a moving point. It samples [member follow] (or its own
## position) each frame, keeps the samples younger than [member lifetime], and tapers [member start_width] to [member end_width]
## with the alpha fading to nothing. A trail that never moves draws nothing. Nothing ships: the ribbon is untextured.

## GameSpice Sim's ribbon: it owns the samples and the clock and writes the mesh. Without the library no trail is drawn.
const NATIVE_CLASS := &"GSSimMapTrail"

var lifetime := 0.5:
	set(v):
		lifetime = v
		_push_style()
var start_width := 0.2:
	set(v):
		start_width = v
		_push_style()
var end_width := 0.0:
	set(v):
		end_width = v
		_push_style()
var colour := Color(1, 1, 1, 1):
	set(v):
		colour = v
		_push_style()
## Node whose position is trailed; null trails this node itself.
var follow: Node3D = null
## Most samples kept, so a fast follower cannot grow the mesh without bound.
var max_samples := 48:
	set(v):
		max_samples = v
		_push_style()
## Smallest move that adds a sample, in metres.
var min_step := 0.03:
	set(v):
		min_step = v
		_push_style()

var _mesh := ImmediateMesh.new()
var _view: MeshInstance3D
var _native: RefCounted = null


func _init() -> void:
	_native = GSNativeHooks.make(NATIVE_CLASS, "trails are not drawn")
	if _native != null:
		_native.call(&"attach", _mesh)
		_push_style()


func _push_style() -> void:
	if _native != null:
		_native.call(&"set_style", lifetime, start_width, end_width, colour, max_samples, min_step)


func _ready() -> void:
	_view = MeshInstance3D.new()
	_view.mesh = _mesh
	_view.top_level = true
	_view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_view.material_override = m
	add_child(_view)


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var at := follow.global_position if follow != null and is_instance_valid(follow) else global_position
	advance(delta, at, cam.global_position if cam != null else at + Vector3.UP * 10.0)


## Moves the clock on by [param delta], samples [param at] and rebuilds the ribbon facing [param eye]. Returns the sample count.
func advance(delta: float, at: Vector3, eye: Vector3) -> int:
	if _native == null:
		return 0
	return _native.call(&"advance", delta, at, eye)  # perf-lint: allow dynamic_call optional native class, one call a trail a frame


func sample_count() -> int:
	return _native.call(&"count") if _native != null else 0
