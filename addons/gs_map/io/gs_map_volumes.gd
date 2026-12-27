class_name GSMapVolumes
extends RefCounted

## Every volume of a converted map, stepped from the game's tick: [code]GSMapVolumes.build(entities, io)[/code], then [code]vols.step(bodies)[/code] each tick after [code]io.advance(1)[/code].
## Ladders and water are boxes for the controller ([method ladder_boxes], [method water_boxes]), not areas, so a client replaying prediction gets the server's answer.
## Everything else reaches the game through [GSMapIO]'s callables: [member GSMapIO.damage_fn], [member GSMapIO.move_fn], [member GSMapIO.event_fn].

## Preloaded so a checkout whose class cache predates the file still parses.
const _MoverSet := preload("gs_map_mover_set.gd")

## Off: every volume is asked in turn, as without gs-sim's [code]GSSimVolumes[/code].
static var native := true

var io: GSMapIO
var nodes: Array[GSMapVolumeNode] = []
## Seconds between hits from a burning fire, and its default radius (source units).
var fire_period := 0.5
var fire_radius_units := 64.0

var _mover_nodes: Array[GSMapMoverNode] = []
var _movers_checked := false
var _mover_set := _MoverSet.new()
## The step's bodies as columns (feet, height, radius), packed once for every mover.
var _feet := PackedVector3Array()
var _heights := PackedFloat32Array()
var _radii := PackedFloat32Array()
var _scapes: Array[GSMapSoundscape] = []
var _scapes_checked := false
var _heard: Dictionary = {}
## A step's live soundscapes and their origins and reach (metres), reused every step.
var _live_scapes: Array[GSMapSoundscape] = []
var _scape_at := PackedVector3Array()
var _scape_reach := PackedFloat64Array()
## Indices into [member _live_scapes]: asked by every body, and by ground cell for the rest.
var _scape_always := PackedInt32Array()
var _scape_grid: Dictionary[Vector2i, PackedInt32Array] = {}
var _scape_near := PackedInt32Array()
## The live scapes somebody was put inside, which the native call leaves out ([member _scape_open]) and script asks.
var _scape_listened := PackedInt32Array()
var _scape_open := PackedFloat64Array()
## [code]GSSimCovering[/code], or null; asked for once.
var _covering: Object = null
var _covering_asked := false
## The map's env_fire entities, gathered again when the entity count changes (a template spawned more).
var _fire_list: Array[GSMapEntity] = []
var _fires_seen := -1
## [code]GSSimVolumes[/code] holding every node's box ([member _boxed] nodes of them), or null; asked for once.
var _native: Object = null
var _native_asked := false
var _columns := false    ## The native set names the bodies of each touched box.
var _boxed := -1
## The ladder and water brushes' boxes by kind, and the node count they were gathered at.
var _box_kinds: Dictionary[String, BoxKind] = {}
var _box_kinds_of := -1


## One node per volume of [param entities], each joined to its entity in [param io] by index.
static func build(entities: GSMapEntities, io: GSMapIO, destinations: Dictionary = {}) -> GSMapVolumes:
	var vols := GSMapVolumes.new()
	vols.io = io
	if not destinations.is_empty():
		io.destinations = destinations
	for v: GSMapVolume in entities.volumes:
		vols.nodes.append(GSMapVolumeNode.new(v, io.entity_of(v.entity) if v.entity >= 0 else null))
	return vols


## Runs one step for [param bodies] (see [method GSMapVolumeNode.step]), then the area damage
## explosions and fires queued.
func step(bodies: Array) -> void:
	var count := bodies.size()
	_feet.resize(count)
	_heights.resize(count)
	var k := 0
	for info: Dictionary in bodies:
		_feet[k] = info["position"]
		_heights[k] = float(info.get("height", 1.8))
		k += 1
	if native and _native_ready():
		_step_touched(bodies)
	else:
		_step_all(bodies)
	_fires(bodies)
	_blasts(bodies)
	_soundscapes(bodies)
	_movers(bodies)
	io.settle()


