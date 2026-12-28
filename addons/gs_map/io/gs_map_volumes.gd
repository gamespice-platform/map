class_name GSMapVolumes
extends RefCounted

## Every volume of a converted map, stepped from the game's tick: [code]GSMapVolumes.build(entities, io)[/code], then [code]vols.step(bodies)[/code] each tick after [code]io.advance(1)[/code].
## Ladders and water are boxes for the controller ([method ladder_boxes], [method water_boxes]), not areas, so a client replaying prediction gets the server's answer.
## Everything else reaches the game through [GSMapIO]'s callables: [member GSMapIO.damage_fn], [member GSMapIO.move_fn], [member GSMapIO.event_fn].

## gs-sim's tick of the volumes and soundscapes: it calls a node only when somebody touches it or is inside.
const NATIVE_CLASS := &"GSSimMapVolumes"
const NativeClass := preload("../core/gs_map_native.gd")

var io: GSMapIO
var nodes: Array[GSMapVolumeNode] = []
## Seconds between hits from a burning fire, and its default radius (source units).
var fire_period := 0.5
var fire_radius_units := 64.0

var _mover_nodes: Array[GSMapMoverNode] = []
var _movers_checked := false
## gs-sim's push of the bodies in the movers' way: it calls a mover only for a body it cannot move.
var _mover_push: Object = NativeClass.make(&"GSSimMapMovers", &"push", 210)
## The step's bodies as columns (feet, height, radius), written by gs-sim for every mover.
var _feet := PackedVector3Array()
var _heights := PackedFloat32Array()
var _radii := PackedFloat32Array()
var _scapes: Array[GSMapSoundscape] = []
var _heard: Dictionary = {}
## [method _scapes_wired] and the [member GSMapEntity.state_rev] it was found at.
var _wired := false
var _wired_rev := -1
var _native: Object = NativeClass.make(NATIVE_CLASS, &"hurt", 250)
## How many nodes [member _native] holds; it is given them again when that changes.
var _given := -1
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
	if _native == null:
		return
	if _given != nodes.size():
		_native_ready()
	_native.touch(self, bodies, GSMapEntity)
	_native.hurt(self, bodies, GSMapEffect)
	# A host that plays no ambience has neither, and the soundscapes are not looked at.
	if io.event_fn.is_valid() or _scapes_wired():
		_native.hear(self, bodies, GSMapEntity)
	_movers(bodies)
	io.settle()


func _native_ready() -> void:
	_given = nodes.size()
	_scapes.clear()
	for e: GSMapEntity in io.entities:
		if e is GSMapSoundscape:
			_scapes.append(e)
	_native.set_nodes(nodes)
	_native.set_scapes(_scapes)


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
# native-twin: GSSimMapMovers.push
func _movers(bodies: Array) -> void:
	if not _movers_checked:
		_bind_movers()
	if _mover_push != null and not _mover_nodes.is_empty():
		_mover_push.push(io, bodies, _feet, _heights, _radii)


func _bind_movers() -> void:
	_movers_checked = true
	for e: GSMapEntity in io.entities:
		if e is GSMapMoverNode:
			_mover_nodes.append(e)
	if _mover_push != null:
		_mover_push.set_movers(_mover_nodes, GSMapEntity, GSMapMoverNode)


## The body of [param info] hears another soundscape, [param best], or none; gs-sim calls it on a change.
# hot-script: rules what a change of soundscape fires, once per change
func _hear(info: Dictionary, best: GSMapSoundscape) -> void:  # perf-lint: allow untyped_array positions of one soundscape, once per change
	_heard[info["id"]] = best
	if best != null:
		best.fire(io, "OnPlay", info.get("body"))
	io.event("soundscape", {  # perf-lint: allow alloc once per change of soundscape
			"body": info.get("body"), "name": best.resolved_name(io) if best != null else "",
			"entity": best, "positions": best.positions(io) if best != null else []})


## True when a soundscape's OnPlay is linked to anything (map logic runs on it even with no listener).
func _scapes_wired() -> bool:
	if _wired_rev != GSMapEntity.state_rev:
		_wired_rev = GSMapEntity.state_rev
		_wired = _scapes.any(func(s: GSMapSoundscape) -> bool:  # perf-lint: allow lambda only when an entity changed
			return s.links.any(func(link: Dictionary) -> bool: return link["output"] == "onplay"))
	return _wired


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
