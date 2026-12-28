class_name GSMapUse
extends RefCounted

## The press-E path for a converted map's buttons and doors: what the eye is looking at, whether it is in reach, and the press itself.
## A client calls [method aim] each frame for the prompt; the host calls [method press] when a player's use bit rises, so the map's own `OnPressed` and friends run server-side.
## Any other usable thing (a weapon on the floor) can implement [method GSMapUse.usable_info]'s shape and share the same prompt.

const CHANNEL := "map.use"
## Metres a usable body may sit behind a non-usable surface and still be pressed.
const SEE_THROUGH := 0.5

## Metres from the eye to the surface the player may press.
var reach := 2.2
## Seconds one player must wait before pressing the same thing again (a mashed key presses once).
var cooldown := 0.3
## Physics layers the look ray hits; players are not on the map's layer.
var mask := 1
## The layer of what only the use key meets (a bomb target), looked at besides [member mask]; a game that has it in use picks another before the map is built.
static var use_layer := 1 << 29
## Plays a press: [code](kind: StringName, entity: GSMapEntity, at: Vector3)[/code] with kind `press`, `locked` or `toggle`.
var effect_fn := Callable()
## Seconds an extra `button.ogg` click is audible when [member play_sounds] is on; the map's own sounds are the game's.
var play_sounds := true

## Metres above a mover's top face a body still rides it (0: no riding), and whether a moving mover pushes bodies (0 or 1).
var mover_ride := 0.15
var mover_push := 1.0
## Seconds the use key is held to set a charge and to take one off; 0: one press does it.
var plant_time := 2.0
var defuse_time := 3.0
## Asked when a hold is over whether its user may still finish: [code](user: Variant, entity: GSMapEntity) -> bool[/code]
## (alive, and near enough). Unset: yes.
var hold_fn := Callable()

var _world: GSMapWorld
var _by_model: Dictionary = {}
var _next_ok: Dictionary = {}
## User to the bomb target it holds the key on.
var _holding: Dictionary = {}

const _SPECS := [
	["sv_use_reach", "reach", "float:0.2:20", "Metres within which a button or door can be pressed with the use key"],
	["sv_use_cooldown", "cooldown", "float:0:30", "Seconds before the same player can press the same button again"],
	["sv_mover_ride", "mover_ride", "float:0:2", "Metres above a lift's or platform's top a player still rides it; 0 turns riding off"],
	["sv_mover_push", "mover_push", "float:0:1", "1: a closing door or lift pushes the players in its way; 0: they are left to it"],
	["sv_bomb_plant_time", "plant_time", "float:0:60", "Seconds the use key is held to plant a charge; 0 plants at one press"],
	["sv_bomb_defuse_time", "defuse_time", "float:0:60", "Seconds the use key is held to defuse a charge; 0 defuses at one press"],
]


func _init(world: GSMapWorld = null) -> void:
	_world = world


## Points this at another world (a game keeps one GSMapUse, and its cvars, across map changes).
func attach(world: GSMapWorld) -> void:
	_world = world
	_by_model.clear()
	_next_ok.clear()
	_holding.clear()
	_sync_io()


## The prompt a game draws: `{index, label, state, distance, in_range, entity}` for the usable thing the ray from [param from] along [param dir] hits first, or an empty dictionary.
## [param state] is `ready`, `pressed` (a button waiting to come out), `locked`, `plant` or `defuse`; [param team] is the looker's Source team, 0 for none.
func aim(space: PhysicsDirectSpaceState3D, from: Vector3, dir: Vector3, exclude: Array[RID] = [], team: int = 0) -> Dictionary:
	if _world == null or space == null or dir == Vector3.ZERO:
		return {}
	var q := PhysicsRayQueryParameters3D.create(from, from + dir.normalized() * (reach + 4.0), mask | use_layer)
	q.exclude = exclude
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return {}
	var e := _entity_of(hit["collider"] as Node)
	if e == null:
		# A game's static copy of the map's brushes can wrap a button's own body; look through it a hand's width.
		var through := PhysicsRayQueryParameters3D.create(from, from + dir.normalized() * (reach + 4.0), mask | use_layer)
		var skip: Array[RID] = exclude.duplicate()
		skip.append((hit["collider"] as CollisionObject3D).get_rid())
		through.exclude = skip
		var again := space.intersect_ray(through)
		if again.is_empty() or from.distance_to(again["position"] as Vector3) > from.distance_to(hit["position"] as Vector3) + SEE_THROUGH:
			return {}
		e = _entity_of(again["collider"] as Node)
		if e == null:
			return {}
		hit = again
	var state := e.use_state_for(team)
	if state == &"":
		return {}
	var d := from.distance_to(hit["position"] as Vector3)
	return {"index": e.index, "entity": e, "state": state, "distance": d, "in_range": d <= reach,
		"label": _label(e, state), "at": hit["position"]}


## Presses what the ray hits for [param user] (any key; the cooldown is per user and entity). Host only.
## Fails with CODE_INVALID (nothing usable, or out of reach), CODE_STATE (cooling down or already in).
func press(space: PhysicsDirectSpaceState3D, from: Vector3, dir: Vector3, user: Variant, activator: Variant = null,
		exclude: Array[RID] = [], team: int = 0) -> GSResult:
	if _world == null or not _world.io.authoritative:
		return GSResult.fail(GSError.CODE_INVALID, "a client runs no logic")
	var info := aim(space, from, dir, exclude, team)
	if info.is_empty():
		return GSResult.fail(GSError.CODE_INVALID, "nothing usable under the eye")
	if not in_reach(info):
		return GSResult.fail(GSError.CODE_INVALID, "out of reach")
	return press_entity(int(info["index"]), user, activator if activator != null else user, info["at"] as Vector3, team)


