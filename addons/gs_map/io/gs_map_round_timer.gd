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
	io._clock.round_begin(io, self, setup, clock, all)


## The next stage of the map: the same clock from the top. Nothing before the round has begun.
func again(io: RefCounted) -> void:
	io._clock.round_again(io, self)


## Seconds left in the phase, or -1 when it is untimed or not running.
func seconds_left(io: RefCounted) -> float:
	return io._clock.round_left(io, self)


func _tell(io: RefCounted) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	io._clock.round_tell(io, self)


func _clock_state() -> Array:
	return [phase, ends, _left if paused else -1]


func _enabled_changed(io: RefCounted, on: bool) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	io._clock.timer_enabled(io, self, on)


func _apply(io: RefCounted, key_: String, value: Variant, _tick: int) -> bool:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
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
