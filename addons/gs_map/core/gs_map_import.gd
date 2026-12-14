class_name GSMapImport
extends Node

## The one thing every game adds to take maps from the player's own disk: a [GSMapDropIntake] (window, executable and
## [code]--map-path[/code] drops) plus an "Import a map" picker for the solo menu, and one status line for each result.
## [codeblock]
## var importer := GSMapImport.install(self)          # converted-map folders and zips
## importer.intake.add_acceptor("a map .json", my_accept)  # a game with its own documents adds acceptors
## importer.imported.connect(func(_r): catalogue.rescan())
## GSMapImport.add_menu_row(menu, importer)             # a gs-menu row; or call importer.pick() from any button
## [/codeblock]
## A drop and a pick go through the same intake, so a refusal reads the same either way. On the web there is no folder
## picker: [method pick] says to drag the folder or zip onto the page.

const CHANNEL := "gs_map.import"
const PICK_TITLE := "Import a map (a converted map folder or its .zip)"
const WEB_HINT := "Drag a map folder or .zip onto the window to import it."

## After every import (a drop, a pick or [method import_paths]): the intake's [code]{source, paths, added, errors}[/code].
signal imported(result: Dictionary)
## A line for the player: importing, added, refused. Drawn on screen when [member show_status] is set.
signal said(text: String)

var intake: GSMapDropIntake = null
## Draw each [signal said] line as a label for [member status_seconds].
var show_status := true
var status_seconds := 6.0
## The folder the picker opens in; empty is the home folder.
var start_dir := ""
## The last line said, for a suite.
var last_said := ""

var _dialog: FileDialog = null
var _layer: CanvasLayer = null
var _label: Label = null
var _hide_at_msec := 0


## A GSMapImport as a child of [param parent], with an intake taking converted maps ([param converted]) that watches the
## window. Add a game's own acceptors on [member intake] before the first drop.
static func install(parent: Node, converted: bool = true) -> GSMapImport:
	var node := GSMapImport.new()
	node.name = "MapImport"
	node.intake = GSMapDropIntake.new()
	node.intake.name = "MapDrop"
	if converted:
		node.intake.add_converted_maps()
	node.add_child(node.intake)
	node.intake.handled.connect(node._on_handled)
	parent.add_child(node)
	return node


## Adds an "Import a map" button row to a GSMenu page ([param page_id], the General page by default; the first page when that
## is missing), in a "Maps" section. Duck-typed, so gs-map names no gs-menu class by type; false when the menu is not one.
static func add_menu_row(menu: Object, importer: GSMapImport, page_id: StringName = &"general", section_title: String = "Maps") -> bool:
	if menu == null or importer == null or not menu.has_method(&"page"):
		return false
	var page: Object = menu.call(&"page", page_id)
	if page == null and menu.get(&"pages") is Array and not (menu.get(&"pages") as Array).is_empty():
		page = (menu.get(&"pages") as Array)[0]
	var row_script: GDScript = _global_script(&"GSMenuRow")
	if page == null or row_script == null:
		return false
	var row: Object = row_script.call(&"button", "Import a map",
			"Add a converted map folder or .zip from this computer. You can also drop one on the window.", "Choose…",
			Callable(importer, "pick"))
	var section: Object = page.call(&"find_section", StringName(section_title.to_lower()))
	if section == null:
		section = page.call(&"section", section_title, StringName(section_title.to_lower()))
	section.call(&"add", row)
	return true


static func _global_script(class_name_: StringName) -> GDScript:
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		if StringName(str(entry.get("class", ""))) == class_name_:
			return load(str(entry.get("path", ""))) as GDScript
	return null


## Opens the picker for a folder or a .zip (or .json beside its .bin). False, with a line said, where there is no picker.
func pick() -> bool:
	if OS.has_feature("web") or DisplayServer.get_name() == "headless":
		say(WEB_HINT)
		return false
	if _dialog == null:
		_dialog = FileDialog.new()
		_dialog.title = PICK_TITLE
		_dialog.file_mode = FileDialog.FILE_MODE_OPEN_ANY
		_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_dialog.use_native_dialog = true
		_dialog.filters = PackedStringArray(["*.zip, *.json ; A converted map (.zip or .json)"])
		_dialog.file_selected.connect(_on_picked)
		_dialog.dir_selected.connect(_on_picked)
		add_child(_dialog)
	_dialog.current_dir = start_dir if start_dir != "" else OS.get_environment("HOME" if OS.get_name() != "Windows" else "USERPROFILE")
	_dialog.popup_centered_ratio(0.6)
	return true


## Imports [param paths] as a drop would; returns the intake's result.
func import_paths(paths: PackedStringArray, source: String = "picker") -> Dictionary:
	say("Importing %s…" % ", ".join(Array(paths).map(func(p: String) -> String: return p.rstrip("/").get_file())))
	return intake.handle(paths, source)


## The player-facing lines for an intake [param result].
static func lines(result: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for e: Variant in result.get("added", []):
		out.append("Added %s." % str((e as Dictionary).get("title", (e as Dictionary).get("id", "a map"))))
	for line: Variant in result.get("errors", PackedStringArray()):
		out.append("Not imported: %s" % str(line))
	if out.is_empty():
		out.append("Nothing to import.")
	return out


func say(text: String) -> void:
	last_said = text
	GSLog.info(CHANNEL, text)
	said.emit(text)
	if show_status and DisplayServer.get_name() != "headless":
		_draw(text)


func _on_picked(path: String) -> void:
	import_paths(PackedStringArray([path]))


func _on_handled(result: Dictionary) -> void:
	say(" ".join(lines(result)))
	imported.emit(result)


func _draw(text: String) -> void:
	if _label == null:
		_layer = CanvasLayer.new()
		_layer.layer = 100
		_label = Label.new()
		_label.position = Vector2(16, 16)
		_label.add_theme_color_override(&"font_outline_color", Color.BLACK)
		_label.add_theme_constant_override(&"outline_size", 6)
		_layer.add_child(_label)
		add_child(_layer)
	_label.text = text
	_layer.visible = true
	_hide_at_msec = Time.get_ticks_msec() + int(status_seconds * 1000.0)
	set_process(true)


func _process(_delta: float) -> void:
	if Time.get_ticks_msec() >= _hide_at_msec:
		if _layer != null:
			_layer.visible = false
		set_process(false)


func _ready() -> void:
	set_process(false)
