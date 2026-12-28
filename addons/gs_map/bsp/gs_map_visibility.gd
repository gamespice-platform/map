class_name GSMapVisibility
extends Node

## Draws only what the camera could see, from a converted map's precomputed visibility: [code]vis.setup(world, world_node)[/code] in the scene, [code]vis.set_door_open(name, true)[/code] opens a door's area portals.
## The camera's cluster, not the frustum: a chunk is drawn when one of its clusters is in the union of the PVS rows around the camera and in an area reachable through open portals; the set is looked up again every [member move_step]. Occluders hide props and characters behind walls.
## Nothing runs on a headless host unless [member run_headless] is set.

const CHANNEL := "gs_map.visibility"

## GameSpice Sim's visibility walk: it owns the arrays, the items and the portals, and lists the items that change. Without it
## every chunk stays drawn (the occluders still work).
const NATIVE_CLASS := &"GSSimMapVis"

## GameSpice Sim's filter of the nodes entering and leaving the tree, found by name.
const WATCH_CLASS := &"GSSimTreeWatch"
## What a subclass may replace; one that does hears of every node in script.
const LIGHT_HOOKS: PackedStringArray = ["_on_light_added", "_on_light_removed"]

enum Mode { OFF, PVS, OCCLUDERS, BOTH }
enum Shadows { NONE, ALL, REACHING }

const MODE_NAMES := {"off": Mode.OFF, "pvs": Mode.PVS, "occluders": Mode.OCCLUDERS, "both": Mode.BOTH}

signal clusters_changed(camera_clusters: PackedInt32Array)

## off, pvs, occluders or both ([method parse_mode]); a part the map has no data for is skipped.
@export var mode: Mode = Mode.BOTH
## The camera to follow; unset follows the viewport's current camera.
@export var camera_ref: GSNodeRef = null
## Metres round the camera whose clusters count as its own, so crossing a leaf never shows a frame late.
@export var margin: float = 1.0
## Metres the camera moves before its clusters are looked up again.
@export var move_step: float = 0.25
## What a chunk hidden by the PVS still does: NONE disappears (light leaks where it shaded), ALL is drawn shadow-only, REACHING is drawn
## shadow-only only while a shadow-casting light that touches a drawn chunk reaches it.
@export var shadows: Shadows = Shadows.REACHING
## Metres past which a world chunk is not drawn: below 0 the map's own fog far plane, 0 never.
@export var chunk_view_distance: float = -1.0
@export var run_headless: bool = false

var world: GSMapBspMesh = null
var root: Node3D = null

var _planes := PackedFloat32Array()
var _nodes := PackedInt32Array()
var _leaf_cluster := PackedInt32Array()
var _cluster_area := PackedInt32Array()
var _pvs_offsets := PackedInt32Array()
var _pvs := PackedByteArray()
var _head: int = -1
var _clusters: int = 0
## [{node, clusters: PackedInt32Array, shown: bool}]
var _items: Array[Dictionary] = []
var _portals: Array = []
var _portal_open := {}
var _portal_targets := {}
var _occluder: OccluderInstance3D = null
var _viewport_had_occlusion: bool = false
var _last_pos := Vector3.INF
var _camera_clusters := PackedInt32Array()
var _updates: int = 0
var _native: RefCounted = null
var _light_rows := PackedFloat32Array()   # 8 floats a light for the native walk, reused by _light_row
var _dirty: bool = true
var _light_nodes: Array[Light3D] = []
var _lights_tree: SceneTree = null
var _light_watch: Object = null   # the native watch of the lights; null while the tree signals are connected instead


static func parse_mode(text: String) -> Mode:
	return MODE_NAMES.get(text.strip_edges().to_lower(), Mode.BOTH)


