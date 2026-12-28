class_name GSMapWorld
extends Node3D

## A converted map's whole world from one call: [code]GSMapWorld.build(prefix, callables, options)[/code] gives the drawn mesh with its glass, the collision hulls, the I/O runtime, every entity class, volumes, effects, sounds, per-map settings and state replication; call [code]world.step(bodies)[/code] each tick.
## The game plugs its callables in once ([code]damage_fn, move_fn, event_fn, effect_fn, send_fn[/code]).
## Nothing here names GameSpice Player Controller: ladders and water reach it through [code]ladder_fn[/code] and [code]swim_fn[/code], which get an [code]Array[AABB][/code].

const CHANNEL := "map.world"
## Preloaded so a checkout whose class cache predates the file still parses.
const _TouchDoors := preload("gs_map_touch_doors.gd")
const _Followers := preload("gs_map_followers.gd")
const _Barriers := preload("gs_map_barriers.gd")
const _Hung := preload("gs_map_hung.gd")
const _Footing := preload("../bsp/gs_map_footing.gd")
const HOOKS := ["damage_fn", "move_fn", "event_fn", "effect_fn", "actor_fn", "propdata_fn", "player_fn"]

var mesh: GSMapBspMesh
var io: GSMapIO
var volumes: GSMapVolumes
## The host's state broadcaster (null on a client).
var sync: GSMapStateSync
## Per-map settings; null when the options named none.
var config: GSMapConfig
var config_result: GSResult = null
## The drawn tree from [method GSMapBspMesh.build_node]; collision bodies sit under each model's node.
var visual: Node3D
var glass: Array[GSMapGlass] = []
## Drives the ambient from the bake; null until [method light_with] finds a lightmapped world.
var lit: GSMapLitWorld = null
## The drawn stand-in of each prop_door_rotating.
var doors: Array[Node3D] = []
## The drawn props parented to a mover (the panels of a door), each under its mover's model node. Built when the world
## draws and builds its props, or with the option [code]followers[/code] (a game that draws the props elsewhere and gave
## [GSMapDrawnWorld] the same option). None on a headless server.
var followers: Array[Node3D] = []
## Bodies that stop one team (spawn-room doors, team walls), for a game that gives [code]layers.barrier_2[/code] / [code]barrier_3[/code].
var barriers: Array[StaticBody3D] = []
var sounds: Node3D
var map_id := ""
## The world model is the caller's: not drawn, no collision, so only brush entities are built.
var movers_only := false
## True after a build with option [code]defer_draw[/code] until [method draw_deferred] or [method draw_deferred_async]
## adds the meshes: the logic, collision, volumes and model nodes are all there, only the [MeshInstance3D]s are not.
var draw_pending := false

## The deferred draw is done: the meshes hang under their model nodes (a culler can attach now).
signal deferred_drawn

## What a deferred draw needs: the caller's material_for, or the surfaces to make one.
var _deferred_mat_for := Callable()
var _deferred_surfaces: GSMapSurfaces = null
## A deferred draw is under way ([member draw_pending] stays true until its meshes are in).
var _drawing := false
var _team_layers: Dictionary[int, int] = {}
var _barrier_poses: Dictionary[int, Transform3D] = {}
var _follower_rows: Array[Dictionary] = []
var _shut_poses := {}  # model -> where it stands shut, for [member followers]

var _slice: GSFrameSlice = null
var ladder_fn := Callable()
var swim_fn := Callable()
## The game's effect callable, called after the world has started or stopped a sound stand-in.
var effect_fn := Callable()

var _boxes_dirty := false
## When true, [method step] opens every touch door (a mover with `touch`, Source's "touch opens") a body in
## [param bodies] walks into. Off by default: without it such a door never opens for anyone, so a game that plays
## Source maps sets it. [member touch_interval_steps]: steps between two touches of one body.
var touch_doors := false
var touch_interval_steps := 64
var _touch_doors := _TouchDoors.new()
var _steps := 0


