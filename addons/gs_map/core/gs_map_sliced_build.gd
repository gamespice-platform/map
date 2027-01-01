class_name GSMapSlicedBuild
extends RefCounted

## A game's map build on gs-map's sliced path behind its load gate, with the one-frame build as the fallback.
## When a closed [GSLoadGate] covers the node the build hangs under, [method world] and [method drawn] run
## [method GSMapWorld.build_async] or [method GSMapDrawnWorld.attach_async] on a fresh [GSFrameSlice]: the cover keeps
## animating, the busy bar shows "Building the map N of M" ([GSMapLoadSteps]) and the gate stays held until the build
## returns. With no gate, an open one (a build in play, a dedicated server, a tool) or a budget of 0 they build in one
## frame exactly as before. Callers always [code]await[/code] them.
##
##     var built: GSResult = await GSMapSlicedBuild.world(self, prefix, hooks, options)
##
## A build that must stay synchronous (a stage chain a server shares) instead passes [code]defer_draw[/code] when
## [method defers] says so and then calls [method world_draw]: only the meshes are sliced.

const CHANNEL := "gs.map.sliced"
## The user argument ([code]--map_slice_ms=N[/code]) that sets [member slice_ms] at the first build; 0 is the fallback.
const FLAG := "map_slice_ms"
## What the cover says while a build holds it.
const HOLD_TEXT := "Building the map"

## Milliseconds of build work between frames for a caller that passes no budget. 0 turns every sliced build back
## into the one-frame build, process-wide (a game's cvar sets this).
static var slice_ms: int = 40
static var _flag_read := false
static var _serial := 0


## The budget a build uses: [param budget_ms] when 0 or more, else [member slice_ms] (after the user argument).
static func budget(budget_ms: int = -1) -> int:
	if not _flag_read:
		_flag_read = true
		var prefix := "--%s=" % FLAG
		for a: String in OS.get_cmdline_user_args():
			if a.begins_with(prefix) and a.trim_prefix(prefix).is_valid_int():
				slice_ms = maxi(0, int(a.trim_prefix(prefix)))
	return budget_ms if budget_ms >= 0 else slice_ms


## The closed gate a build at [param at] runs under, or null: then the build takes one frame.
static func gate_for(at: Node) -> GSLoadGate:
	if at == null or not is_instance_valid(at) or not at.is_inside_tree():
		return null
	var gate := GSLoadGate.of(at)
	return gate if gate != null and not gate.is_open() else null


## Whether a build at [param at] with [param budget_ms] would be sliced.
static func slices(at: Node, budget_ms: int = -1) -> bool:
	return budget(budget_ms) > 0 and gate_for(at) != null


## [method GSMapWorld.build] of [param source], sliced under the closed gate covering [param at] (see the class).
static func world(at: Node, source: Variant, hooks: Dictionary, options: Dictionary, budget_ms: int = -1) -> GSResult:
	var ms := budget(budget_ms)
	var gate := gate_for(at) if ms > 0 else null
	if gate == null:
		return GSMapWorld.build(source, hooks, options)
	var reason := _hold(gate)
	var built: GSResult = await GSMapWorld.build_async(source, hooks, options, GSFrameSlice.new(ms))
	_release(gate, reason)
	return built


## [method GSMapDrawnWorld.attach] of [param world] under [param parent], sliced under the closed gate covering
## [param parent] (see the class). Null when the parent was freed during a sliced build.
# hot-script: rules runs when maps are listed, built, baked or loaded. Per-tick work here: WRITE IT IN RUST.
static func drawn(parent: Node3D, world: GSMapBspMesh, options: Dictionary, budget_ms: int = -1) -> GSMapDrawnWorld:
	var ms := budget(budget_ms)
	var gate := gate_for(parent) if ms > 0 else null
	if gate == null:
		return GSMapDrawnWorld.attach(parent, world, options)
	var reason := _hold(gate)
	var made: GSMapDrawnWorld = await GSMapDrawnWorld.attach_async(parent, world, options, GSFrameSlice.new(ms))
	_release(gate, reason)
	return made



## Whether a [GSMapWorld] built under [param at] should take option [code]defer_draw[/code] and draw through
## [method world_draw]: when its build would be sliced. The logic, collision and order stay one synchronous build;
## only the meshes come later, so a build chain a server shares never changes.
static func defers(at: Node, budget_ms: int = -1) -> bool:
	return slices(at, budget_ms)


## Draws what a [code]defer_draw[/code] build of [param world] left out: sliced under the closed gate covering it (held
## until done) with "Building the map" progress, else in one frame. The world must be in the tree. False when it was
## freed first; [signal GSMapWorld.deferred_drawn] fires once the meshes are in.
static func world_draw(world: GSMapWorld, budget_ms: int = -1) -> bool:
	if world == null or not is_instance_valid(world):
		return false
	var ms := budget(budget_ms)
	var gate := gate_for(world) if ms > 0 and world.draw_pending else null
	if gate == null:
		world.draw_deferred()
		return true
	var reason := _hold(gate)
	var done: bool = await GSMapWorld.draw_deferred_async(world, GSFrameSlice.new(ms))
	_release(gate, reason)
	return done

static func _hold(gate: GSLoadGate) -> StringName:
	_serial += 1
	var reason := StringName("gs_map_build_%d" % _serial)
	gate.hold(reason, HOLD_TEXT)
	return reason


static func _release(gate: GSLoadGate, reason: StringName) -> void:
	if is_instance_valid(gate):
		gate.release(reason)