## Reads [param mesh]'s visibility and takes over [param drawn] (its [method GSMapBspMesh.build_node]
## tree, with [code]Props[/code] anywhere below it). Fails when the map has no visibility data;
## the world is then drawn as it was.
func setup(mesh: GSMapBspMesh, drawn: Node3D) -> GSResult:
	world = mesh
	root = drawn
	var info: Dictionary = mesh.manifest.get("vis", {})
	_clusters = int(info.get("clusters", 0))
	if _clusters > 0:
		_planes = mesh.vis_bytes("planes", 16).to_float32_array()
		_nodes = mesh.vis_bytes("nodes", 12).to_int32_array()
		_leaf_cluster = mesh.vis_bytes("leaf_cluster").to_int32_array()
		_cluster_area = mesh.vis_bytes("cluster_area").to_int32_array()
		_pvs_offsets = mesh.vis_bytes("pvs_offsets").to_int32_array()
		_pvs = mesh.vis_bytes("pvs", 1)
		_head = int(info.get("head", 0))
		if _pvs_offsets.size() != _clusters or _nodes.is_empty() or _leaf_cluster.is_empty():
			_clusters = 0
	_portals = info.get("portals", [])
	for e: Dictionary in info.get("portal_entities", []):
		var t := str(e.get("target", ""))
		if not t.is_empty() and not bool(e.get("window", false)):
			if not _portal_targets.has(t):
				_portal_targets[t] = []
			(_portal_targets[t] as Array).append(int(e["key"]))
	_native = _make_native()
	if _native == null:
		_clusters = 0
	_collect(drawn)
	_push_items()
	_build_occluder(mesh)
	_apply_view_distance(mesh)
	_last_pos = Vector3.INF
	GSLog.debug(CHANNEL, "visibility set up", describe())
	if _clusters == 0 and _occluder == null:
		return GSResult.fail(GSError.CODE_UNSUPPORTED, "the map has no visibility data", str(mesh.manifest.get("name", "")))
	_watch_lights()
	_apply_mode()
	return GSResult.success(self)


## The native walk holding this map's arrays; null (everything stays drawn) for a map without the data or a build without the class.
func _make_native() -> RefCounted:
	if _clusters == 0:
		return null
	var walk := GSNativeHooks.make(NATIVE_CLASS, "every chunk of a map stays drawn")
	if walk == null:
		return null
	var flat := PackedInt32Array()
	for p: Array in _portals:
		flat.append_array(PackedInt32Array([int(p[0]), int(p[1]), int(p[2])]))
	var held: bool = walk.call(&"load_map", {"planes": _planes, "nodes": _nodes, "leaf_cluster": _leaf_cluster, "cluster_area": _cluster_area,
			"pvs_offsets": _pvs_offsets, "pvs": _pvs, "head": _head, "portals": flat})
	if not held:
		return null
	for key: int in _portal_open:
		walk.call(&"set_portal_open", key, _portal_open[key])
	return walk


func _push_items() -> void:
	if _native == null:
		return
	var ends := PackedInt32Array()
	var clusters := PackedInt32Array()
	var bounds := PackedFloat32Array()
	for item in _items:
		clusters.append_array(item["clusters"])
		ends.append(clusters.size())
		var b: AABB = item["box"]
		bounds.append_array(PackedFloat32Array([b.position.x, b.position.y, b.position.z, b.size.x, b.size.y, b.size.z]))
	if not _native.call(&"set_items", ends, clusters, bounds):
		_native = null
		_clusters = 0


func set_mode(m: Mode) -> void:
	mode = m
	_apply_mode()


## Opens or closes one area portal by its key; a portal nobody set is open, so an unbound door never hides anything.
func set_portal_open(key: int, open: bool) -> void:
	_store_portal(key, open)
	_last_pos = Vector3.INF
	_dirty = true


## Opens or closes every area portal that follows the door named [param targetname].
func set_door_open(targetname: String, open: bool) -> void:
	for key: int in _portal_targets.get(targetname, []):
		_store_portal(key, open)
	_last_pos = Vector3.INF
	_dirty = true


func _store_portal(key: int, open: bool) -> void:
	_portal_open[key] = open
	if _native != null:
		_native.call(&"set_portal_open", key, open)


## Follows every [GSAreaPortal] under [param under] (key or door set): their state is applied now and on each change. Returns how many were bound.
func bind_area_portals(under: Node) -> int:
	var n := 0
	for p in under.find_children("*", "GSAreaPortal", true, false):
		var portal := p as GSAreaPortal
		if portal.key < 0 and portal.door.is_empty():
			continue
		if not portal.toggled.is_connected(_on_area_portal.bind(portal)):
			portal.toggled.connect(_on_area_portal.bind(portal))
		_on_area_portal(portal.open, portal)
		n += 1
	return n


