class_name GSMapBombTarget
extends GSMapEntity

## dod_bomb_target: the bombing side sets a charge on it with the use key, the other side takes it off again, and when
## its fuse runs out it goes off: OnBombExploded, a blast around it, and the target is spent until the next round (or Enable).
## [GSMapUse] has the key held for `sv_bomb_plant_time` and `sv_bomb_defuse_time` seconds ([method hold], [method let_go]);
## a plain [method GSMapIO.use] does it at once. Nobody has to fetch the charge first.

## Seconds from the plant to the blast.
const FUSE := 20.0
const BLAST_RADIUS := 200.0
const BLAST_DAMAGE := 150.0
## The charge's box in Source units (long, deep, high), drawn and aimed at.
const BOX := Vector3(20.0, 20.0, 14.0)

## A charge is on it.
var armed := false
## It went off; nothing more happens here until the next round.
var spent := false
## Source team number of the side that set the charge.
var planted_by := 0
## Counts plants, so a fuse that was cut off is not heard.
var _fuse := 0
## Holds under way, by number: {user, team, still, activator, state, fuse}; and each user's number.
var _holds := {}
var _hold_of := {}
## Counts holds, so one let go of early is not heard when its time comes.
var _hold := 0


## Source team number that may set a charge here; 0 for either side.
# hot-script: rules a charge set or taken off by a key press
func bombing_team() -> int:
	return int(key_float("bombing_team"))


## Nothing is on it: [code]plant[/code]; a charge is: [code]defuse[/code]; switched off or spent: empty.
# hot-script: rules a charge set or taken off by a key press
func use_state() -> StringName:
	if not alive or not enabled or spent:
		return &""
	return &"defuse" if armed else &"plant"


## [method use_state] for one side; 0 is a body of no side, which may do either.
# hot-script: rules a charge set or taken off by a key press
func use_state_for(team: int) -> StringName:
	var st := use_state()
	if st == &"" or team == 0:
		return st
	if armed:
		return st if planted_by != team else &""
	return st if bombing_team() in [0, team] else &""


# hot-script: rules a charge set or taken off by a key press
func touched(io: RefCounted, activator: Variant, use: bool) -> bool:
	var team: int = io.user_team
	if not use or use_state_for(team) == &"":
		return false
	if armed:
		_set_armed(io, false)
		# The game's own name for it and the one Valve's maps were written with.
		fire(io, "OnBombDefused", activator)
		fire(io, "OnBombDisarmed", activator)
		io.event("bomb_defused", _data(io, activator))
		return true
	planted_by = team if team != 0 else bombing_team()
	_set_armed(io, true)
	_fuse += 1
	io.schedule_self(self, "__fuse", str(_fuse), FUSE)
	fire(io, "OnBombPlanted", activator)
	io.event("bomb_planted", _data(io, activator))
	return true


## [param user] of side [param team] starts holding the key: after [param seconds] the charge goes on or comes off, unless
## [method let_go] came first, the target changed under it, or [param still] ([code]() -> bool[/code]) says the user cannot go on.
# hot-script: rules a charge set or taken off by a key press
func hold(io: RefCounted, user: Variant, activator: Variant, team: int, seconds: float, still: Callable = Callable()) -> void:
	_hold += 1
	_hold_of[user] = _hold
	_holds[_hold] = {"user": user, "team": team, "still": still, "activator": activator, "state": use_state_for(team), "fuse": _fuse}
	io.schedule_self(self, "__held", str(_hold), seconds)


## [param user] let go of the key; true when a hold ended early by it.
# hot-script: rules a charge set or taken off by a key press
func let_go(user: Variant) -> bool:
	var _ended := _holds.erase(_hold_of.get(user, -1))
	return _hold_of.erase(user)


func holding(user: Variant) -> bool:
	return _hold_of.has(user)


# hot-script: rules a charge set or taken off by a key press
func _held(io: RefCounted, n: int) -> void:
	if not _holds.has(n):
		return
	var h: Dictionary = _holds[n]
	var _ended := let_go(h["user"])
	var still: Callable = h["still"]
	# A target planted, defused or blown meanwhile is another job than the one begun.
	if use_state_for(int(h["team"])) != h["state"] or _fuse != int(h["fuse"]) or (still.is_valid() and not still.call()):
		return
	io.user_team = int(h["team"])
	var _done := touched(io, h["activator"], true)
	io.user_team = 0


