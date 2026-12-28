extends RefCounted
## The player's opt-in to the per-tier prop packs ([member GSMapStore.tier_pack]) and their download. Off for every tier until
## the player asks; the choice is kept in [member path]. A download only fills the GameSpice Cloud store, in the background and
## without mounting: the next map mounts it. A client's own setting: a server, the solo server child included, draws nothing.

## Where the choice is kept.
static var path: String = "user://gs_map_tier_packs.cfg"

const SERVICE := &"gs_cloud_client"
## gs-game's content client for a run without the web shell; a project may not link it.
const STANDALONE := "res://addons/gs_game/runtime/gs_game_standalone_content.gd"


## Static classes cannot own signals; this is the one object that does.
class Events extends RefCounted:
	## A tier's download started, stopped, finished or failed.
	signal changed(folder: String)


static var events: Events = Events.new()

## Tier folder to `id@version` while its download runs.
static var _active: Dictionary = {}
## Tier folder to why its last download failed.
static var _errors: Dictionary = {}
static var _wanted: Dictionary = {}
static var _loaded_from: String = ""


static func wanted(folder: String) -> bool:
	_load()
	return _wanted.has(folder)


static func set_wanted(folder: String, on: bool) -> void:
	_load()
	if on:
		_wanted[folder] = true
	else:
		_wanted.erase(folder)
	var file := ConfigFile.new()
	for f: String in _wanted:
		file.set_value("wanted", f, true)
	var err := file.save(path)
	if err != OK:
		GSLog.warn(&"gs_map.tier", "the texture pack choice was not saved", {"path": path, "error": error_string(err)})


# hot-script: menu a settings row and its download state
static func downloading(folder: String) -> bool:
	return _active.has(folder)


static func error_of(folder: String) -> String:
	return str(_errors.get(folder, ""))


## The registered content client. A native build whose game made none (no start menu, no hosted match) gets gs-game's,
## under the root so it outlives the scene; null without gs-game or gs-cloud. Not to be called from a scene's `_ready`.
static func client(tree: SceneTree) -> Object:
	var held := GSRegistry.get_service(SERVICE) as Object
	if held != null or tree == null or not ResourceLoader.exists(STANDALONE):
		return held
	return (load(STANDALONE) as GDScript).call(&"install", tree.root) as Object


## Downloads [param spec] (`{id, version, group, folder}`, [method GSMapStore.tier_pack_of]'s shape) on [param cloud]. Not awaited by a map load.
static func start(cloud: Object, spec: Dictionary) -> void:
	var folder := str(spec.get("folder", ""))
	if folder.is_empty() or cloud == null or _active.has(folder) or not cloud.has_method("download_manifest"):
		return
	_active[folder] = "%s@%s" % [spec["id"], spec["version"]]
	_errors.erase(folder)
	events.changed.emit(folder)
	var res: GSResult = await cloud.call("resolve_manifest", StringName(str(spec["id"])), str(spec["version"]))
	# Stopped while the manifest was coming: nothing to fetch.
	if res.ok and wanted(folder):
		res = await cloud.call("download_manifest", res.value, groups_of(spec))
	_active.erase(folder)
	if not res.ok and wanted(folder):
		_errors[folder] = res.error.message
		GSLog.warn(&"gs_map.tier", "texture pack download failed", {"pack": str(spec["id"]), "why": res.error.message})
	events.changed.emit(folder)


## Turns [param folder] off and stops its download; what was fetched stays in the store.
static func stop(cloud: Object, folder: String) -> void:
	set_wanted(folder, false)
	# An older gs-cloud's cancel() takes no key and would stop every download, so it is left running.
	if _active.has(folder) and cloud != null and cloud.has_method("cancel") and cloud.get_method_argument_count(&"cancel") > 0:
		cloud.call("cancel", _active[folder])
	events.changed.emit(folder)


static func groups_of(spec: Dictionary) -> PackedStringArray:
	var group := str(spec.get("group", ""))
	return PackedStringArray() if group.is_empty() else PackedStringArray([group])


static func _load() -> void:
	if _loaded_from == path:
		return
	_loaded_from = path
	_wanted.clear()
	var file := ConfigFile.new()
	if file.load(path) == OK and file.has_section("wanted"):
		for f in file.get_section_keys("wanted"):
			if bool(file.get_value("wanted", f, false)):
				_wanted[f] = true
