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
	if entity != null:
		entity.body_enter(io, info)
	match volume.kind:
		"teleport":
			_teleport(io, info)
		"gravity":
			io.event("gravity", {"body": info.get("body"), "scale": float(volume.record.get("gravity", 1.0)), "inside": true})


func _leave(io: GSMapIO, info: Dictionary) -> void:
	if entity != null:
		entity.body_leave(io, info)
	if volume.kind == "gravity" and not (entity != null and entity.flag("persist")):
		io.event("gravity", {"body": info.get("body"), "scale": 1.0, "inside": false})


## trigger_teleport as the engine runs it: the destination is the entity's live [code]target[/code] (SetRemoteDestination and AddOutput re-aim it), looked up by name ignoring case. Without a landmark the body lands on the destination facing its yaw (spawnflag 32 keeps the body's yaw);
## with a landmark it keeps its offset from the landmark and its own yaw, unless UseLandmarkAngles snaps it to the destination's. Velocity is kept either way.
## A body reports its own yaw (degrees) as [code]yaw[/code] in [param info]; one that does not gets the destination's.
func _teleport(io: GSMapIO, info: Dictionary) -> void:
	var dest_name := volume.target
	if entity != null:
		var live := entity.key("target")
		# A converter retarget (retargeted_from) stands while the key still holds what the author wrote.
		if not live.is_empty() and live != str(volume.record.get("retargeted_from", "")):
			dest_name = live
	var dest := _destination(io, dest_name)
	if dest.is_empty():
		io.unresolved["teleport:" + dest_name] = int(io.unresolved.get("teleport:" + dest_name, 0)) + 1
		return
	var at: Array = dest["at"]
	var pos := Vector3(at[0], at[1], at[2])
	var yaw := float(dest.get("yaw", 0.0))
	var landmark := entity.key("landmark") if entity != null else ""
	if landmark.is_empty():
		landmark = str(volume.record.get("landmark", ""))
	var lm := _destination(io, landmark) if not landmark.is_empty() else {}
	var own_yaw: Variant = info.get("yaw")
	if not lm.is_empty():
		var la: Array = lm["at"]
		pos += (info["position"] as Vector3) - Vector3(la[0], la[1], la[2])
		var snap := entity.flag("uselandmarkangles") if entity != null else bool(volume.record.get("landmark_angles", false))
		if not snap and own_yaw != null:
			yaw = float(own_yaw)
	elif (volume.spawnflags & 32) != 0 and own_yaw != null:
		yaw = float(own_yaw)
	io.move_body(info.get("body"), Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), pos))
	io.event("teleport", {"body": info.get("body"), "to": dest_name, "position": pos})


## A destination by name as the engine finds it: exact first, then ignoring case.
static func _destination(io: GSMapIO, name: String) -> Dictionary:
	var d: Variant = io.destinations.get(name)
	if d is Dictionary:
		return d
	var lo := name.to_lower()
	for k: Variant in io.destinations:
		if str(k).to_lower() == lo and io.destinations[k] is Dictionary:
			return io.destinations[k]
	return {}
