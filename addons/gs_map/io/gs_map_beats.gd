class_name GSMapBeats
extends GSMapEntity

## logic_beats: a map's music-beat cue as a plain beat signal, so no track has to ship. With a tempo it fires
## OnBeat and the [code]beat[/code] event on the map's own tick (bar, beat in the bar, downbeat); without one
## it is silent. The tempo comes from the key [code]bpm[/code], the input SetBPM or [member default_bpm].

## Used when the map names no tempo; 0 leaves the beat off.
var default_bpm := 0.0
## The fastest tempo taken; a faster one would re-queue at the same tick and spin the event queue.
const MAX_BPM := 600.0
var beats_per_bar := 4

var _bpm := 0.0
var _gen := 0
var _count := 0


func _configure() -> void:
	_bpm = minf(key_float("bpm", default_bpm), MAX_BPM)
	beats_per_bar = maxi(int(key_float("beatsperbar", float(beats_per_bar))), 1)


func on_map_spawn(io: RefCounted) -> void:
	_arm(io)


func announcer_off() -> bool:
	return enabled and flag("disableannoucner")


## Seconds between beats, or 0 when the beat is off.
func interval() -> float:
	return 60.0 / _bpm if _bpm > 0.0 else 0.0


func _input(io: RefCounted, name: String, param: String, activator: Variant, _caller: Variant) -> bool:
	return io._clock.timer_input(io, self, name, param, activator)


func _enabled_changed(io: RefCounted, on: bool) -> void:
	io._clock.timer_enabled(io, self, on)


func _arm(io: RefCounted) -> void:
	io._clock.arm_timer(io, self)
