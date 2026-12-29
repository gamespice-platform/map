class_name GSMapVolumeNode
extends RefCounted

## One trigger, hurt, push, teleport, gravity, water or ladder volume of a map, joined to the
## [GSMapEntity] that carries its outputs. [method step] finds who is inside and tells the entity
## (and, for push, teleport and gravity, the game) about entries, exits and bodies that stay.

const NativeClass := preload("../core/gs_map_native.gd")
const TRIGGER_KINDS := ["multiple", "once", "teleport", "push", "hurt", "gravity", "soundscape"]
## Body kind to the trigger spawnflag that admits it (clients, NPCs, pushables, physics objects).
const KIND_FLAG := {"player": 1, "npc": 2, "pushable": 4, "physics": 8}

var volume: GSMapVolume
var entity: GSMapEntity = null
var inside: Dictionary = {}
## Parent follow: the movers the volume hangs from (nearest first) for the parent name in [member _parent_of],
## and their pose when it was attached (identity for the map's own parent, the pose then for a SetParent).
var _parent_of := "\u0001"
var _chain: Array[GSMapMoverNode] = []
var _attach := Transform3D.IDENTITY
## The parent's motion this step: brush frame to world, and back. Identity when nothing carries the volume.
var _frame := Transform3D.IDENTITY
var _inv := Transform3D.IDENTITY
## Who is inside this step, cleared per step instead of a literal per step.
var _now_in: Dictionary[Variant, Dictionary] = {}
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


## One step, from [code]GSSimMapVolumes[/code]: [param who] are the bodies touching a brush, as indices into
## [param bodies], dictionaries [code]{id, body, position (feet), height, kind, name, class}[/code]. The volume's filter
## says who of them counts; the entity is told who came in, left and stayed.
func step(io: GSMapIO, bodies: Array, who: PackedInt32Array) -> void:  # perf-lint: allow untyped_array the list GSMapVolumes.step is handed, passed on
	var now_in := _now_in
	now_in.clear()
	if active():
		for i in who:
			if _admits(io, bodies[i]):
				now_in[bodies[i]["id"]] = bodies[i]
	elif entity != null and not entity.alive: # Switched off, those inside leave; killed, nobody is told.
		inside.clear()
	for id: Variant in now_in:
		if not inside.has(id):
			inside[id] = now_in[id]
			_enter(io, now_in[id])
	if inside.size() > now_in.size() or not _all_in(now_in):
		for id: Variant in inside.keys():
			if not now_in.has(id):
				var gone: Dictionary = inside[id]
				inside.erase(id)
				_leave(io, gone)
	for id: Variant in now_in:
		if not inside.has(id):
			continue    # an output the entry fired disabled the volume
		inside[id] = now_in[id]
		_stay(io, now_in[id])


## The box around the brushes, for [code]GSSimMapVolumes[/code]; it holds every brush when [member _culls] is 1.
func cull_box() -> AABB:
	if _culls < 0:
		_culls = 1 if volume.culls_columns() else 0
	return volume.column_box()


## True when every body in [param now_in] is already in [member inside] (then with equal sizes nobody left).
func _all_in(now_in: Dictionary[Variant, Dictionary]) -> bool:
	for id: Variant in now_in:
		if not inside.has(id):
			return false
	return true


## Whether a body touches a brush now, by gs-sim's own test, for a check of one body: a tick asks it for all of them.
# native-twin: GSSimMapVolumes.touches
func _touches(info: Dictionary) -> bool:
	return _one != null and _one.touches(self, info)


## A volume parented to a door, lift, train or spinner goes where it goes, as in the engine: the brushes stay in
## their own frame and each body is looked at from it. The chain is walked through parents that do not move
## themselves (a func_brush on a train) and composed nearest first. Found again only when the parent name changes.
func _follow(io: GSMapIO) -> void:
	var pname := entity.parentname if entity != null else str(volume.record.get("parentname", ""))
	if pname != _parent_of:
		_parent_of = pname
		_chain = _movers_above(io, pname)
		_attach = Transform3D.IDENTITY
		var original := str(volume.record.get("parentname", entity.record.get("parentname", "") if entity != null else ""))
		if pname.to_lower() != original.to_lower():
			_attach = _pose(io)    # SetParent: the volume keeps where it is now and moves from here
	if _chain.is_empty():
		_frame = Transform3D.IDENTITY
		_inv = _frame
		return
	_frame = _pose(io) * _attach.affine_inverse()
	_inv = _frame.affine_inverse()


func _pose(io: GSMapIO) -> Transform3D:
	var t := Transform3D.IDENTITY
	for m in _chain:
		if m.alive:
			t = m.pose_delta(io.now, io.rate) * t
	return t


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


func _admits(io: GSMapIO, info: Dictionary) -> bool:
	if not TRIGGER_KINDS.has(volume.kind):
		return true
	var flags := volume.spawnflags & 15
	if flags != 0 and (flags & int(KIND_FLAG.get(str(info.get("kind", "player")), 1))) == 0:
		return false
	if volume.kind == "hurt" and not info.has("team") and _team_filtered(io):
		return false
	return _filter_passes(io, info)


## True when this volume's filter answers by team: a body with no team (free for all) is then never hurt by it,
## so nobody is killed in a spawn that only one team may hurt.
func _team_filtered(io: GSMapIO) -> bool:
	if volume.filter.is_empty():
		return false
	var found := io.find(volume.filter)
	return not found.is_empty() and found[0] is GSMapFilter and (found[0] as GSMapFilter).team_based(io)


## A filter entity named by [code]filtername[/code]: filter_activator_name, filter_activator_class and
## filter_activator_team and filter_activator_tfteam (the body's "team", Source's 2 and 3) are understood (and [code]negated[/code]); another class admits everyone and is counted.
func _filter_passes(io: GSMapIO, info: Dictionary) -> bool:
	if volume.filter.is_empty():
		return true
	var found := io.find(volume.filter)
	if found.is_empty():
		return true
	return _entity_passes(io, found[0], info, 0)


## One filter entity against a body: [method GSMapFilter.entity_passes] (activator name, class and team, damage type,
## filter_multi). Another class admits everyone and is counted.
func _entity_passes(io: GSMapIO, f: GSMapEntity, info: Dictionary, depth: int) -> bool:
	return GSMapFilter.entity_passes(io, f, info, depth)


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


func _stay(io: GSMapIO, info: Dictionary) -> void:
	if entity != null:
		entity.body_inside(io, info)
	if volume.kind == "push":
		var v := volume.push_velocity() if not entity is GSMapPush else (entity as GSMapPush).velocity()
		v = _frame.basis * v    # a parent that turned the volume turned its push
		if v != Vector3.ZERO:
			io.move_body(info.get("body"), v)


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
