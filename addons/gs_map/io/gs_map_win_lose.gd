class_name GSMapWinLose
extends GSMapEntity

## logic_winlose: a map's own ending.

var slowmo_scale := 1.0
var slowmo_seconds := 2.0
## The longest slow motion taken, so a stray key cannot leave a game crawling.
const MAX_SECONDS := 15.0

var _scale := 1.0
var _seconds := 2.0


func _configure() -> void:
	_scale = clampf(key_float("slowmo", slowmo_scale), 0.05, 1.0)
	_seconds = clampf(key_float("slowmoseconds", slowmo_seconds), 0.0, MAX_SECONDS)


func decided(io: RefCounted, won: bool) -> void:
	fire(io, "OnWin" if won else "OnLose", null)
	var camera: Variant = null
	if key("origin") != "":
		camera = origin(io)
	io.event("round_end", {"entity": index, "won": won, "time_scale": _scale, "seconds": _seconds, "camera": camera})
