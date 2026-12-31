class_name GSMapVolumeNode
extends RefCounted

## One trigger, hurt, push, teleport, gravity, water or ladder volume of a map, joined to the
## [GSMapEntity] that carries its outputs. [code]GSSimMapVolumes[/code] finds who is inside, by the volume's own
## filter, and calls this for an entry and an exit; bodies that stay, and what pushes them, never reach the script.

const NativeClass := preload("../core/gs_map_native.gd")

var volume: GSMapVolume
var entity: GSMapEntity = null
var inside: Dictionary = {}
## Parent follow: the movers the volume hangs from (nearest first) for the parent name in [member _parent_of],
## and their pose when it was attached (identity for the map's own parent, the pose then for a SetParent).
var _parent_of := "\u0001"
var _chain: Array[GSMapMoverNode] = []
var _attach := Transform3D.IDENTITY
## World to brush frame, by the parent's motion this step. Identity when nothing carries the volume.
var _inv := Transform3D.IDENTITY
## Whether [method GSMapVolume.culls_columns] holds (-1 until asked: the brushes do not change after load).
var _culls := -1
## gs-sim's class for [method _touches], made with the first volume.
static var _one: Object = null

func _init(v: GSMapVolume, e: GSMapEntity) -> void:
	volume = v
	entity = e
	if _one == null:
		_one = NativeClass.make(&"GSSimMapVolumes", &"touches", 239)
	if e is GSMapPush:
		(e as GSMapPush).direction = v.direction
		(e as GSMapPush).speed = v.speed


## Whether the volume does anything now: its entity is alive and enabled.
func active() -> bool:
	if entity != null:
		return entity.alive and entity.enabled
	return not volume.disabled


## The box around the brushes, for [code]GSSimMapVolumes[/code]; it holds every brush when [member _culls] is 1.
func cull_box() -> AABB:
	if _culls < 0:
		_culls = 1 if volume.culls_columns() else 0
	return volume.column_box()


## Whether a body touches a brush now, by gs-sim's own test, for a check of one body: a tick asks it for all of them.
# native-twin: GSSimMapVolumes.touches
func _touches(info: Dictionary) -> bool:
	return _one != null and _one.touches(self, info)


## The movers a volume hangs from, nearest first, through parents that do not move themselves (a func_brush on a
## train). gs-sim asks again only when the parent name changes.
static func _movers_above(io: GSMapIO, pname: String) -> Array[GSMapMoverNode]:
	var out: Array[GSMapMoverNode] = []
	var seen := {}
	var name := pname.strip_edges().split(",", false, 1)[0] if not pname.strip_edges().is_empty() else ""
	while not name.is_empty() and not seen.has(name.to_lower()):
		seen[name.to_lower()] = true
		var found := io.find(name)
		if found.is_empty():
			break
		var p: GSMapEntity = found[0]
		if p is GSMapMoverNode:
			out.append(p)
		name = p.parentname.split(",", false, 1)[0] if not p.parentname.is_empty() else ""
	return out


func _enter(io: GSMapIO, info: Dictionary) -> void:
	io._clock.volume_edge(io, self, info, true)


func _leave(io: GSMapIO, info: Dictionary) -> void:
	io._clock.volume_edge(io, self, info, false)


## trigger_teleport as the engine runs it: the destination is the entity's live [code]target[/code] (SetRemoteDestination and AddOutput re-aim it), looked up by name ignoring case. Without a landmark the body lands on the destination facing its yaw (spawnflag 32 keeps the body's yaw);
## with a landmark it keeps its offset from the landmark and its own yaw, unless UseLandmarkAngles snaps it to the destination's. Velocity is kept either way.
## A body reports its own yaw (degrees) as [code]yaw[/code] in [param info]; one that does not gets the destination's.
func _teleport(io: GSMapIO, info: Dictionary) -> void:
	io._clock.teleport(io, self, info)
