class_name GSMapRoundTimer
extends GSMapEntity

## team_round_timer: the map's round clock with its setup phase. It does nothing until the game starts a round ([method GSMapRound.begin]), so a game without rounds is not affected.
## OnSetupStart, then after [code]setup_length[/code] OnSetupFinished and OnRoundStart, then OnFinished after [code]timer_length[/code]; the OnXMinRemain and OnXSecRemain marks run in both phases. Everything is a queued event: no cost per tick.

const PHASE_NONE := 0
const PHASE_SETUP := 1
const PHASE_ROUND := 2
const PHASE_DONE := 3
const MARKS := {300: "On5MinRemain", 240: "On4MinRemain", 180: "On3MinRemain", 120: "On2MinRemain", 60: "On1MinRemain",
		30: "On30SecRemain", 10: "On10SecRemain", 5: "On5SecRemain", 4: "On4SecRemain", 3: "On3SecRemain", 2: "On2SecRemain", 1: "On1SecRemain"}

var phase := PHASE_NONE
var setup_length := 0.0
var length := 0.0
var max_length := 0.0
var paused := false
## The tick the phase ends at, or -1 when it is untimed.
var ends := -1
## Ticks left while paused.
var _left := 0
var _gen := 0
## The game's order from [method begin]; a timer that starts disabled waits for its Enable with it.
var _begun := false
var _setup_as := -1.0
var _clock := true


func _configure() -> void:
	setup_length = maxf(key_float("setup_length"), 0.0)
	length = maxf(key_float("timer_length"), 0.0)
	max_length = maxf(key_float("max_length"), 0.0)
	paused = flag("start_paused")


func begin(io: RefCounted, setup: float, clock: bool, all: bool) -> void:
	_begun = true
	_setup_as = setup
	_clock = clock
	if enabled:
		_first(io)
	elif all:
		fire(io, "OnSetupFinished", null)
		fire(io, "OnRoundStart", null)


## The next stage of the map: the same clock from the top. Nothing before the round has begun.
func again(io: RefCounted) -> void:
	if _begun:
		_first(io)


## Seconds left in the phase, or -1 when it is untimed or not running.
func seconds_left(io: RefCounted) -> float:
	if ends < 0 or phase == PHASE_NONE or phase == PHASE_DONE:
		return -1.0
	return float(_ticks_left(io)) / float(io.rate)


func _ticks_left(io: RefCounted) -> int:
	return _left if paused else maxi(ends - int(io.now), 0)


func _first(io: RefCounted) -> void:
	var setup := setup_length
	if setup > 0.0 and _setup_as >= 0.0:
		setup = _setup_as
	if setup > 0.0:
		phase = PHASE_SETUP
		_run(io, setup)
		fire(io, "OnSetupStart", null)
		return
	if setup_length > 0.0:
		fire(io, "OnSetupFinished", null)
	_round(io)


func _round(io: RefCounted) -> void:
	phase = PHASE_ROUND
	_run(io, length if _clock else 0.0)
	fire(io, "OnRoundStart", null)


## Sets the phase to end in [param seconds] and queues its marks; 0 leaves it untimed.
func _run(io: RefCounted, seconds: float) -> void:
	_gen += 1
	if seconds <= 0.0:
		ends = -1
		_report(io)
		return
	var ticks: int = io.ticks_for(seconds)
	ends = int(io.now) + ticks
	_left = ticks
	# A paused setup would never open its gates in a game that does not run the round clock.
	if paused and (_clock or phase == PHASE_ROUND):
		_report(io)
		return
	paused = false
	for m: int in MARKS:
		if float(m) < seconds:
			io.schedule_self(self, "__mark", "%d:%d" % [_gen, m], seconds - float(m))
	io.schedule_self(self, "__end", str(_gen), seconds)
	_report(io)


func _report(io: RefCounted) -> void:
	io.report_state(self, "clock", _clock_state())
	_tell(io)


## The event a game holds its objectives and draws its setup clock by; a client hears it as the state arrives.
func _tell(io: RefCounted) -> void:
	io.event("round_phase", {"entity": index, "phase": phase, "ends": ends, "left": seconds_left(io)})


func _clock_state() -> Array:
	return [phase, ends, _left if paused else -1]


func _input(io: RefCounted, name: String, param: String, activator: Variant, _caller: Variant) -> bool:
	match name:
		"__mark":
			var at := param.split(":")
			if int(at[0]) == _gen:
				fire(io, str(MARKS[int(at[1])]), activator)
		"__end":
			if int(param) == _gen:
				_end(io)
		"pause":
			if not paused:
				_left = _ticks_left(io)
				paused = true
				_gen += 1
				_report(io)
		"resume":
			if paused:
				paused = false
				if _phase_is_timed():
					_run(io, float(_left) / float(io.rate))
		"settime":
			if _phase_is_timed():
				_run(io, maxf(param.to_float(), 0.0))
		"addtime":
			_add(io, param.to_float())
		"addteamtime":
			# "<team> <seconds>": the team is only named in the announcement.
			var words := param.strip_edges().split(" ", false)
			if words.size() == 2:
				_add(io, words[1].to_float())
		"setmaxtime":
			max_length = maxf(param.to_float(), 0.0)
		"setsetuptime":
			setup_length = maxf(param.to_float(), 0.0)
			if phase == PHASE_SETUP and setup_length > 0.0:
				_run(io, setup_length)
		"restart":
			again(io)
		"autocountdown", "showinhud":
			pass
		_:
			return false
	return true


func _phase_is_timed() -> bool:
	return ends >= 0 and (phase == PHASE_SETUP or phase == PHASE_ROUND)


func _add(io: RefCounted, seconds: float) -> void:
	if not _phase_is_timed():
		return
	var to := float(_ticks_left(io)) / float(io.rate) + seconds
	if max_length > 0.0:
		to = minf(to, max_length)
	_run(io, maxf(to, 1.0 / float(io.rate)))


func _end(io: RefCounted) -> void:
	if phase == PHASE_SETUP:
		fire(io, "OnSetupFinished", null)
		_round(io)
		return
	phase = PHASE_DONE
	ends = -1
	_gen += 1
	fire(io, "OnFinished", null)
	_report(io)


func _enabled_changed(io: RefCounted, on: bool) -> void:
	if not io.authoritative or not _begun:
		return
	if not on:
		_left = _ticks_left(io)
		_gen += 1
		return
	# Enable also resumes, as the original does.
	paused = false
	if phase == PHASE_NONE:
		_first(io)
	elif _phase_is_timed():
		_run(io, float(_left) / float(io.rate))


func _apply(io: RefCounted, key_: String, value: Variant, _tick: int) -> bool:
	if key_ != "clock" or not value is Array or (value as Array).size() != 3:
		return false
	var a: Array = value
	var was := phase
	phase = int(a[0])
	ends = int(a[1])
	paused = int(a[2]) >= 0
	_left = maxi(int(a[2]), 0)
	# A snapshot lists every timer; one that has not begun has nothing to announce.
	if phase != PHASE_NONE or was != PHASE_NONE:
		_tell(io)
	return true


func state() -> Dictionary:
	var st := super.state()
	st["clock"] = _clock_state()
	return st