## Builds the world of the mesh at [param prefix] (the [code].json]/[code].bin[/code] pair) or from an
## already loaded [GSMapBspMesh]. [param hooks]: [code]damage_fn, move_fn, event_fn, effect_fn, actor_fn,
## propdata_fn, player_fn, send_fn, ladder_fn, swim_fn, material_for[/code] (callables).
static func build(source: Variant, hooks: Dictionary = {}, options: Dictionary = {}) -> GSResult:
	var m: GSMapBspMesh
	if source is GSMapBspMesh:
		m = source
	else:
		var loaded := GSMapBspMesh.load_prefix(str(source))
		if not loaded.ok:
			return loaded.wrap("building a map world")
		m = loaded.value
	var doc_res := _find_document(m, options)
	if not doc_res.ok:
		return doc_res.wrap("building a map world")
	var w := GSMapWorld.new()
	w.mesh = m
	w.map_id = str(options.get("map_id", m.manifest.get("name", "")))
	w.movers_only = bool(options.get("movers_only", false))
	w.name = "World_" + w.map_id.validate_node_name()
	var res := w._assemble(doc_res.value, hooks, options)
	if not res.ok:
		w.free()
		return res.wrap("building a map world")
	if not w.draw_pending:
		w.build_followers()
	return GSResult.success(w)


## [method build] that pauses on [param slice] while the meshes and collision are built, for a map change behind a loading cover. The world is the same; only the frames it takes differ.
## Reports [constant GSLoadProgress.MAP] steps on a slice with no stage (see [GSMapLoadSteps]).
static func build_async(source: Variant, hooks: Dictionary, options: Dictionary, slice: GSFrameSlice) -> GSResult:
	var m: GSMapBspMesh
	if source is GSMapBspMesh:
		m = source
	else:
		var loaded := GSMapBspMesh.load_prefix(str(source))
		if not loaded.ok:
			return loaded.wrap("building a map world")
		m = loaded.value
	var doc_res := _find_document(m, options)
	if not doc_res.ok:
		return doc_res.wrap("building a map world")
	var w := GSMapWorld.new()
	w.mesh = m
	w.map_id = str(options.get("map_id", m.manifest.get("name", "")))
	w.movers_only = bool(options.get("movers_only", false))
	w.name = "World_" + w.map_id.validate_node_name()
	w._slice = slice
	var claimed := GSMapLoadSteps.claim(slice)
	var res: GSResult = await w._assemble_async(doc_res.value, hooks, options)
	if res.ok and not w.draw_pending:
		await build_followers_async(w, slice)
	GSMapLoadSteps.release(slice, claimed)
	if not res.ok:
		w.free()
		return res.wrap("building a map world")
	return GSResult.success(w)


## Advances the logic one tick, then steps the volumes with [param bodies] (host only: a client's
## clock is set by [method apply_state] and it runs no volumes).
func step(bodies: Array = []) -> void:
	_steps += 1
	if touch_doors and io.authoritative:
		_touch_doors.step(io, bodies, _steps, touch_interval_steps)
	io.advance(1)
	if io.authoritative:
		volumes.step(bodies)
	if _boxes_dirty:
		_boxes_dirty = false
		_push_boxes()


## Adds the meshes a [code]defer_draw[/code] build left out, in one frame: the world then matches a build that drew.
func draw_deferred() -> void:
	if not draw_pending or _drawing:
		return
	_drawing = true
	var mat_for: Callable = _deferred_mat_for if _deferred_mat_for.is_valid() else _deferred_surfaces.world_material_for(mesh, mesh.source_path.get_base_dir())
	for c: Node3D in _Hung.build_model_index(visual).values():
		var model := _drawn_model(c)
		if model >= 0:
			_draw_model(c as Node3D, model, mesh.build_meshes(model, mat_for))
	build_followers()
	_finish_deferred_draw()


## [method draw_deferred] pausing on [param slice] between materials, batches of surfaces and models; reports
## [constant GSLoadProgress.MAP] steps on a slice with no stage. Static, so a world freed meanwhile only ends it:
## false then, true once the meshes are in.
static func draw_deferred_async(world: GSMapWorld, slice: GSFrameSlice) -> bool:
	if not is_instance_valid(world) or not world.draw_pending or world._drawing:
		return is_instance_valid(world)
	world._drawing = true
	var m := world.mesh
	var mat_for := world._deferred_mat_for
	var surfaces := world._deferred_surfaces
	var claimed := GSMapLoadSteps.claim(slice)
	if not mat_for.is_valid(): mat_for = await surfaces.world_material_for_async(m, m.source_path.get_base_dir(), slice.budget_ms)
	var done := is_instance_valid(world)
	var parents: Array[Node3D]
	if done:
		parents.assign(_Hung.build_model_index(world.visual).values())
	for i: int in parents.size():
		var held: Variant = parents[i]  # a Variant: a typed var cannot hold a node freed meanwhile
		if not done or not is_instance_valid(held):
			continue
		var model := world._drawn_model(held as Node)
		if model < 0:
			continue
		var built: Array[Dictionary] = await m.build_meshes_async(model, mat_for, slice)
		done = is_instance_valid(world)
		if not done or not is_instance_valid(held):
			continue
		world._draw_model(held as Node3D, model, built)
		if slice.due():
			await slice.pause()
			done = is_instance_valid(world)
	done = done and await build_followers_async(world, slice)
	GSMapLoadSteps.release(slice, claimed)
	if done:
		world._finish_deferred_draw()
	return done


