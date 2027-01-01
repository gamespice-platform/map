class_name GSMapRound
extends RefCounted

## A round on a converted map: [method restart] puts every entity back to its record and runs its spawn again, [method begin] starts the map's own timers with their setup phase, and the rest tells the map what happened to its objectives so the outputs it wired to them run.
## Everything here happens once per round or per capture, on the authority only; a client sees it as ordinary state changes.

## Source team numbers. A point or a flag that belongs to nobody is 0.
const RED := 2
const BLUE := 3
const POINTS: Array[StringName] = [&"team_control_point", &"dod_control_point"]
const AREAS: Array[StringName] = [&"trigger_capture_area", &"dod_capture_area"]
const MASTERS: Array[StringName] = [&"team_control_point_master", &"team_control_point_round", &"dod_control_point_master"]


## Puts the whole map back to how it loads: pending events are dropped, entities a map spawned are removed, everything else is read again from its record (state that differs goes out to clients), then every spawn runs as in [method GSMapIO.start]. Bodies inside a volume enter it again.
static func restart(io: GSMapIO, volumes: GSMapVolumes = null) -> GSResult:
	if not io.authoritative:
		return GSResult.fail(GSError.CODE_INVALID, "a client runs no logic")
	_drop_spawned(io)
	var before: Array[Dictionary] = []
	for e: GSMapEntity in io.entities:
		before.append(e.state())
	for e: GSMapEntity in io.entities:
		e.reset_round(io)
	if volumes != null:
		for n in volumes.nodes:
			n.inside.clear()
	for i in io.entities.size():
		_report(io, io.entities[i], before[i])
	io.start()
	return GSResult.success()


## Drops what is queued and every entity a map made while it ran (a template's copies).
static func _drop_spawned(io: GSMapIO) -> void:
	io._queue.clear()
	io.area_damage.clear()
	for e: GSMapEntity in io.entities.slice(io._loaded):
		io.kill(e)
		io.entities.erase(e)
		io._by_index.erase(e.index)
		io._animated.erase(e)
		var name := e.targetname.to_lower()
		if io._by_name.has(name):
			io._by_name[name].erase(e)
	io._viewed = -1


static func _report(io: GSMapIO, e: GSMapEntity, old: Dictionary) -> void:
	var now := e.state()
	for k: String in old:
		if not now.has(k):
			# Keys a class only lists while they differ from the record.
			now[k] = e.parentname if k == "parent" else false
	for k: String in now:
		if not old.has(k) or old[k] != now[k]:
			io.report_state(e, k, now[k])


## The longest setup phase of the timers that run from the start, in seconds; 0 when the map has none.
static func setup_seconds(io: GSMapIO) -> float:
	var best := 0.0
	for e: GSMapEntity in io.entities:
		if e is GSMapRoundTimer and e.alive and e.enabled:
			best = maxf(best, (e as GSMapRoundTimer).setup_length)
	return best


## Starts the round on the map's timers. [param setup] is the setup phase in seconds for every timer that has one: -1 the map's own, 0 none (the gates it holds open at once). [param clock] false leaves the round itself untimed, for a game that ends rounds its own way. [param all] also runs the outputs of timers that start disabled, for a mode that plays the whole map at once.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func begin(io: GSMapIO, setup: float = -1.0, clock: bool = true, all: bool = false) -> void:
	if not io.authoritative:
		return
	for e: GSMapEntity in io.entities.duplicate():
		if e is GSMapRoundTimer and e.alive:
			(e as GSMapRoundTimer).begin(io, setup, clock, all)
	io._settle()


## Seconds between the stages of [method open]: a map's relays enable the next stage's within ten.
const STAGE_GAP := 11.0


## Plays the whole map at once, for a mode without its objectives: every setup phase is over, and on a map in stages the timer runs once more for each further stage, so the gates of the later ones open as well.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func open(io: GSMapIO) -> void:
	begin(io, 0.0, false, true)
	if not io.authoritative:
		return
	var stages := 0
	for e: GSMapEntity in io.entities:
		if e.alive and e.classname.to_lower() == "team_control_point_round":
			stages += 1
	for e: GSMapEntity in io.entities:
		if e is GSMapRoundTimer and e.alive and e.enabled:
			for k in range(1, stages):
				io.schedule_self(e, "restart", "", STAGE_GAP * k)


