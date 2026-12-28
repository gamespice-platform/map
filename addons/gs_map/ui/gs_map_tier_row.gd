extends VBoxContainer
## The "high detail props" control of a settings screen: per texture tier, the size still to download, a Download button and
## the progress. A menu adds it by path (`GSMenuRow.custom(..., Row.build).only_native()`), shown when [method offered].

const _Downloads := preload("../store/gs_map_tier_downloads.gd")
const _Self := preload("gs_map_tier_row.gd")
const TIERS := [["512", "Low"], ["2k", "High"], ["4k", "Very high and Ultra"]]

## Tier folder to `{label, button, spec, missing}`; missing is -1 until the manifest says.
var _rows: Dictionary = {}


## Whether this game names tier packs at all.
static func offered() -> bool:
	return not GSMapStore.tier_pack.is_empty()


## [param kit] is the menu's GSMenuKit (duck-typed; GameSpice Menu is not a dependency), or null.
static func build(kit: Object = null) -> Control:
	var row := _Self.new()
	row._assemble(kit)
	return row


func _assemble(kit: Object) -> void:
	custom_minimum_size.x = 160.0
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for tier: Array in TIERS:
		var folder: String = tier[0]
		var label := Label.new()
		label.text = tier[1]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(label)
		var button := Button.new()
		button.text = "Download"
		button.disabled = true
		button.pressed.connect(_press.bind(folder))
		if kit != null and kit.has_method(&"dress_row_button"):
			kit.call(&"dress_row_button", button, false)
		add_child(button)
		var spec := {"folder": folder, "version": str(GSMapStore.tier_pack.get("version", "")), "group": str(GSMapStore.tier_pack.get("group", "")),
				"id": str(GSMapStore.tier_pack.get("id", "")).replace("{tier}", folder)}
		_rows[folder] = {"title": tier[1], "label": label, "button": button, "spec": spec, "missing": -1}


func _ready() -> void:
	_Downloads.events.changed.connect(_refresh)
	# The content client may have to be made, and the root refuses children while the scene is entering.
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var cloud := _cloud()
	if cloud != null and cloud.has_signal(&"progress_changed"):
		cloud.connect(&"progress_changed", _progress)
	for folder: String in _rows:
		_refresh(folder)


func _cloud() -> Object:
	return _Downloads.client(get_tree()) if is_inside_tree() else null


## Asks the pack's manifest what is still missing and draws the row.
func _refresh(folder: String) -> void:
	var row: Dictionary = _rows[folder]
	var cloud := _cloud()
	if cloud == null:
		_say(row, "no download service here", "Download", true)
		return
	if _Downloads.downloading(folder):
		_say(row, "downloading", "Stop", false)
		return
	_say(row, "checking the size", "Download", true)
	var spec: Dictionary = row["spec"]
	var res: GSResult = await cloud.call("resolve_manifest", StringName(spec["id"]), spec["version"])
	if _Downloads.downloading(folder):
		return
	if not res.ok:
		_say(row, "not available: %s" % res.error.message, "Download", true)
		return
	var missing := int((cloud.call("plan_for", res.value, _Downloads.groups_of(spec)) as Dictionary).get("missing_bytes", 0))
	row["missing"] = missing
	var wanted := _Downloads.wanted(folder)
	var why := _Downloads.error_of(folder)
	if missing == 0:
		_say(row, "downloaded, used from the next map" if wanted else "already on disk", "Turn off" if wanted else "Use", false)
	else:
		var size := GSPaths.format_bytes(missing)
		_say(row, "failed: %s (%s left)" % [why, size] if not why.is_empty() else "%s to download" % size, "Resume" if wanted else "Download", false)


# hot-script: menu a settings row and its download state
func _progress(p: Dictionary) -> void:
	for folder: String in _rows:
		var spec: Dictionary = _rows[folder]["spec"]
		if str(p.get("key", "")) == "%s@%s" % [spec["id"], spec["version"]] and _Downloads.downloading(folder):
			_say(_rows[folder], "%s of %s" % [GSPaths.format_bytes(int(p.get("done_bytes", 0))), GSPaths.format_bytes(int(p.get("total_bytes", 0)))], "Stop", false)


# hot-script: menu writes one settings row
func _say(row: Dictionary, state: String, action: String, disabled: bool) -> void:
	(row["label"] as Label).text = "%s: %s" % [row["title"], state]
	(row["button"] as Button).text = action
	(row["button"] as Button).disabled = disabled


func _press(folder: String) -> void:
	var row: Dictionary = _rows[folder]
	var action: String = (row["button"] as Button).text
	if action == "Stop" or action == "Turn off":
		_Downloads.stop(_cloud(), folder)
		return
	_Downloads.set_wanted(folder, true)
	if int(row["missing"]) > 0:
		_Downloads.start(_cloud(), row["spec"])
	else:
		_Downloads.events.changed.emit(folder)
