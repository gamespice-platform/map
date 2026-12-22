class_name GSMapTrail
extends Node3D

## An [code]env_spritetrail[/code]: a camera-facing additive ribbon behind a moving point. It samples [member follow] (or its own
## position) each frame, keeps the samples younger than [member lifetime], and tapers [member start_width] to [member end_width]
## with the alpha fading to nothing. A trail that never moves draws nothing. Nothing ships: the ribbon is untextured.

## GameSpice Sim's ribbon, optional: it owns the samples and the clock and writes the mesh.
const NATIVE_CLASS := &"GSSimMapTrail"

## Off: a trail made from now on runs the script's sampling and ribbon loop, for a side by side check.
static var native_trail := true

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

var _pts: Array = []
var _times: Array = []
var _mesh := ImmediateMesh.new()
var _clock := 0.0
## True while the mesh holds a surface; a trail with nothing to draw then leaves the mesh alone instead of rebuilding it every frame.
var _drawn := false
var _view: MeshInstance3D
var _native: RefCounted = null


func _init() -> void:
	if native_trail and ClassDB.class_exists(NATIVE_CLASS):
		_native = ClassDB.instantiate(NATIVE_CLASS) as RefCounted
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
	if _native != null:
		return _native.call(&"advance", delta, at, eye)  # perf-lint: allow dynamic_call optional native class, one call a trail a frame
	_clock += delta
	if _pts.is_empty() or (_pts.back() as Vector3).distance_to(at) >= min_step:
		_pts.append(at)
		_times.append(_clock)
	while not _times.is_empty() and (_clock - float(_times[0]) > lifetime or _pts.size() > max_samples):
		_pts.remove_at(0)
		_times.remove_at(0)
	if _pts.size() < 2:
		if _drawn:
			_mesh.clear_surfaces()
			_drawn = false
		return _pts.size()
	_mesh.clear_surfaces()
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in _pts.size():
		var age := clampf((_clock - float(_times[i])) / maxf(lifetime, 0.001), 0.0, 1.0)
		var p: Vector3 = _pts[i]
		var prev: Vector3 = _pts[maxi(i - 1, 0)]
		var next: Vector3 = _pts[mini(i + 1, _pts.size() - 1)]
		var side := (next - prev).cross(eye - p)
		side = side.normalized() if side.length() > 0.0001 else Vector3.RIGHT
		var half := lerpf(start_width, end_width, age) * 0.5
		var c := Color(colour.r, colour.g, colour.b, colour.a * (1.0 - age))
		_mesh.surface_set_color(c)
		_mesh.surface_add_vertex(p + side * half)
		_mesh.surface_set_color(c)
		_mesh.surface_add_vertex(p - side * half)
	_mesh.surface_end()
	_drawn = true
	return _pts.size()


func sample_count() -> int:
	if _native != null:
		return _native.call(&"count")
	return _pts.size()
