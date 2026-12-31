class_name GSMapVolumes
extends RefCounted

## Every volume of a converted map, stepped from the game's tick: [code]GSMapVolumes.build(entities, io)[/code], then [code]vols.step(bodies)[/code] each tick after [code]io.advance(1)[/code].
## Ladders and water are boxes for the controller ([method ladder_boxes], [method water_boxes]), not areas, so a client replaying prediction gets the server's answer.
## Everything else reaches the game through [GSMapIO]'s callables: [member GSMapIO.damage_fn], [member GSMapIO.move_fn], [member GSMapIO.event_fn].

## gs-sim's tick of the volumes and soundscapes: it calls a node only when somebody touches it or is inside.
const NATIVE_CLASS := &"GSSimMapVolumes"

var io: GSMapIO
var nodes: Array[GSMapVolumeNode] = []
## Seconds between hits from a burning fire, and its default radius (source units).
var fire_period := 0.5
var fire_radius_units := 64.0

var _mover_nodes: Array[GSMapMoverNode] = []
var _movers_checked := false
## gs-sim's push of the bodies in the movers' way: it calls a mover only for a body it cannot move.
var _mover_push := GSSimMapMovers.new()
var _scapes: Array[GSMapSoundscape] = []
var _heard: Dictionary = {}
var _native := GSSimMapVolumes.new()
## How many nodes [member _native] holds; it is given them again when that changes.
var _given := -1
## One node per volume of [param entities], each joined to its entity in [param io] by index.
static func build(entities: GSMapEntities, io: GSMapIO, destinations: Dictionary = {}) -> GSMapVolumes:
	var vols := GSMapVolumes.new()
	vols.io = io
	if not destinations.is_empty():
		io.destinations = destinations
	for v: GSMapVolume in entities.volumes:
		vols.nodes.append(GSMapVolumeNode.new(v, io.entity_of(v.entity) if v.entity >= 0 else null))
	return vols


## Runs one step for [param bodies], dictionaries [code]{id, body, position (feet), height, kind, name, class}[/code],
## then the area damage explosions and fires queued.
func step(bodies: Array) -> void:
	_native.step(self, bodies)


## The boxes of every active ladder brush, for [code]GSFpsLadderMode.volumes[/code].
func ladder_boxes() -> Array[AABB]:
	return _boxes("ladder")


## The boxes of every active water brush (slime too), for [code]GSFpsSwimMode.volumes[/code].
func water_boxes() -> Array[AABB]:
	return _boxes("water")


func _boxes(kind: String) -> Array[AABB]:
	return _native.active_boxes(self, kind)


func describe() -> Dictionary:
	var counts := {}
	for n in nodes:
		counts[n.volume.kind] = int(counts.get(n.volume.kind, 0)) + 1
	return {"volumes": nodes.size(), "kinds": counts}