## The nodes some body's column touches, found in one native call, and the ones that must run anyway
## ([method GSMapVolumeNode.awake]), in map order. The same nodes act as in [method _step_all].
func _step_touched(bodies: Array) -> void:  # perf-lint: allow untyped_array the list step() is handed, passed on
	# With touched_columns the same call also says which bodies touch each box: [box, count, body indices...].
	var near: PackedInt32Array = _native.touched_columns(_feet, _heights) if _columns else _native.touched(_feet, _heights)
	var at := 0
	var last := near.size()
	for i in nodes.size():
		var hit := at < last and near[at] == i
		var columns := PackedInt32Array()
		if hit:
			if _columns:
				var end := at + 2 + near[at + 1]
				columns = near.slice(at + 2, end)  # perf-lint: allow alloc only for a box some body touches
				at = end
			else:
				at += 1
		if hit or nodes[i].awake():
			nodes[i].step(io, bodies, _feet, _heights, columns, _columns)


func _step_all(bodies: Array) -> void:  # perf-lint: allow untyped_array the list step() is handed, passed on
	# Every body's column (feet to head) in one box: a volume that hangs from nothing, holds nobody and misses this
	# box would find nobody, so its call is skipped (most volumes of a course are far from where the racers are).
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for i in _feet.size():
		var f := _feet[i]
		lo = lo.min(f)
		hi = hi.max(f + Vector3(0.0, _heights[i], 0.0))
	for n in nodes:
		if n.idle_outside(lo, hi):
			continue
		n.step(io, bodies, _feet, _heights)


## True once the native set holds the box of every node (built again when the node count changes).
func _native_ready() -> bool:
	if not _native_asked:
		_native_asked = true
		if ClassDB.class_exists(&"GSSimVolumes"):
			var made: Object = ClassDB.instantiate(&"GSSimVolumes")
			if made != null and made.has_method(&"touched"):  # perf-lint: allow dynamic_call once a map, an older library lacks it
				_native = made
				_columns = made.has_method(&"touched_columns")  # perf-lint: allow dynamic_call once a map, an older library lacks it
	if _native == null:
		return false
	if _boxed != nodes.size():
		_boxed = nodes.size()
		_native.clear()
		for n in nodes:
			_native.add_box(n.cull_box())
	return true


## The boxes of every active ladder brush, for [code]GSFpsLadderMode.volumes[/code].
func ladder_boxes() -> Array[AABB]:
	return _boxes("ladder")


## The boxes of every active water brush (slime too), for [code]GSFpsSwimMode.volumes[/code].
func water_boxes() -> Array[AABB]:
	return _boxes("water")


func _boxes(kind: String) -> Array[AABB]:
	if _box_kinds_of != nodes.size():
		_box_kinds_of = nodes.size()
		_box_kinds.clear()
	if not _box_kinds.has(kind):
		_box_kinds[kind] = BoxKind.new(kind, nodes)
	return _box_kinds[kind].current()


## Bodies in the way of a moving door, lift or spinner are pushed, then hurt and turned back.
func _movers(bodies: Array) -> void:
	if not _movers_checked:
		_movers_checked = true
		for e: GSMapEntity in io.entities:
			if e is GSMapMoverNode:
				_mover_nodes.append(e)
	if _mover_nodes.is_empty():
		return
	_radii.resize(bodies.size())
	var i := 0
	for info: Dictionary in bodies:
		_radii[i] = float(info.get("radius", 0.4))
		i += 1
	if _mover_set.take(_mover_nodes):
		_mover_set.push(io, bodies, _feet, _heights, _radii)
		return
	for m: GSMapMoverNode in _mover_nodes:
		m.push_bodies(io, bodies, _feet, _heights, _radii)


