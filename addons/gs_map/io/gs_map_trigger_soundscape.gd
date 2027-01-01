class_name GSMapTriggerSoundscape
extends GSMapEntity

## trigger_soundscape: a body that enters the volume hears the [code]env_soundscape_triggerable[/code]
## its [code]soundscape[/code] key names, wherever it stands, until it leaves. [GSMapVolumes] then reports
## the change through the usual [code]soundscape[/code] event.


func body_enter(io: RefCounted, info: Dictionary) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	io._clock.trigger_edge(io, self, info, true)


func body_leave(io: RefCounted, info: Dictionary) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	io._clock.trigger_edge(io, self, info, false)


func _enabled_changed(io: RefCounted, on: bool) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	io._clock.trigger_enabled(io, self, on)