## Draws the props that ride a mover ([member followers]), once per world; [method build] and [method draw_deferred] call it.
func build_followers() -> void:
	if not _follower_rows.is_empty():
		followers = _Followers.hang(visual, _follower_rows, mesh.prop_stand_ins(_follower_rows), mesh.mover_models(), _shut_poses)


## [method build_followers] pausing on [param slice]; false when the world was freed meanwhile.
static func build_followers_async(world: GSMapWorld, slice: GSFrameSlice) -> bool:
	var rows := world._follower_rows
	if rows.is_empty():
		return true
	var built: Array[Dictionary] = await world.mesh.prop_stand_ins_async(slice, rows)
	if is_instance_valid(world):
		world.followers = _Followers.hang(world.visual, rows, built, world.mesh.mover_models(), world._shut_poses)
		return true
	for b: Dictionary in built:
		if b["node"] != null:
			(b["node"] as Node3D).free()
	return false


## The model number a child of [member visual] draws, or -1 (glass, or the world model under movers_only).
func _drawn_model(c: Node) -> int:
	if not c.has_meta(&"model") or c is GSMapGlass:
		return -1
	var model := int(c.get_meta(&"model"))
	return -1 if movers_only and model == GSMapBspMesh.WORLD else model


func _draw_model(parent: Node3D, model: int, built: Array[Dictionary]) -> void:
	mesh.attach_model_meshes(parent, model, built)
	if parent.has_meta(&"physbox_body"):
		var rb: Variant = parent.get_meta(&"physbox_body")
		if rb is RigidBody3D and is_instance_valid(rb):
			_ride_body(parent, rb as RigidBody3D)


## What the entities set on meshes before there were any (a toggle brush's alpha), set again.
func _finish_deferred_draw() -> void:
	_deferred_surfaces = null
	_drawing = false
	draw_pending = false
	for e: GSMapEntity in io.entities:
		if e is GSMapToggleBrush and e.node != null:
			var t := e as GSMapToggleBrush
			t._view_changed("alpha", t.alpha)
	deferred_drawn.emit()


## Lights the actors from the author's bake: the ambient at the camera drives [param environment] ([GSMapLitWorld]), and [param lamps] (the lights the bake already holds) are freed. Returns null for a world without a lightmap. Call once the game's environment exists.
func light_with(environment: Environment, lamps: Array = [], sun: DirectionalLight3D = null) -> GSMapLitWorld:
	lit = GSMapLitWorld.attach(self, mesh, environment, lamps, true, visual)
	if lit != null:
		lit.sun = sun
	return lit


## A bullet along [param from] to [param to] against the map's own breakables, buttons and doors: the first
## body on the ray (on [param mask]) that belongs to one takes [param amount] through [method GSMapIO.hurt].
## Returns the entity index it hurt, or -1.
func shoot(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, amount: float, by: Variant = null,
		mask: int = 0xFFFFFFFF, limit: float = -1.0) -> int:
	if not io.authoritative or space == null or amount <= 0.0:
		return -1
	var query := PhysicsRayQueryParameters3D.create(from, to, mask)
	var hit := space.intersect_ray(query)
	if hit.is_empty() or (limit >= 0.0 and from.distance_to(hit["position"] as Vector3) > limit + 0.01):
		return -1
	var node: Node = hit["collider"] as Node
	var model := -1
	while node != null and node != self:
		if node is GSMapGlass:
			model = (node as GSMapGlass).model
			break
		if node.has_meta(&"model"):
			model = int(node.get_meta(&"model"))
			break
		node = node.get_parent()
	if model <= 0:
		return -1
	for e: GSMapEntity in io.entities:
		if (e is GSMapBreakable or e is GSMapMoverNode) and e.key("model") == "*%d" % model:
			io.hurt(e.index, amount, hit["position"] as Vector3, by)
			return e.index
	return -1