func _on_area_portal(open: bool, portal: GSAreaPortal) -> void:
	if portal.key >= 0:
		set_portal_open(portal.key, open)
	if not portal.door.is_empty():
		set_door_open(portal.door, open)


## Door names that have area portals following them, for a game to bind.
func portal_doors() -> PackedStringArray:
	return PackedStringArray(_portal_targets.keys())


func has_pvs() -> bool:
	return _clusters > 0


func _pvs_on() -> bool:
	return _clusters > 0 and (mode == Mode.PVS or mode == Mode.BOTH)


func _apply_mode() -> void:
	var occl := _occluder != null and (mode == Mode.OCCLUDERS or mode == Mode.BOTH)
	if _occluder != null:
		_occluder.visible = occl
		if is_inside_tree():
			if occl:
				_viewport_had_occlusion = get_viewport().use_occlusion_culling or _viewport_had_occlusion
				get_viewport().use_occlusion_culling = true
			elif not _viewport_had_occlusion:
				get_viewport().use_occlusion_culling = false
	if not _pvs_on():
		_show_all()
	_last_pos = Vector3.INF


func _collect(drawn: Node3D) -> void:
	_items.clear()
	if _clusters == 0:
		return
	var stack: Array[Node] = [drawn]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.has_meta(&"vis_clusters"):
			_items.append({"node": n, "clusters": n.get_meta(&"vis_clusters"), "shown": true, "cast": false, "box": _aabb_under(n as Node3D, drawn) if n is Node3D else AABB()})
			continue
		if n.name == &"Props":
			for p in n.get_children():
				if p is Node3D:
					var box := _aabb_under(p as Node3D, drawn)
					if box.size != Vector3.ZERO:
						_items.append({"node": p, "clusters": clusters_in_box(box.grow(0.05)), "shown": true, "cast": false, "box": box})
			continue
		stack.append_array(n.get_children())
	for item in _items:
		if (item["clusters"] as PackedInt32Array).is_empty():
			item["clusters"] = PackedInt32Array([-1])   # touches no cluster: always drawn


