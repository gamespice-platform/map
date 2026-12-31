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


## Sent by a disabled trigger too, as in the engine: whoever was inside when it went off still leaves.
func end_touch(io: RefCounted, activator: Variant) -> void:
	fire(io, "OnEndTouch", activator)


func body_enter(io: RefCounted, info: Dictionary) -> void:
	io._clock.trigger_edge(io, self, info, true)


func body_leave(io: RefCounted, info: Dictionary) -> void:
	io._clock.trigger_edge(io, self, info, false)


func body_inside(io: RefCounted, info: Dictionary) -> void:
	if enabled and alive:
		_activate(io, info.get("body"))


func _activate(io: RefCounted, activator: Variant) -> void:
	io._clock.trigger_activate(io, self, activator)


func _input(io: RefCounted, name: String, param: String, activator: Variant, _caller: Variant) -> bool:
	return io._clock.trigger_input(io, self, name, param, activator)
