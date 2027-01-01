class_name GSMapTrigger
extends GSMapEntity

## trigger_multiple and trigger_once as logic: a body entering fires OnStartTouch, then OnTrigger when
## enabled, then waits [code]wait[/code] seconds (once: never again). A body that stays in fires OnTrigger
## again each time the wait is over.

var _blocked_until := 0
var _wait := 1.0
var _touching: Dictionary = {}


func _configure() -> void:
	_wait = key_float("wait", 1.0)


## A body touched the trigger: OnStartTouch and OnTrigger, then the wait.
func touch(io: RefCounted, activator: Variant) -> void:
	io._clock.trigger_touch(io, self, activator)


func body_enter(io: RefCounted, info: Dictionary) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	io._clock.trigger_edge(io, self, info, true)


func body_leave(io: RefCounted, info: Dictionary) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	io._clock.trigger_edge(io, self, info, false)


func body_inside(io: RefCounted, info: Dictionary) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	if enabled and alive:
		_activate(io, info.get("body"))


func _activate(io: RefCounted, activator: Variant) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	io._clock.trigger_activate(io, self, activator)