## Lets a joining peer in: it gets the whole state now and every change after (host only).
func add_peer(peer: Variant) -> void:
	if sync != null:
		sync.add_peer(peer)


func remove_peer(peer: Variant) -> void:
	if sync != null:
		sync.remove_peer(peer)


## A client takes one [code]io_state[/code] or [code]io_snapshot[/code] message from the host.
func apply_state(msg: Dictionary) -> GSResult:
	return GSMapStateSync.new().apply(io, msg)


## The boxes of every active ladder brush, for GameSpice Player Controller's ladder mode.
func ladder_boxes() -> Array[AABB]:
	return volumes.ladder_boxes()


func water_boxes() -> Array[AABB]:
	return volumes.water_boxes()


## The map's start points: every [code]info_player_*[/code] as [code]{classname, targetname, origin (metres), yaw (degrees, source axes), enabled (false when the map starts it disabled)}[/code].
func spawn_points() -> Array:
	var out: Array = []
	for e: GSMapEntity in io.entities:
		if e.classname.begins_with("info_player"):
			var ang := e.key("angles").split(" ")
			out.append({"classname": e.classname, "targetname": e.targetname, "origin": e.origin(io), "enabled": e.enabled,
					"yaw": ang[1].to_float() if ang.size() > 1 else 0.0})
	return out


func describe() -> Dictionary:
	return {"map": map_id, "mesh": mesh.describe(), "io": io.describe(), "volumes": volumes.describe(),
			"glass": glass.size(), "bodies": find_children("*", "CollisionObject3D", true, false).size(),
			"config": config.applied() if config != null else {}}


func _exit_tree() -> void:
	if config != null:
		config.restore()


static func _find_document(m: GSMapBspMesh, options: Dictionary) -> GSResult:
	if options.get("doc") is Dictionary:
		return GSResult.success(options["doc"])
	var paths: Array[String] = []
	if options.has("doc_path"):
		paths.append(str(options["doc_path"]))
	if not m.source_path.is_empty():
		paths.append(m.source_path + ".doc.json")
	var sha := str(m.manifest.get("source", {}).get("sha256", ""))
	if not sha.is_empty():
		var root := str(options.get("store", OS.get_environment("GSBSP_STORE")))
		if root.is_empty():
			root = OS.get_environment("HOME").path_join("mapsrc/store")
		paths.append(root.path_join(sha).path_join("doc.json"))
	for p in paths:
		if not FileAccess.file_exists(p):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if parsed is Dictionary:
			return GSResult.success(parsed)
		return GSResult.fail(GSError.CODE_PARSE, "source document is not a JSON object", p)
	return GSResult.fail(GSError.CODE_IO, "no source document for the map's logic",
			"tried: " + ", ".join(paths))


func _assemble(doc: Dictionary, hooks: Dictionary, options: Dictionary) -> GSResult:
	var head := _assemble_head(doc, hooks, options)
	if not head.ok:
		return head
	var c: Dictionary = head.value
	visual = mesh.build_node(c["mat_for"], c["draw"], movers_only)
	var layers := _assemble_mid(c["ents"], options)
	if bool(options.get("collision", true)):
		_build_collision(c["ents"], layers)
	return _assemble_tail(c["ents"], hooks, options, layers)


func _assemble_async(doc: Dictionary, hooks: Dictionary, options: Dictionary) -> GSResult:
	if bool(options.get("draw", DisplayServer.get_name() != "headless")):
		await GSMapStore.ensure_tier(mesh.licence(), options.get("cloud", GSRegistry.get_service(&"gs_cloud_client")))
	var head := _assemble_head(doc, hooks, options)
	if not head.ok:
		return head
	var c: Dictionary = head.value
	visual = await mesh.build_node_async(c["mat_for"], c["draw"], movers_only, _slice)
	var layers := _assemble_mid(c["ents"], options)
	if bool(options.get("collision", true)):
		await _build_collision_async(c["ents"], layers)
	return _assemble_tail(c["ents"], hooks, options, layers)


