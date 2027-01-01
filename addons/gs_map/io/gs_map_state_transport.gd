class_name GSMapStateTransport
extends RefCounted

## The reference [member GSMapStateSync.send_fn] for a game: queues each peer's state messages, sends them as few payloads as the game's channel allows ([member max_bytes]), and unpacks them on the client.
## Set [member raw_send], pass [code]t.send[/code] as the world's send_fn, call [code]t.flush_on(world.io)[/code] after the sync's own handler, and feed incoming payloads to [code]t.receive[/code] when [method is_state_payload].
## One message bigger than [member max_bytes] goes alone, so the channel must carry that size. Nothing here names a net addon.

const TYPE_BATCH := "io_batch"

## [code]raw_send(peer, payload: Dictionary)[/code]: the game's reliable channel.
var raw_send := Callable()
## A batch stops growing past this many bytes of JSON (a usual packet's payload).
var max_bytes := 1100
## Payloads sent, and messages inside them.
var payloads := 0
var messages := 0

var _native := GSSimMapStateTransport.new()


func _init() -> void:
	_native.attach(self)


## The [member GSMapStateSync.send_fn] shape: queues [param msg] for [param peer].
func send(peer: Variant, msg: Dictionary) -> void:
	_native.send(peer, msg)


## Sends every queue now.
# hot-script: rules runs when maps are listed, built, baked or loaded. Per-tick work here: WRITE IT IN RUST.
func flush() -> void:
	_native.flush()


## Flushes whenever [param io] settles a tick; connect after the [GSMapStateSync] so its message is queued first.
func flush_on(io: GSMapIO) -> void:
	io.settled.connect(_native.settled)


## Whether [param payload] is for [method receive]: a batch, or one state message.
static func is_state_payload(payload: Dictionary) -> bool:
	var t := str(payload.get("type", ""))
	return t == TYPE_BATCH or t == GSMapStateSync.TYPE_STATE or t == GSMapStateSync.TYPE_SNAPSHOT


## Feeds a payload to [param sync] on a client; the result's value is the changes applied.
func receive(io: GSMapIO, sync: GSMapStateSync, payload: Dictionary) -> GSResult:
	var done: Variant = _native.receive(io, sync, payload)
	return GSResult.fail(done[0], done[1]) if done is Array else GSResult.success(done)