## [param team] is the presser's Source team, 0 for none.
## The same press for an entity already chosen (a bot that knows which button it wants, or a test).
func press_entity(index: int, user: Variant, activator: Variant = null, at: Vector3 = Vector3.ZERO, team: int = 0) -> GSResult:
	var io := _world.io
	var e := io.entity_of(index)
	var state := e.use_state_for(team) if e != null else &""
	if state == &"":
		return GSResult.fail(GSError.CODE_INVALID, "entity %d cannot be used" % index)
	var key := "%s:%d" % [str(user), index]
	if io.now < int(_next_ok.get(key, -1)):
		return GSResult.fail(GSError.CODE_STATE, "cooling down")
	if state == &"pressed":
		return GSResult.fail(GSError.CODE_STATE, "still in")
	_next_ok[key] = io.now + io.ticks_for(cooldown)
	var seconds := hold_time(state)
	if seconds > 0.0 and e is GSMapBombTarget:
		if (e as GSMapBombTarget).holding(user):
			return GSResult.fail(GSError.CODE_STATE, "at it already")
		_holding[user] = e
		(e as GSMapBombTarget).hold(io, user, activator if activator != null else user, team, seconds,
				hold_fn.bind(user, e) if hold_fn.is_valid() else Callable())
		return GSResult.success(e)
	io.user_team = team
	var res := io.use(index, activator if activator != null else user)
	io.user_team = 0
	GSLog.debug(CHANNEL, "use pressed", {"entity": index, "state": str(state), "ok": res.ok})
	if res.ok and effect_fn.is_valid():
		effect_fn.call(&"locked" if state == &"locked" else (&"toggle" if e is GSMapMoverNode and (e as GSMapMoverNode).mover.toggle else &"press"), e, at)
	return res


## [param user] let go of the use key (or died, or left): a charge half set or half taken off stays as it was.
func release(user: Variant) -> void:
	var e: GSMapBombTarget = _holding.get(user)
	if e != null:
		var _early := e.let_go(user)
		var _was := _holding.erase(user)


## Seconds the key is held for [param state]; 0 for what one press does.
# hot-script: rules how long a key press lasts
func hold_time(state: StringName) -> float:
	return plant_time if state == &"plant" else (defuse_time if state == &"defuse" else 0.0)


# hot-script: hud the prompt text
func _label(e: GSMapEntity, state: StringName) -> String:
	var text := label_for(e, state)
	return "Hold to " + text.to_lower() if hold_time(state) > 0.0 else text


## "Use", "Open" or the like for the prompt, by what the entity is.
# hot-script: hud the prompt text
static func label_for(e: GSMapEntity, state: StringName) -> String:
	if state == &"plant":
		return "Plant the charge"
	if state == &"defuse":
		return "Defuse the charge"
	if state == &"locked":
		return "Locked"
	if state == &"pressed":
		return ""
	return "Open" if e is GSMapMoverNode and not (e as GSMapMoverNode).mover.kind.ends_with("button") else "Use"


func cvar_specs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for spec in _SPECS:
		var kind: PackedStringArray = String(spec[2]).split(":")
		out.append({"name": spec[0], "description": spec[3], "value": str(get(spec[1])),
			"min": kind[1].to_float(), "max": kind[2].to_float()})
	return out


## Registers [member reach] and [member cooldown] as cvars through [param add] (`name, value, description, flags` returning the cvar) and keeps them on their values.
func bind_cvars(add: Callable, flags: int = 0) -> Array:
	var made: Array = []
	for spec in cvar_specs():
		var cv: Variant = add.call(spec["name"], String(spec["value"]), String(spec["description"]), flags)
		if not (cv is Object) or cv == null:
			continue
		var o := cv as Object
		if o.has_method(&"with_range"):
			o.call(&"with_range", float(spec["min"]), float(spec["max"]))
		if o.has_signal(&"changed"):
			o.connect(&"changed", func(_old: String, new_value: String) -> void: var _ok := set_cvar(spec["name"], new_value))
		made.append(o)
	return made


## Sets one setting from a cvar's text; false when the name is not ours or the text is not a number.
func set_cvar(cvar_name: String, text: String) -> bool:
	for spec in _SPECS:
		if spec[0] == cvar_name and text.is_valid_float():
			var kind: PackedStringArray = String(spec[2]).split(":")
			set(spec[1], clampf(text.to_float(), kind[1].to_float(), kind[2].to_float()))
			_sync_io()
			return true
	return false


func _sync_io() -> void:
	if _world != null and _world.io != null:
		_world.io.mover_ride = mover_ride
		_world.io.mover_push = mover_push >= 0.5


## True when the server would press [param info] (an [method aim] result) now: in reach by the current [member reach], and not a button still in.
## The prompt and [method press] both ask this, so they cannot disagree.
func in_reach(info: Dictionary) -> bool:
	return not info.is_empty() and float(info.get("distance", INF)) <= reach and info.get("state", &"") != &""


func _entity_of(node: Node) -> GSMapEntity:
	while node != null and node != _world:
		if node.has_meta(&"map_entity"):
			return _world.io.entity_of(int(node.get_meta(&"map_entity")))
		if node.has_meta(&"model"):
			var model := int(node.get_meta(&"model"))
			if _by_model.is_empty():
				for c: GSMapEntity in _world.io.entities:
					if c is GSMapMoverNode and c.key("model").begins_with("*"):
						_by_model[int(c.key("model").substr(1))] = c
			return _by_model.get(model) as GSMapMoverNode
		node = node.get_parent()
	return null