func _assemble_head(doc: Dictionary, hooks: Dictionary, options: Dictionary) -> GSResult:
	var units: Dictionary = mesh.manifest.get("units", {})
	io = GSMapIO.new()
	io.rate = int(options.get("rate", 60))
	io.rng_seed = int(options.get("seed", 0))
	io.authoritative = bool(options.get("authoritative", true))
	io.unit_scale = float(units.get("metres_per_unit", io.unit_scale))
	io.command_allow = PackedStringArray(options.get("command_allow", PackedStringArray()))
	for h: String in HOOKS:
		if hooks.get(h) is Callable:
			io.set(h, hooks[h])
	effect_fn = hooks.get("effect_fn", Callable()) if hooks.get("effect_fn") is Callable else Callable()
	io.effect_fn = _effect
	ladder_fn = hooks.get("ladder_fn", Callable()) if hooks.get("ladder_fn") is Callable else Callable()
	swim_fn = hooks.get("swim_fn", Callable()) if hooks.get("swim_fn") is Callable else Callable()
	var cat := io.load_catalogue()
	if not cat.ok:
		GSLog.warn(CHANNEL, "no class catalogue, coverage cannot tell typos from engine inputs", {"error": cat.error})
	var loaded := io.load_document(doc)
	if not loaded.ok:
		return loaded
	var ents := GSMapEntities.from_manifest(mesh.manifest)
	var draw := bool(options.get("draw", DisplayServer.get_name() != "headless"))
	var mat_for: Callable = hooks.get("material_for", Callable()) if hooks.get("material_for") is Callable else Callable()
	var surfaces: GSMapSurfaces = null
	if draw and not mat_for.is_valid():
		surfaces = options.get("surfaces") if options.get("surfaces") is GSMapSurfaces else GSMapSurfaces.new()
		if not options.get("surfaces") is GSMapSurfaces:
			GSMapTextureTier.apply_current(surfaces)
		surfaces.use_lightmap = bool(options.get("lightmap", true))
	if draw:
		GSMapStore.attach_tier(mesh.licence(), options.get("cloud", GSRegistry.get_service(&"gs_cloud_client")), surfaces, mesh)
	# A deferred draw builds the model nodes bare; the materials and meshes come with draw_deferred(_async).
	if draw and bool(options.get("defer_draw", false)):
		_deferred_mat_for = mat_for
		_deferred_surfaces = surfaces
		draw_pending = true
		return GSResult.success({"ents": ents, "draw": false, "mat_for": Callable()})
	if surfaces != null:
		mat_for = surfaces.world_material_for(mesh, mesh.source_path.get_base_dir())
	return GSResult.success({"ents": ents, "draw": draw, "mat_for": mat_for})


func _assemble_mid(ents: GSMapEntities, options: Dictionary) -> Dictionary:
	add_child(visual)
	var layers: Dictionary = options.get("layers", {})
	if bool(options.get("environment", true)):
		var env := mesh.build_environment()
		if env != null:
			add_child(env)
			var we := env.find_children("*", "WorldEnvironment", true, false)
			var suns := env.find_children("*", "DirectionalLight3D", true, false)
			if not we.is_empty():
				light_with((we[0] as WorldEnvironment).environment, [], suns[0] as DirectionalLight3D if not suns.is_empty() else null)
	if options.has("phys_props"):
		mesh.skip_props(options["phys_props"])
	mesh.followers_carried = bool(options.get("followers", options.get("props", true)))
	if mesh.followers_carried and bool(options.get("draw", DisplayServer.get_name() != "headless")):
		_follower_rows.assign(mesh.follower_rows())
		_shut_poses = _Followers.shut_poses(visual, _follower_rows, mesh.mover_models())
	_team_layers = _Barriers.layers_of(layers)
	if not _team_layers.is_empty():
		_barrier_poses = _Barriers.rest_poses(visual, mesh.manifest.get("barriers", []), ents)
	if bool(options.get("props", true)):
		add_child(mesh.build_props())
	if bool(options.get("sounds", true)):
		sounds = mesh.build_sounds()
		add_child(sounds)
	# A game whose own collision holds the panes gives them to [method bind_panes] instead.
	if bool(options.get("glass", true)):
		glass = mesh.build_breakables(visual, int(layers.get("glass", 1)), io.authoritative)
	return layers