func _input(io: RefCounted, name: String, param: String, activator: Variant, _caller: Variant) -> bool:
	match name:
		"__held":
			_held(io, int(param))
		"__fuse":
			if armed and enabled and int(param) == _fuse:
				_explode(io, activator)
		"enable":
			_set_spent(io, false)
			set_enabled(io, true)
		"disable":
			_set_armed(io, false)
			set_enabled(io, false)
		_:
			return false
	return true


func _explode(io: RefCounted, activator: Variant) -> void:
	_set_armed(io, false)
	_set_spent(io, true)
	fire(io, "OnBombExploded", activator)
	io.event("bomb_exploded", _data(io, activator))
	io.effect("explosion", self, true)
	io.area_damage.append({"origin": origin(io), "radius": BLAST_RADIUS * io.unit_scale, "amount": BLAST_DAMAGE,
			"kind": "blast", "source": self, "activator": activator})


## The map entity of the control point its blast wins, -1 for none.
# hot-script: rules a charge set or taken off by a key press
func wins(io: RefCounted) -> int:
	var target := key("target_control_point")
	var found: Array = [] if target.is_empty() else io.find(target)
	return -1 if found.is_empty() else (found[0] as GSMapEntity).index


## What a game is told: the control point the blast wins (its map entity, -1 for none) and the seconds it adds to the round.
# hot-script: rules a charge set or taken off by a key press
func _data(io: RefCounted, activator: Variant) -> Dictionary:
	return {"entity": index, "name": targetname, "origin": origin(io), "team": planted_by, "point": wins(io),
			"add_seconds": key_float("add_timer_seconds"), "fuse": FUSE, "by": activator}


# hot-script: rules a charge set or taken off by a key press
func _set_armed(io: RefCounted, on: bool) -> void:
	if armed != on:
		armed = on
		io.report_state(self, "planted_by", planted_by)
		io.report_state(self, "armed", on)


func _set_spent(io: RefCounted, on: bool) -> void:
	if spent != on:
		spent = on
		io.report_state(self, "spent", on)


## The fuse's and the hold's numbers go on over a round restart, so no old one can match a new one.
func reset_keeps() -> PackedStringArray:
	return super.reset_keeps() + PackedStringArray(["_fuse", "_hold"])


func state() -> Dictionary:
	var s := super.state()
	s["planted_by"] = planted_by
	s["armed"] = armed
	s["spent"] = spent
	return s


func _apply(_io: RefCounted, key_: String, value: Variant, _tick: int) -> bool:
	match key_:
		"planted_by":
			planted_by = int(value)
		"armed":
			armed = bool(value)
		"spent":
			spent = bool(value)
		_:
			return false
	return true


func _view_changed(_key: String, _value: Variant) -> void:
	if node == null:
		return
	set_active(node, use_state() != &"")
	for c in node.get_children():
		if c is GeometryInstance3D:
			# A free target is a ghost of the charge that goes there.
			(c as GeometryInstance3D).transparency = 0.0 if armed else 0.65


## The charge's place in the world: a box only the use key's ray meets, drawn when [param draw]. Its owner adds it to the tree.
func build_node(io: RefCounted, layer: int, draw: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "bomb_%d" % index
	root.set_meta(&"map_entity", index)
	var turn := key("angles").split_floats(" ", false)
	root.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(turn[1]) if turn.size() > 1 else 0.0), origin(io))
	var size := Vector3(BOX.x, BOX.z, BOX.y) * float(io.unit_scale)
	var body := StaticBody3D.new()
	body.name = "col_use"
	body.collision_layer = layer
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	# A little larger than it looks: a charge half sunk in a wall must still be met by the ray.
	box.size = size * 1.6
	cs.shape = box
	body.add_child(cs)
	root.add_child(body)
	if draw:
		_draw_charge(root, size)
	return root


static func _draw_charge(root: Node3D, size: Vector3) -> void:
	var casing := StandardMaterial3D.new()
	casing.albedo_color = Color(0.36, 0.30, 0.17)
	casing.roughness = 0.85
	var strap := StandardMaterial3D.new()
	strap.albedo_color = Color(0.08, 0.08, 0.08)
	for i in 3:
		var block := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(size.x * 0.31, size.y, size.z)
		mesh.material = casing
		block.mesh = mesh
		block.position.x = (i - 1) * size.x * 0.33
		root.add_child(block)
	var band := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(size.x * 1.02, size.y * 0.16, size.z * 1.04)
	bm.material = strap
	band.mesh = bm
	root.add_child(band)