## The nearest enabled soundscape that covers each player; an event when it changes. Skipped while nothing would
## hear it: no [member GSMapIO.event_fn] and no soundscape wired to OnPlay (a host that plays no ambience).
func _soundscapes(bodies: Array) -> void:
	if _scapes_checked and _scapes.is_empty():
		return
	if not _scapes_checked:
		_scapes_checked = true
		for e: GSMapEntity in io.entities:
			if e is GSMapSoundscape:
				_scapes.append(e)
		if _scapes.is_empty():
			return
	if not io.event_fn.is_valid() and not _scapes_wired():
		return
	_gather_scapes()
	var nearest := PackedInt32Array()
	var cell := 1.0
	if native and _covering_ready():
		nearest = _covering.nearest(_feet, _scape_at, _scape_open)
	else:
		cell = _index_scapes()
	var i := -1
	for info: Dictionary in bodies:
		i += 1
		if str(info.get("kind", "player")) != "player":
			continue
		var id: Variant = info["id"]
		if nearest.is_empty():
			_near_cells(_feet[i], cell)
		else:
			_scape_near.resize(0)
			_scape_near.append_array(_scape_listened)
			if nearest[i] >= 0:
				_scape_near.append(nearest[i])
		var best := _nearest_scape(_feet[i], id)
		var prev: Variant = _heard.get(id)
		if best == prev:
			continue
		_heard[id] = best
		if best != null:
			best.fire(io, "OnPlay", info.get("body"))
		io.event("soundscape", {"body": info.get("body"), "name": best.resolved_name(io) if best != null else "",
				"entity": best, "positions": best.positions(io) if best != null else []})


func _covering_ready() -> bool:
	if not _covering_asked:
		_covering_asked = true
		if ClassDB.class_exists(&"GSSimCovering"):
			_covering = ClassDB.instantiate(&"GSSimCovering")
	return _covering != null


## Reads the soundscapes that could cover anybody this step, each origin and reach once, not per body.
func _gather_scapes() -> void:
	_live_scapes.clear()
	_scape_at.resize(0)
	_scape_reach.resize(0)
	_scape_open.resize(0)
	_scape_listened.resize(0)
	for s: GSMapSoundscape in _scapes:
		if not s.alive or not s.enabled or (s.triggerable and not s._heard and s.listeners.is_empty()):
			continue
		_live_scapes.append(s)
		_scape_at.append(s.origin(io))
		var reach := INF if s.radius < 0.0 else s.radius * io.unit_scale
		_scape_reach.append(reach)
		if s.listeners.is_empty():
			_scape_open.append(reach)
		else:
			_scape_open.append(-1.0)
			_scape_listened.append(_live_scapes.size() - 1)


## Buckets the live soundscapes on the ground by the longest finite reach, so a body asks only the scapes of its own
## and the eight cells around it; a whole-map scape, and one somebody was put inside, is asked by every body.
## Returns the cell size.
func _index_scapes() -> float:
	var cell := 1.0
	for r in _scape_reach:
		if r != INF:
			cell = maxf(cell, r)
	_scape_always.resize(0)
	_scape_grid.clear()
	for j in _live_scapes.size():
		if _scape_reach[j] == INF or not _live_scapes[j].listeners.is_empty():
			_scape_always.append(j)
			continue
		var c := Vector2i(floori(_scape_at[j].x / cell), floori(_scape_at[j].z / cell))
		if not _scape_grid.has(c):
			_scape_grid[c] = PackedInt32Array()
		var cell_list: PackedInt32Array = _scape_grid[c]
		cell_list.append(j)
		_scape_grid[c] = cell_list
	return cell


## Fills [member _scape_near] with the scapes that may cover a body at [param at].
func _near_cells(at: Vector3, cell: float) -> void:
	_scape_near.resize(0)
	_scape_near.append_array(_scape_always)
	var cx := floori(at.x / cell)
	var cz := floori(at.z / cell)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var c := Vector2i(cx + dx, cz + dz)
			if _scape_grid.has(c):
				_scape_near.append_array(_scape_grid[c])