func _assemble_tail(ents: GSMapEntities, hooks: Dictionary, options: Dictionary, layers: Dictionary) -> GSResult:
	_Hung.hang(visual, _Hung.carried(io, not glass.is_empty()), glass)
	io.bind_movers(ents.movers)
	io.bind_breakables(mesh.breakables())
	io.attach_sounds(mesh.sounds_data().get("ambient", []))
	volumes = GSMapVolumes.build(ents, io, mesh.manifest.get("destinations", {}))
	io.bind_world(visual)
	_build_targets(bool(options.get("draw", DisplayServer.get_name() != "headless")))
	_build_doors(ents, hooks, layers)
	if not _team_layers.is_empty():
		barriers = _Barriers.build(visual, mesh.manifest.get("barriers", []), ents, io, _team_layers, _barrier_poses)
	io.state_changed.connect(_on_state)
	if io.authoritative:
		if hooks.get("send_fn") is Callable:
			sync = GSMapStateSync.new()
			sync.attach_host(io, hooks["send_fn"])
		_apply_config(options.get("config", {}))
		io.start()
	_push_boxes()
	GSLog.info(CHANNEL, "map world built", {"map": map_id, "entities": io.entities.size(),
			"volumes": volumes.nodes.size(), "glass": glass.size()})
	return GSResult.success(self)


## The bomb targets, point entities the use key must find.
func _build_targets(draw: bool) -> void:
	for e: GSMapEntity in io.entities:
		if e is GSMapBombTarget:
			var n := (e as GSMapBombTarget).build_node(io, GSMapUse.use_layer, draw)
			visual.add_child(n)
			e.bind_node(n)


## Hands [param panes] the game built itself (option [code]glass[/code] false) to the map's breakables: a hit on one is a
## hit on its entity, which knows what only a trigger may break, fires OnBreak, and mends the pane on a round restart.
## Returns how many found theirs.
func bind_panes(panes: Array[GSMapGlass]) -> int:
	var by_model := {}
	for e: GSMapEntity in io.entities:
		if e is GSMapBreakable and e.key("model").begins_with("*"):
			by_model[int(e.key("model").substr(1))] = e
	var n := 0
	for pane in panes:
		var owner_of := by_model.get(pane.model) as GSMapBreakable
		if owner_of == null:
			continue
		owner_of.glass = pane
		pane.authoritative = false
		if io.authoritative:
			pane.hurt_fn = func(amount: float, at: Vector3, by: Variant) -> bool:
				return io.hurt(owner_of.index, amount, at, by)
		if owner_of.broken:
			pane.apply_broken()
		elif not owner_of.alive:
			pane.remove()
		glass.append(pane)
		n += 1
	return n


## A drawn panel and body for each prop_door_rotating (no brush model); [code]door_fn(mover, yaw) -> Node3D[/code]
## in the hooks replaces the stand-in with the game's own model.
func _build_doors(ents: GSMapEntities, hooks: Dictionary, layers: Dictionary) -> void:
	for m: GSMapMover in ents.movers:
		if m.model >= 0 or m.classname.to_lower() != "prop_door_rotating":
			continue
		var e: GSMapEntity = io.entity_of(m.entity)
		if not e is GSMapMoverNode:
			continue
		var ang := e.key("angles").split_floats(" ", false)
		var yaw := float(ang[1]) if ang.size() > 1 else 0.0
		var entity_yaw := yaw
		if not is_nan(m.panel_yaw):
			yaw = m.panel_yaw
		var door: Node3D = null
		if hooks.get("door_fn") is Callable:
			door = _hung_model((hooks["door_fn"] as Callable).call(m, entity_yaw), m, entity_yaw)
		if door == null:
			door = GSMapDoorStandIn.build(m, yaw, GSMapDoorStandIn.SIZE, int(layers.get("solid", 1)))
		visual.add_child(door)
		var width := m.panel_width if not is_nan(m.panel_yaw) and m.panel_width > 0.1 else GSMapDoorStandIn.SIZE.x
		var half := Vector3(GSMapDoorStandIn.SIZE.z, GSMapDoorStandIn.SIZE.y, width) * 0.5
		var yaw_basis := Basis(Vector3.UP, deg_to_rad(yaw))
		(e as GSMapMoverNode).set_hit_box(Transform3D(yaw_basis, m.origin + yaw_basis * Vector3(0.0, half.y, -half.z)), half)
		e.bind_node(door)
		e.tick_view(io)
		doors.append(door)


## A game's model is built with its origin where the model's is (mid-panel on a door hung off an authored
## hinge) and the entity's yaw, but [GSMapMoverNode] swings the node about its own origin, which must be the
## hinge. So it goes under a pivot on the hinge, [member GSMapMover.panel_offset] along the panel.
func _hung_model(model: Node3D, m: GSMapMover, entity_yaw: float) -> Node3D:
	if model == null or is_nan(m.panel_yaw) or m.panel_offset <= 0.0:
		return model
	var pivot := Node3D.new()
	pivot.name = model.name if model.name != &"" else &"Door"
	pivot.position = m.origin
	pivot.rotation.y = deg_to_rad(m.panel_yaw)
	model.position = Vector3(0.0, 0.0, -m.panel_offset)
	model.rotation = Vector3(0.0, deg_to_rad(entity_yaw - m.panel_yaw), 0.0)
	pivot.add_child(model)
	return pivot