## [param team] won stage [param was] and [param next] is played now: the outputs of both run, and every timer in use starts over with its setup phase, which is what opens the next stage's gates.
static func stage_won(io: GSMapIO, was: GSMapEntity, next: GSMapEntity, team: int) -> void:
	if not io.authoritative:
		return
	_raise(io, was.index, ["OnWonByTeam%d" % (1 if team == RED else 2), "OnEnd"], null)
	_raise(io, next.index, ["OnStart"], null)
	for e: GSMapEntity in io.entities.duplicate():
		if e is GSMapRoundTimer and e.alive and e.enabled:
			(e as GSMapRoundTimer).again(io)
	io._settle()


## Point [param index] now belongs to [param team] ([constant RED], [constant BLUE] or 0 for nobody): runs the outputs of the point and of the areas that capture it.
static func point_captured(io: GSMapIO, index: int, team: int, activator: Variant = null) -> void:
	var point := io.entity_of(index)
	if point == null or not io.authoritative:
		return
	for a in areas_of(io, point):
		_raise(io, a.index, _capture_outputs(team), activator)
	_raise(io, index, _owner_outputs(team), activator)


## A capture of point [param index] by [param team] began, or stopped before it was done.
static func capture_started(io: GSMapIO, index: int, team: int, activator: Variant = null) -> void:
	_area_event(io, index, team, "Start", activator)


static func capture_broken(io: GSMapIO, index: int, team: int, activator: Variant = null) -> void:
	_area_event(io, index, team, "Break", activator)


static func _area_event(io: GSMapIO, index: int, team: int, what: String, activator: Variant) -> void:
	var point := io.entity_of(index)
	if point == null or not io.authoritative:
		return
	for a in areas_of(io, point):
		_raise(io, a.index, ["On%sCap" % what, "On%s%sCap" % ["Allies" if team == RED else "Axis", what]], activator)


## [param team] won the round: the masters' outputs. On a map in stages only [param stage] is won with it ([method GSMapSpawnStages.stage_index]), the earlier ones have been.
static func round_won(io: GSMapIO, team: int, stage: int = -1) -> void:
	if not io.authoritative:
		return
	var outs: Array[String] = ["OnWonByTeam1", "OnAlliesWin"]
	if team != RED:
		outs = ["OnWonByTeam2", "OnAxisWin"]
	for e: GSMapEntity in io.entities.duplicate():
		if stage >= 0 and e.index != stage and e.classname.to_lower() == "team_control_point_round":
			continue
		if e.alive and e.enabled and MASTERS.has(StringName(e.classname.to_lower())):
			_raise(io, e.index, outs, null)


## The flag of [param team] was [param what]: "pickup", "drop", "return" or "capture". A capture also runs the capturing side's zones.
static func flag_event(io: GSMapIO, team: int, what: String, activator: Variant = null) -> void:
	if not io.authoritative:
		return
	var out := "On" + what.capitalize()
	for e: GSMapEntity in io.entities.duplicate():
		if not e.alive:
			continue
		var of := int(e.key_float("teamnum"))
		match e.classname.to_lower():
			"item_teamflag":
				if of == team or of == 0:
					_raise(io, e.index, [out, "%sTeam%d" % [out, 1 if team == BLUE else 2]], activator)
			"func_capturezone":
				if what == "capture" and (of != team or of == 0):
					_raise(io, e.index, [out, "OnCapTeam%d" % (1 if team == BLUE else 2)], activator)


## The areas whose [code]area_cap_point[/code] names [param point].
static func areas_of(io: GSMapIO, point: GSMapEntity) -> Array[GSMapEntity]:
	var out: Array[GSMapEntity] = []
	var name := str(point.record.get("targetname", "")).to_lower()
	if name.is_empty():
		return out
	for e: GSMapEntity in io.entities:
		if AREAS.has(StringName(e.classname.to_lower())) and e.key("area_cap_point").to_lower() == name:
			out.append(e)
	return out


static func _capture_outputs(team: int) -> Array[String]:
	match team:
		RED:
			return ["OnCapTeam1", "OnAlliesEndCap", "OnEndCap"]
		BLUE:
			return ["OnCapTeam2", "OnAxisEndCap", "OnEndCap"]
	return []


static func _owner_outputs(team: int) -> Array[String]:
	match team:
		RED:
			return ["OnOwnerChangedToTeam1", "OnCapTeam1", "OnAlliesCap", "AlliesCapturePoint"]
		BLUE:
			return ["OnOwnerChangedToTeam2", "OnCapTeam2", "OnAxisCap", "AxisCapturePoint"]
	return ["OnCapReset", "PointReset"]


static func _raise(io: GSMapIO, index: int, outputs: Array[String], activator: Variant) -> void:
	for o in outputs:
		io.raise(index, o, activator)