## The bounds of every [VisualInstance3D] under [param n], in [param base]'s space.
static func _aabb_under(n: Node3D, base: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for v in n.find_children("*", "VisualInstance3D", true, false) + ([n] if n is VisualInstance3D else []):
		var xf := Transform3D.IDENTITY
		var at: Node = v
		while at != null and at != base:
			if at is Node3D:
				xf = (at as Node3D).transform * xf
			at = at.get_parent()
		var box: AABB = xf * (v as VisualInstance3D).get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


func _build_occluder(mesh: GSMapBspMesh) -> void:
	var verts := mesh.vis_bytes("occluder_vertices", 12).to_vector3_array()
	var index := mesh.vis_bytes("occluder_indices").to_int32_array()
	if verts.is_empty() or index.size() < 3:
		return
	var occ := ArrayOccluder3D.new()
	occ.set_arrays(verts, index)
	_occluder = OccluderInstance3D.new()
	_occluder.name = "Occluders"
	_occluder.occluder = occ
	root.add_child(_occluder)


func _apply_view_distance(mesh: GSMapBspMesh) -> void:
	var far := chunk_view_distance
	if far < 0.0:
		far = 0.0
		for f: Variant in mesh.environment_data().get("fog", []):
			if f is Dictionary and bool(f.get("enabled", false)) and float(f.get("far_z", -1)) > 0.0:
				far = maxf(far, float(f["far_z"]))
	if far <= 0.0:
		return
	for item in _items:
		var gi := item["node"] as GeometryInstance3D
		if gi != null and gi.visibility_range_end == 0.0:
			gi.visibility_range_end = far + 0.5 * gi.get_aabb().size.length()


func _process(_delta: float) -> void:
	if not _pvs_on() or (GSPlatform.is_headless() and not run_headless) or root == null:
		return
	var cam := _camera()
	if cam == null:
		return
	update_from(root.global_transform.affine_inverse() * cam.global_position)


func _camera() -> Camera3D:
	if camera_ref != null:
		return camera_ref.resolve_or_null(self, CHANNEL) as Camera3D
	return get_viewport().get_camera_3d()


## Shows and hides for a camera at [param local] (the drawn tree's space). Cheap when it has not moved.
func update_from(local: Vector3) -> void:
	if not _pvs_on() or local.distance_to(_last_pos) < move_step:
		return
	_last_pos = local
	_look_native(local)


## [method update_from] past its gate, walked in gs-sim. The lights are read here once, and only the items that change come back.
func _look_native(local: Vector3) -> void:
	var found: int = _native.call(&"look", local, margin, _dirty)  # perf-lint: allow dynamic_call optional native class, once a camera step
	if found == 0:
		return
	_dirty = false
	_camera_clusters = _native.call(&"camera_clusters")  # perf-lint: allow dynamic_call only when the camera's clusters change
	_updates += 1
	if found == 2:
		_show_all()
		clusters_changed.emit(_camera_clusters)
		return
	_light_rows.clear()
	if shadows == Shadows.REACHING and root != null and root.is_inside_tree():
		var inv := root.global_transform.affine_inverse()
		for light in _all_lights():
			if light.shadow_enabled and light.is_visible_in_tree():
				_light_row(light, local, inv)
	var changed: PackedInt32Array = _native.call(&"resolve", shadows, _light_rows)  # perf-lint: allow dynamic_call only when the camera's clusters change
	for i in range(0, changed.size(), 2):
		_set_shown(_items[changed[i]], changed[i + 1] == 1, changed[i + 1] == 2)
	clusters_changed.emit(_camera_clusters)


## Appends [param light] for the native walk: position, reach, 1 for a sun, the way it points.
func _light_row(light: Light3D, local: Vector3, inv: Transform3D) -> void:
	var at := local
	var reach := INF
	var sun := 0.0
	var dir := Vector3.ZERO
	if light is OmniLight3D:
		reach = (light as OmniLight3D).omni_range
		at = inv * light.global_position
	elif light is SpotLight3D:
		reach = (light as SpotLight3D).spot_range
		at = inv * light.global_position
	elif light is DirectionalLight3D:
		reach = (light as DirectionalLight3D).directional_shadow_max_distance
		sun = 1.0
		dir = (inv.basis * -light.global_basis.z).normalized()
	var o := _light_rows.size()
	_light_rows.resize(o + 8)
	_light_rows[o] = at.x
	_light_rows[o + 1] = at.y
	_light_rows[o + 2] = at.z
	_light_rows[o + 3] = reach
	_light_rows[o + 4] = sun
	_light_rows[o + 5] = dir.x
	_light_rows[o + 6] = dir.y
	_light_rows[o + 7] = dir.z


## Whether cluster [param c] is drawn for the camera's last position.
func is_cluster_visible(c: int) -> bool:
	if not _pvs_on() or _camera_clusters.is_empty() or c < 0 or c >= _clusters:
		return true
	return _native.call(&"sees", c)


## The leaf a point (the drawn tree's space) is in.
func leaf_at(p: Vector3) -> int:
	var node := _head
	while node >= 0:
		var pl := _nodes[node * 3] * 4
		var front := _planes[pl] * p.x + _planes[pl + 1] * p.y + _planes[pl + 2] * p.z - _planes[pl + 3] >= 0.0
		node = _nodes[node * 3 + (1 if front else 2)]
	return -1 - node


## Every cluster whose leaves a box (the drawn tree's space) touches.
func clusters_in_box(box: AABB) -> PackedInt32Array:
	if _clusters == 0:
		return PackedInt32Array()
	return _native.call(&"clusters_in_box", box)


## Every Light3D in the tree, kept current by the tree's node_added and node_removed signals.
func _all_lights() -> Array[Light3D]:
	return _light_nodes


func _enter_tree() -> void:
	_watch_lights()
	if _occluder != null:
		_apply_mode()


## Off the tree (a world built before its root is added) there is nothing to watch yet; [method _enter_tree] calls it again.
func _watch_lights() -> void:
	if not is_inside_tree():
		return
	var tree := get_tree()
	if tree == null or tree == _lights_tree:
		return
	_unwatch_lights()
	_lights_tree = tree
	if ClassDB.class_exists(WATCH_CLASS) and not GSNativeHooks.overridden(self, GSMapVisibility, LIGHT_HOOKS, "map lights"):
		_light_watch = ClassDB.instantiate(WATCH_CLASS)
		var none := PackedStringArray()
		_light_watch.call(&"watch", tree, PackedStringArray(["Light3D"]), none, none, _on_light_added, _on_light_removed)
	else:
		tree.node_added.connect(_on_light_added)
		tree.node_removed.connect(_on_light_removed)
	_light_nodes.clear()
	for l in tree.root.find_children("*", "Light3D", true, false):
		_light_nodes.append(l as Light3D)


# native-twin: GSSimTreeWatch.watch
func _on_light_added(n: Node) -> void:
	if n is Light3D and not _light_nodes.has(n):
		_light_nodes.append(n as Light3D)


func _on_light_removed(n: Node) -> void:
	if n is Light3D:
		_light_nodes.erase(n as Light3D)


func _unwatch_lights() -> void:
	if _light_watch != null:
		_light_watch.call(&"stop")
		_light_watch = null
	elif _lights_tree != null and is_instance_valid(_lights_tree):
		_lights_tree.node_added.disconnect(_on_light_added)
		_lights_tree.node_removed.disconnect(_on_light_removed)
	_lights_tree = null
	_light_nodes.clear()


func _set_shown(item: Dictionary, show: bool, cast: bool = false) -> void:
	if item["shown"] == show and item["cast"] == cast:
		return
	item["shown"] = show
	item["cast"] = cast
	var n: Node = item["node"]
	if not is_instance_valid(n):
		return
	if n.has_meta(&"shadow_proxy"):
		GSMapWorldShadow.mark(n, show or cast)   # a folded proxy stays on while any of its chunks is
		(n as Node3D).visible = show
		return
	if cast:
		(n as Node3D).visible = true
		for g in ([n] if n is GeometryInstance3D else n.find_children("*", "GeometryInstance3D", true, false)):
			if g.has_meta(&"shadow_cell"):
				(g as Node3D).visible = false   # its shadow is its cell's proxy, an item of its own
				continue
			if not g.has_meta(&"vis_cast"):
				g.set_meta(&"vis_cast", (g as GeometryInstance3D).cast_shadow)
			(g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		return
	for g in ([n] if n is GeometryInstance3D else n.find_children("*", "GeometryInstance3D", true, false)):
		if g.has_meta(&"shadow_cell"):
			(g as Node3D).visible = true
		if g.has_meta(&"vis_cast"):
			(g as GeometryInstance3D).cast_shadow = g.get_meta(&"vis_cast")
			g.remove_meta(&"vis_cast")
	(n as Node3D).visible = show


func _show_all() -> void:
	for item in _items:
		_set_shown(item, true)
	if _native != null:
		_native.call(&"show_all")
	_camera_clusters = PackedInt32Array()
	_dirty = true


## How many registered nodes are drawn now, of how many.
func shown_count() -> Vector2i:
	var on := 0
	for item in _items:
		if item["shown"]:
			on += 1
	return Vector2i(on, _items.size())


func describe() -> Dictionary:
	var shown := shown_count()
	return {"mode": MODE_NAMES.find_key(mode), "clusters": _clusters, "items": shown.y, "shown": shown.x,
			"camera_clusters": _camera_clusters.size(), "portals": _portals.size(),
			"occluder_triangles": (_occluder.occluder as ArrayOccluder3D).indices.size() / 3 if _occluder != null else 0,
			"updates": _updates}


func describe_lines() -> PackedStringArray:
	var d := describe()
	return PackedStringArray(["visibility %s: %d clusters, %d/%d drawn, camera in %d, %d portals, %d occluder triangles" % [
		d["mode"], d["clusters"], d["shown"], d["items"], d["camera_clusters"], d["portals"], d["occluder_triangles"]]])


func _exit_tree() -> void:
	_unwatch_lights()
	if _occluder != null and not _viewport_had_occlusion and get_viewport() != null:
		get_viewport().use_occlusion_culling = false