func _apply_config(opts: Dictionary) -> void:
	if opts.is_empty():
		return
	config = GSMapConfig.new()
	config.game = str(opts.get("game", ""))
	config.config_dir = str(opts.get("config_dir", ""))
	config.defaults = (mesh.manifest.get("settings", {}) as Dictionary).duplicate()
	config.defaults.merge(opts.get("defaults", {}), true)
	var allow: Variant = opts.get("allow", {})
	if allow is Dictionary:
		for k: String in allow:
			config.allow(k, allow[k])
	else:
		config.allow_all(PackedStringArray(allow))
	config.get_fn = opts.get("get_fn", Callable())
	config.set_fn = opts.get("set_fn", Callable())
	if config.get_fn.is_valid() and config.set_fn.is_valid():
		config_result = config.apply(map_id)


## Hulls as bodies under each model's node: one per kind, so a game gives clip and glass their own layers.
func _collision_context() -> Dictionary:
	var broken := {}
	for g in glass:
		broken[g.model] = true
	var by_model := {}
	for c in visual.get_children():
		if c.has_meta(&"model"):
			by_model[int(c.get_meta(&"model"))] = c
	var physboxes := {}
	for e: GSMapEntity in io.entities:
		if e is GSMapPhysbox and e.key("model").begins_with("*"):
			physboxes[int(e.key("model").substr(1))] = e
	var toggles := {}
	if movers_only:
		for e2: GSMapEntity in io.entities:
			if e2 is GSMapToggleBrush and e2.key("model").begins_with("*"):
				toggles[int(e2.key("model").substr(1))] = true
	return {"broken": broken, "by_model": by_model, "physboxes": physboxes, "toggles": toggles, "carried": _Hung.carried(io, not glass.is_empty())}


## The (model, kind) pairs that get a body, in build order.
func _collision_units(ents: GSMapEntities, ctx: Dictionary) -> Array:
	var units := []
	for model in mesh.models():
		if ctx["broken"].has(model) or not ctx["by_model"].has(model):
			continue
		var mv := ents.mover_for_model(model)
		if mv != null and not mv.solid:
			continue
		# A toggled brush keeps its bodies under movers_only: the io flips their layers, and a game that
		# releases the legacy hull for it finds the col_* body by name.
		if movers_only and (model == GSMapBspMesh.WORLD or (mv == null and not ctx["toggles"].has(model) and not ctx["carried"].has(model))):
			continue
		for kind in ["solid", "clip", "glass", "fence"]:
			units.append([model, kind, model != GSMapBspMesh.WORLD and (mv != null or ctx["carried"].has(model))])
	return units


func _build_collision(ents: GSMapEntities, layers: Dictionary) -> void:
	var ctx := _collision_context()
	for u: Array in _collision_units(ents, ctx):
		_collide(ctx, u[0], u[1], u[2], layers)


func _build_collision_async(ents: GSMapEntities, layers: Dictionary) -> void:
	var ctx := _collision_context()
	var units := _collision_units(ents, ctx)
	var done := 0
	for u: Array in units:
		_collide(ctx, u[0], u[1], u[2], layers)
		done += 1
		if _slice.due():
			_slice.step(done, units.size())
			await _slice.pause()


