class_name GSMapTimer
extends GSMapEntity

## logic_timer: fires OnTimer every RefireTime seconds (or a random time between two bounds),
## alternating OnTimerHigh and OnTimerLow, while enabled.

var _gen := 0
var _high := false
var _armed := false
var _lo := 0.0
var _hi := 0.0
var _refire := 0.0
var _random := false


func _configure() -> void:
	_refire = key_float("refiretime", 1.0)
	_random = flag("userandomtime")
	_lo = key_float("lowerrandombound")
	_hi = key_float("upperrandombound")


func on_map_spawn(io: RefCounted) -> void:
	if enabled:
		_arm(io)


func _enabled_changed(io: RefCounted, on: bool) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	io._clock.timer_enabled(io, self, on)


func _arm(io: RefCounted) -> void:
	io._clock.arm_timer(io, self)


func state() -> Dictionary:
	var s := super.state()
	s["high"] = _high
	return s
