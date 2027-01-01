class_name GSMapStateSync
extends RefCounted

## Carries a map's changing state from the server's [GSMapIO] to its clients, which run no logic.

const TYPE_STATE := "io_state"
const TYPE_SNAPSHOT := "io_snapshot"

## [code]send(peer, message: Dictionary)[/code], called once per peer, never with a broadcast id.
var send_fn := Callable()
var peers: Array = []
## Most changes in one state message, entities in one snapshot, and keys of one entity; more is refused whole.
const MAX_CHANGES := 4096
const MAX_ENTITIES := 8192
const MAX_KEYS := 64
## The furthest a message may move a client's clock, in seconds.
const MAX_TICK_JUMP_SECONDS := 86400

## Keys not sent (a logic value only the server reads).
var skip_keys: PackedStringArray = ["triggered"]
## Changes applied, and ones refused (unknown entity or key, bad shape), on a client.
var applied := 0
var refused := 0
## Keys a class does not carry to clients (a counter's value, say).
var ignored := 0

var _io: GSMapIO = null
## Gathers the changes, sends them once per settled tick, and takes a client's messages in.
var _native := GSSimMapStateSync.new()


## Starts listening to [param io] as the authority.
func attach_host(io: GSMapIO, send: Callable) -> void:
	_io = io
	send_fn = send
	_native.attach(self, io)
	io.state_changed.connect(_native.changed)
	io.settled.connect(_native.settled)


## Lets [param peer] in: it is sent the whole state now and every change after.
func add_peer(peer: Variant) -> void:
	if peers.has(peer):
		return
	peers.append(peer)
	if _io != null and send_fn.is_valid():
		send_fn.call(peer, snapshot_message())


func remove_peer(peer: Variant) -> void:
	peers.erase(peer)


func snapshot_message() -> Dictionary:
	var snap := _io.snapshot()
	return {"type": TYPE_SNAPSHOT, "tick": snap["tick"], "entities": snap["entities"]}


## A client takes one message from the host into [param io] (built with [member GSMapIO.authoritative]
## false from the same records). Returns how many changes it applied.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
func apply(io: GSMapIO, msg: Dictionary) -> GSResult:
	var took: Variant = _native.apply(self, io, msg)
	return GSResult.success(took) if took is int else GSResult.fail(took[0], took[1])