## One body of [param kind] hulls for [param model] under its drawn parent.
func _collide(ctx: Dictionary, model: int, kind: String, moving: bool, layers: Dictionary) -> void:
	var parent: Node3D = ctx["by_model"][model]
	var physboxes: Dictionary = ctx["physboxes"]
	var shapes := mesh.hull_shapes(model, PackedStringArray([kind]))
	var concave: Array[ConcavePolygonShape3D] = []
	if kind == "solid":
		concave = mesh.concave_shapes(model)
	if shapes.is_empty() and concave.is_empty():
		return
	# A box parented to a mover is no loose body: it goes where the mover does.
	var phys: GSMapPhysbox = physboxes.get(model) if kind == "solid" and not ctx["carried"].has(model) else null
	var body: PhysicsBody3D
	if phys != null:
		body = RigidBody3D.new()
		concave = []
		if shapes.is_empty():
			return
	elif moving:
		body = _build_mover_body(model)
		# The io moves the parent. A synced body copies each physics step's pose back onto itself, which offsets
		# it from the parent by however far the parent moved since: a collider that drifts with frame timing.
		(body as AnimatableBody3D).sync_to_physics = false
	else:
		body = StaticBody3D.new()
	body.name = "col_" + kind
	body.collision_layer = int(layers.get(kind, 1))
	body.collision_mask = body.collision_layer if phys != null else 0
	body.set_meta(&"hull_kind", kind)
	# A fence stops a body but is a see-through surface to a shot: a game that sets layers["fence"] to a layer
	# its shots skip gets bullets through it, and gs_material lets a penetration table price the ones that stop.
	if kind == "fence" or kind == "glass":
		body.set_meta(&"gs_material", kind)
	# The world model's static hulls (thousands on a big map) go on bodies of GSMapShapeChunks.per_body_default, so
	# freeing the map is not quadratic in its hull count. A brush entity's body stays whole: the io flips its layers.
	var chunks: GSMapShapeChunks = null
	if body is StaticBody3D and model == GSMapBspMesh.WORLD:
		chunks = GSMapShapeChunks.new(body as StaticBody3D)
	for h: Dictionary in shapes:
		var cs := CollisionShape3D.new()
		cs.shape = h["shape"]
		_Footing.from_shape(cs)
		if chunks != null:
			chunks.add(cs)
		else:
			body.add_child(cs)
	for s in concave:
		var cs2 := CollisionShape3D.new()
		cs2.shape = s
		_Footing.from_shape(cs2)
		if chunks != null:
			chunks.add(cs2)
		else:
			body.add_child(cs2)
	parent.add_child(body)
	if phys != null:
		_make_physbox(phys, body as RigidBody3D, parent)


## A mover's body: one that passes hits on where the map listens for them.
func _build_mover_body(model: int) -> AnimatableBody3D:
	for e: GSMapEntity in io.entities:
		if e is GSMapMoverNode and e.key("model") == "*%d" % model:
			if (e as GSMapMoverNode).hears_shots():
				var ears := GSMapShotBody.new()
				ears.io = io
				ears.index = e.index
				return ears
			break
	return AnimatableBody3D.new()


## The drawn meshes of a func_physbox ride its rigid body; its mass follows the hulls' size.
func _make_physbox(phys: GSMapPhysbox, rb: RigidBody3D, model_node: Node3D) -> void:
	var volume := 0.0
	for c in rb.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is ConvexPolygonShape3D:
			var box := AABB()
			var pts := ((c as CollisionShape3D).shape as ConvexPolygonShape3D).points
			for i in pts.size():
				box = box.expand(pts[i]) if i > 0 else AABB(pts[i], Vector3.ZERO)
			volume += box.get_volume() * 0.6
	rb.mass = clampf(volume * 150.0, 1.0, 2000.0)
	model_node.set_meta(&"physbox_body", rb)
	_ride_body(model_node, rb)
	phys.bind_body(rb, io.authoritative)


static func _ride_body(model_node: Node3D, rb: RigidBody3D) -> void:
	for c in model_node.get_children():
		if c is MeshInstance3D:
			c.reparent(rb, false)


func _on_state(e: GSMapEntity, key: String, _value: Variant, _tick: int) -> void:
	if key == "enabled" or key == "alive":
		_boxes_dirty = true


func _push_boxes() -> void:
	if ladder_fn.is_valid():
		ladder_fn.call(volumes.ladder_boxes())
	if swim_fn.is_valid():
		swim_fn.call(volumes.water_boxes())


## Plays and stops the sound stand-ins itself, then tells the game's own callable.
func _effect(kind: String, e: GSMapEntity, on: bool) -> void:
	if kind == "sound" and sounds != null:
		var tn := e.targetname
		var nm := (tn if not tn.is_empty() else "amb_%d" % e.index).validate_node_name()
		var node := sounds.get_node_or_null(nm)
		# Not in the tree yet (a spawn output during the build): play() errors; autoplay starts it on entry.
		if (node is AudioStreamPlayer3D or node is AudioStreamPlayer) and node.is_inside_tree():
			node.call("play" if on else "stop")
	if effect_fn.is_valid():
		effect_fn.call(kind, e, on)