## The nearest soundscape of [member _scape_near] covering a body at [param at] (one it listens to first), or null.
func _nearest_scape(at: Vector3, id: Variant) -> GSMapSoundscape:
	var best: GSMapSoundscape = null
	var best_d := INF
	var best_j := -1
	for j in _scape_near:
		var s := _live_scapes[j]
		var listening := not s.listeners.is_empty() and s.listeners.has(id)
		var d := at.distance_to(_scape_at[j])
		if not (s.triggerable and listening):
			if s.triggerable and not s._heard:
				continue
			if d > _scape_reach[j]:
				continue
		if listening:
			d = -1.0
		# The first of equals in map order wins, as when every scape was asked in turn.
		if d < best_d or (d == best_d and j < best_j):
			best_d = d
			best = s
			best_j = j
	return best


## True when a soundscape's OnPlay is linked to anything (map logic runs on it even with no listener).
func _scapes_wired() -> bool:
	for s: GSMapSoundscape in _scapes:
		for link: Dictionary in s.links:
			if link["output"] == "onplay":
				return true
	return false


func _blasts(bodies: Array) -> void:
	var queue := io.area_damage
	io.area_damage = []
	for b: Dictionary in queue:
		for info: Dictionary in bodies:
			var d := ((info["position"] as Vector3) + Vector3(0.0, 0.9, 0.0)).distance_to(b["origin"])
			var r: float = b["radius"]
			if d <= r:
				io.damage(info.get("body"), float(b["amount"]) * (1.0 - 0.5 * d / maxf(r, 0.001)), str(b["kind"]), b["source"])


func _fires(bodies: Array) -> void:
	if io.now % maxi(1, io.ticks_for(fire_period)) != 0:
		return
	if _fires_seen != io.entities.size():
		_fires_seen = io.entities.size()
		_fire_list.clear()
		for e: GSMapEntity in io.entities:
			if e is GSMapEffect and e.classname.to_lower() == "env_fire":
				_fire_list.append(e)
	for e: GSMapEntity in _fire_list:
		if e.alive and e.enabled and e.key_float("damagescale", 1.0) > 0.0:
			var at := e.origin(io)
			var r := maxf(e.key_float("firesize", fire_radius_units), 1.0) * io.unit_scale
			for info: Dictionary in bodies:
				if ((info["position"] as Vector3) + Vector3(0.0, 0.9, 0.0)).distance_to(at) <= r:
					io.damage(info.get("body"), 10.0 * fire_period * e.key_float("damagescale", 1.0), "burn", e)


func describe() -> Dictionary:
	var counts := {}
	for n in nodes:
		counts[n.volume.kind] = int(counts.get(n.volume.kind, 0)) + 1
	return {"volumes": nodes.size(), "kinds": counts}


## The volumes of one kind and the boxes of the active ones, put together again only when one turns on or off.
class BoxKind:
	extends RefCounted

	var nodes: Array[GSMapVolumeNode] = []
	var on := PackedByteArray()
	var boxes: Array[AABB] = []

	func _init(kind: String, all: Array[GSMapVolumeNode]) -> void:
		for n in all:
			if n.volume.kind == kind:
				nodes.append(n)
		on.resize(nodes.size())

	## The active volumes' boxes. A change makes another array, so a caller may keep the one it was given.
	func current() -> Array[AABB]:
		var same := true
		for i in nodes.size():
			var now := int(nodes[i].active())
			if on[i] != now:
				on[i] = now
				same = false
		if not same:
			_gather()
		return boxes

	func _gather() -> void:
		var out: Array[AABB] = []  # perf-lint: allow alloc only when a volume turns on or off
		for i in nodes.size():
			if on[i] == 1:
				out.append_array(nodes[i].volume.brush_boxes())
		boxes = out
