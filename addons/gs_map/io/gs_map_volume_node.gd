class_name GSMapVolumeNode
extends RefCounted

## One trigger, hurt, push, teleport, gravity, water or ladder volume of a map, joined to the
## [GSMapEntity] that carries its outputs. [method step] finds who is inside and tells the entity
## (and, for push, teleport and gravity, the game) about entries, exits and bodies that stay.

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
## [method GSMapVolume.column_box] corners, cached with [member _culls].
var _lo := Vector3.ZERO
var _hi := Vector3.ZERO


func _init(v: GSMapVolume, e: GSMapEntity) -> void:
	volume = v
	entity = e
	if e is GSMapPush:
		(e as GSMapPush).direction = v.direction
		(e as GSMapPush).speed = v.speed


## Whether the volume does anything now: its entity is alive and enabled.
func active() -> bool:
	if entity != null:
		return entity.alive and entity.enabled
	return not volume.disabled


## One step: [param bodies] are dictionaries [code]{id, body, position (feet), height, kind, name, class}[/code].
## [param feet] and [param heights] are the same bodies as columns, packed once by [GSMapVolumes] for every volume;
## left empty each body's dictionary is read instead.
func step(io: GSMapIO, bodies: Array, feet := PackedVector3Array(), heights := PackedFloat32Array(),
		near := PackedInt32Array(), narrowed := false) -> void:
	if not active():
		inside.clear()
		return
	_follow(io)
	var now_in := _now_in
	now_in.clear()
	var turned := not _frame.basis.is_equal_approx(Basis.IDENTITY)
	if _culls < 0:
		_cache_box()
	# A body whose column lies outside the volume's box touches none of it: most volumes of a map are far from most
	# bodies, and the exact test below costs a call per brush plane. A turned volume (hung from a spinner or a door)
	# boxes the column as its own frame sees it, the same segment [method _touches] then tests.
	var culls := _culls == 1
	var n := bodies.size()
	var packed := feet.size() == n and heights.size() == n
	var lo := _lo
	var hi := _hi
	var origin := _frame.origin
	# [param near] (with [param narrowed]) is the native answer to the cull below: the bodies whose columns touch the
	# box. It holds for a volume that hangs from nothing; one on a mover looks at every body from its own frame.
	var picked := narrowed and culls and packed and _chain.is_empty()
	for k in (near.size() if picked else n):
		var i := near[k] if picked else k
		var info: Variant = bodies[i]
		if culls and not picked:
			var at: Vector3 = feet[i] if packed else info["position"]
			var h: float = heights[i] if packed else float(info.get("height", 1.8))
			if not turned:
				at -= origin
				if at.x < lo.x or at.x > hi.x or at.z < lo.z or at.z > hi.z or at.y > hi.y or at.y + h < lo.y:
					continue
			else:
				var a := _inv * (at - Vector3(0.0, GSMapVolume.COLUMN_SLACK, 0.0))
				var b := a + _inv.basis * Vector3(0.0, h + GSMapVolume.COLUMN_SLACK, 0.0)
				if minf(a.x, b.x) > hi.x or maxf(a.x, b.x) < lo.x or minf(a.y, b.y) > hi.y or maxf(a.y, b.y) < lo.y \
						or minf(a.z, b.z) > hi.z or maxf(a.z, b.z) < lo.z:
					continue
		if _admits(io, info) and _touches(info):
			now_in[info["id"]] = info
	if now_in.is_empty() and inside.is_empty():
		return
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


## True when this step would do nothing for bodies whose columns all lie in [param lo]..[param hi] (feet to head):
## nobody is inside, the volume hangs from nothing and its parent did not change, and its box misses that span.
## [GSMapVolumes] then skips the call; the answer is the one [method step] would reach after its cull.
func idle_outside(lo: Vector3, hi: Vector3) -> bool:
	if awake():
		return false
	return _hi.x < lo.x or _lo.x > hi.x or _hi.z < lo.z or _lo.z > hi.z or _hi.y < lo.y or _lo.y > hi.y


## True when [method step] must run even with no body's column in the box: somebody is inside, the volume hangs from
## a mover, its parent changed, or its brushes have no box to cull by.
func awake() -> bool:
	return _culls != 1 or not inside.is_empty() or not _chain.is_empty() \
			or (entity != null and entity.parentname != _parent_of)


## The box [method step] culls columns by, for a native set of every volume's.
func cull_box() -> AABB:
	if _culls < 0:
		_cache_box()
	return volume.column_box()


func _cache_box() -> void:
	_culls = 1 if volume.culls_columns() else 0
	var box := volume.column_box()
	_lo = box.position
	_hi = box.end


## True when every body in [param now_in] is already in [member inside] (then with equal sizes nobody left).
func _all_in(now_in: Dictionary[Variant, Dictionary]) -> bool:
	for id: Variant in now_in:
		if not inside.has(id):
			return false
	return true


func _touches(info: Dictionary) -> bool:
	if _frame == Transform3D.IDENTITY:
		return volume.touches_column(info["position"], float(info.get("height", 1.8)))
	var feet := (info["position"] as Vector3) - Vector3(0.0, GSMapVolume.COLUMN_SLACK, 0.0)
	var span := Vector3(0.0, float(info.get("height", 1.8)) + GSMapVolume.COLUMN_SLACK, 0.0)
	return volume.touches_segment(_inv * feet, _inv.basis * span)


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
