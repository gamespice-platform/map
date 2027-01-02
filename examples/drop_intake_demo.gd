extends "suite_base.gd"

## GSMapDropIntake: paths read off a command line, the web drop's own folder skipped, window drops handed to the first
## acceptor that claims them, deep and configurable folder search, and every unclaimed or missing path refused out loud.
## Headless, on the bsp_mesh fixture.

const FIXTURE_DIR := "res://examples/bsp_mesh"
const BASE := "user://drop_intake_demo"
const DROP := "user://drop_intake_demo/dropped"
const OUTSIDE := "user://drop_intake_demo/outside"

var _results: Array = []


func _ready() -> void:
	GSLog.set_level(GSLog.Level.OFF)
	_run.call_deferred()


func _run() -> void:
	print("gs-map drop intake")
	_wipe(BASE)
	var cache_was := GSMapLocalMaps.zip_cache
	GSMapLocalMaps.zip_cache = BASE.path_join(".zip_cache")
	_make_fixtures()
	_test_args()
	_test_web_root()
	_test_window()
	_test_limits()
	_test_replace()
	_test_zip_sizes()
	_test_docs()
	_test_doc_cache()
	_test_import()
	GSMapLocalMaps.zip_cache = cache_was
	GSMapLocalMaps.zip_max_files = GSMapLocalMaps.ZIP_MAX_FILES
	_wipe(BASE)
	_finish(18 + 4 + 16 + 6 + 14 + 11 + 8 + 5 + 4, 9)


func _make_fixtures() -> void:
	var pair := {"fixture.json": FileAccess.get_file_as_bytes(FIXTURE_DIR.path_join("fixture.json")),
			"fixture.bin": FileAccess.get_file_as_bytes(FIXTURE_DIR.path_join("fixture.bin"))}
	# A map three folders below what is dropped, as a download often unpacks: outer/inner/mymap/convert/<pair>.
	for name: String in pair:
		_write_bytes(OUTSIDE.path_join("deep/outer/inner/mymap/convert").path_join(name), pair[name])
		_write_bytes(OUTSIDE.path_join("plain/convert").path_join(name), pair[name])
	_zip(OUTSIDE.path_join("zipped.zip"), {"zipped/convert/fixture.json": pair["fixture.json"], "zipped/convert/fixture.bin": pair["fixture.bin"]})
	_zip(OUTSIDE.path_join("other.zip"), {"readme.txt": "hi".to_utf8_buffer()})
	_write_bytes(OUTSIDE.path_join("notes.txt"), "hello".to_utf8_buffer())
	_write_bytes(OUTSIDE.path_join("level.custom"), "{}".to_utf8_buffer())
	DirAccess.make_dir_recursive_absolute(OUTSIDE.path_join("emptydir"))


func _test_args() -> void:
	_section("args: dropped-on-the-exe paths, engine option values skipped, --map-path, missing paths reported")
	var plain := _abs("plain")
	var notes := _abs("notes.txt")
	var project := ProjectSettings.globalize_path("res://")
	var got := GSMapDropIntake.paths_in_args(PackedStringArray([plain]))
	_check(got["paths"] == PackedStringArray([plain]) and (got["missing"] as PackedStringArray).is_empty(), "a bare path, as a drop on the exe gives: %s" % str(got))
	got = GSMapDropIntake.paths_in_args(PackedStringArray(["--path", project, "--headless", "--script", notes, notes]))
	_check(got["paths"] == PackedStringArray([notes]), "--path and --script values are not drops, the later bare one is: %s" % str(got["paths"]))
	got = GSMapDropIntake.paths_in_args(PackedStringArray(["--map-path=" + plain, "--map-path", notes]))
	_check(got["paths"] == PackedStringArray([plain, notes]), "--map-path=<p> and --map-path <p>: %s" % str(got["paths"]))
	got = GSMapDropIntake.paths_in_args(PackedStringArray(["--map-path=/no/such/map", "--map-path"]))
	_check(got["missing"] == PackedStringArray(["/no/such/map", "--map-path with no path"]), "a missing --map-path is reported: %s" % str(got["missing"]))
	got = GSMapDropIntake.paths_in_args(PackedStringArray(["/no/such/folder", "pg_flatgrass", "res://main.tscn", "user://x", "--solo-map=pg", "--", "++"]))
	_check((got["paths"] as PackedStringArray).is_empty() and got["missing"] == PackedStringArray(["/no/such/folder"]),
			"a missing absolute path is reported, a bare word and engine paths are not: %s" % str(got))
	got = GSMapDropIntake.paths_in_args(PackedStringArray(["wss://tmcdev.net:6100/", "ws://127.0.0.1:6100", "https://x.net/a", "tmcdev.net:6100", plain]))
	_check(got["paths"] == PackedStringArray([plain]) and (got["missing"] as PackedStringArray).is_empty(),
			"a connect URL or host:port is not a path, so never 'missing': %s" % str(got))
	got = GSMapDropIntake.paths_in_args(PackedStringArray(["--config", plain]))
	_check(got["paths"] == PackedStringArray([plain]), "an option the list does not know is a switch, so its next word is read")
	got = GSMapDropIntake.paths_in_args(PackedStringArray(["--config", plain]), PackedStringArray(["--config"]))
	_check((got["paths"] as PackedStringArray).is_empty(), "a game's own value option is skipped once listed")
	got = GSMapDropIntake.paths_in_args(PackedStringArray(["--level=" + notes]), PackedStringArray(), "--level")
	_check(got["paths"] == PackedStringArray([notes]), "the explicit option's name is configurable")
	var windows := plain.replace("/", "\\")
	got = GSMapDropIntake.paths_in_args(PackedStringArray([windows]))
	_check(got["paths"] == PackedStringArray([plain]), "backslashes are read as separators when the raw path does not exist: %s" % str(got["paths"]))

	var intake := _intake()
	_check(intake.take_cmdline(PackedStringArray(["--headless", "pg_word"])).is_empty() and _results.is_empty(), "no paths on the command line: nothing handled, no signal")
	var r := intake.take_cmdline(PackedStringArray([plain, "/no/such/map.zip"]))
	_check(str(r.get("source", "")) == "command line" and (r["added"] as Array).size() == 1, "an exe drop of a map folder is added: %s" % str(r.get("errors", "")))
	_check((r["errors"] as PackedStringArray).size() == 1 and (r["errors"] as PackedStringArray)[0] == "map.zip: not found", "a missing one is refused by name: %s" % str(r["errors"]))
	_check(_results.size() == 1, "handled emitted once")
	intake.free()
	_test_config_options(plain)
	_done()


## A fake GameSpice Core config: `--demo-title <value>` takes a value, `--demo-loud` is a bool switch.
class FakeConfig:
	var title := ""
	var loud := false

	func config_keys() -> PackedStringArray:
		return PackedStringArray(["title", "loud"])

	func _match_key(raw: String, keys: PackedStringArray) -> String:
		return raw if keys.has(raw) else ""


func _test_config_options(plain: String) -> void:
	var config := FakeConfig.new()
	var intake := _intake()
	intake.config_prefixes = PackedStringArray(["--demo-"])
	intake.option_takes_value = func(_prefix: String, stem: String) -> bool: return GSMapDropIntake.config_takes_value(config, stem)
	var args := PackedStringArray(["--demo-title", plain, "--demo-loud", plain, "--demo-unknown", plain, "--other.key", plain, "--demo-title=" + plain, "x"])
	var stripped := GSMapDropIntake.strip_config_args(args, intake.config_prefixes, intake.option_takes_value)
	_check(stripped == PackedStringArray([plain, plain, "x"]),
			"a valued option eats its folder, a bool switch and an unknown key do not, `--addon.key v` and `--k=v` go: %s" % str(stripped))
	_check(intake.paths_in(args) == PackedStringArray([plain, plain]), "paths_in reads what is left that exists")
	_check(GSMapDropIntake.strip_config_args(args, PackedStringArray(["--demo-"])).size() == 1, "with no takes_value every option without = eats a non-option argument")
	var r := intake.take_cmdline(PackedStringArray(["--demo-title", plain, "--demo-loud"]))
	_check(r.is_empty(), "a folder that is a config value is not a drop")
	intake.free()


func _test_web_root() -> void:
	_section("web: the browser's drop folder is skipped, an ordinary list is kept")
	var root := _abs("")
	var both := PackedStringArray([root, _abs("plain"), _abs("notes.txt")])
	_check(GSMapDropIntake.without_web_root(both) == PackedStringArray([_abs("plain"), _abs("notes.txt")]), "the parent of every other entry is dropped")
	var mixed := PackedStringArray([_abs("plain"), _abs("notes.txt")])
	_check(GSMapDropIntake.without_web_root(mixed) == mixed, "two siblings stay")
	_check(GSMapDropIntake.without_web_root(PackedStringArray([root])) == PackedStringArray([root]), "a single path stays")
	var nested := PackedStringArray([root, _abs("deep/outer")])
	_check(GSMapDropIntake.without_web_root(nested) == nested, "a grandchild is not the browser's layout, kept")
	_done()


func _test_window() -> void:
	_section("window: drops claimed by the first acceptor, searched deep, the rest refused loudly")
	var intake := _intake()
	_check(intake._window == get_window(), "the intake watches its window from _ready")
	get_window().files_dropped.emit(PackedStringArray([_abs("deep"), _abs("zipped.zip"), _abs("notes.txt"), _abs("emptydir"), _abs("other.zip"), "/no/such/thing"]))
	_check(_results.size() == 1, "one window drop, one handled signal")
	var r: Dictionary = _results[0] if _results.size() > 0 else {}
	var added: Array = r.get("added", [])
	var errors: PackedStringArray = r.get("errors", PackedStringArray())
	var ids := added.map(func(e: Dictionary) -> String: return str(e["id"]))
	_check(str(r.get("source", "")) == "window", "the source is the window")
	_check(ids == ["fixture_local", "fixture_local"], "the deep folder and the zip are added: %s | %s" % [str(ids), " | ".join(errors)])
	_check(DirAccess.dir_exists_absolute(DROP.path_join("mymap/convert")), "the deep find copies the map folder itself, not the outer folders")
	_check(not DirAccess.dir_exists_absolute(DROP.path_join("deep")), "the wrapping folders are not copied")
	_check(errors.size() == 4, "four refusals: %s" % " | ".join(errors))
	_check(errors.size() > 0 and errors[0] == "notes.txt: not a map this game can load (it takes a converted map folder or its .zip)", "the refusal names the file and what the game takes: %s" % (errors[0] if errors.size() > 0 else ""))
	_check(errors.has("thing: not found"), "a missing path is refused, not skipped")
	_check(not FileAccess.file_exists(DROP.path_join("other.zip")), "a zip of no map is not copied")
	_check(intake.drops == 1 and intake.added_total == 2 and intake.refused_total == 4, "the totals: %s" % " / ".join(intake.describe_lines()))
	var lines := GSMapDropIntake.lines_for(r)
	_check(lines.size() == 6 and lines[0].begins_with("Added map: ") and lines[2].begins_with("Cannot load notes.txt"), "lines for a toast: %s" % " | ".join(lines))

	# A game's own acceptor before the converted one: it claims its kind, the converted one still gets folders.
	var custom := _intake(false)
	custom.add_acceptor("a .custom level", func(path: String, to: String) -> Dictionary:
		if path.get_extension() != "custom":
			return {}
		return {"added": [{"id": "custom_level", "title": "Custom", "into": to}], "errors": PackedStringArray()})
	custom.add_converted_maps()
	var c := custom.handle(PackedStringArray([_abs("level.custom"), _abs("plain"), _abs("notes.txt")]))
	var c_ids := (c["added"] as Array).map(func(e: Dictionary) -> String: return str(e["id"]))
	_check(c_ids == ["custom_level", "fixture_local"], "each path goes to the acceptor that claims it: %s" % str(c_ids))
	_check((c["errors"] as PackedStringArray).size() == 1 and (c["errors"] as PackedStringArray)[0].ends_with("(it takes a .custom level or a converted map folder or its .zip)"),
			"the refusal lists every kind: %s" % str(c["errors"]))
	_check(custom.accepted_kinds() == PackedStringArray(["a .custom level", "a converted map folder or its .zip"]), "accepted_kinds in order")

	var none := _intake(false)
	var n := none.handle(PackedStringArray([_abs("plain")]))
	_check((n["errors"] as PackedStringArray).size() == 1 and (n["errors"] as PackedStringArray)[0] == "plain: this game loads no dropped maps", "with no acceptor every drop is refused: %s" % str(n["errors"]))
	intake.free()
	custom.free()
	none.free()
	_done()


func _test_limits() -> void:
	_section("limits: search depth and zip size are settings, 0 is no limit")
	var intake := _intake()
	intake.search_depth = 2
	var r := intake.handle(PackedStringArray([_abs("deep")]))
	_check((r["added"] as Array).is_empty() and (r["errors"] as PackedStringArray).size() == 1, "a map three folders down is not found at depth 2")
	intake.search_depth = 0
	r = intake.handle(PackedStringArray([_abs("deep")]))
	_check((r["added"] as Array).size() == 1, "depth 0 searches every level")
	GSMapLocalMaps.zip_max_files = 1
	r = intake.handle(PackedStringArray([_abs("zipped.zip")]))
	var errs: PackedStringArray = r["errors"]
	_check((r["added"] as Array).is_empty() and errs.size() == 1 and errs[0].contains("more than zip_max_files 1"), "a zip over zip_max_files is refused, naming the setting: %s" % str(errs))
	GSMapLocalMaps.zip_max_files = 0
	r = intake.handle(PackedStringArray([_abs("zipped.zip")]))
	_check((r["added"] as Array).size() == 1, "zip_max_files 0 is no limit")
	GSMapLocalMaps.zip_max_files = GSMapLocalMaps.ZIP_MAX_FILES
	intake.into = BASE.path_join("elsewhere")
	r = intake.handle(PackedStringArray([_abs("plain")]))
	_check((r["added"] as Array).size() == 1 and DirAccess.dir_exists_absolute(BASE.path_join("elsewhere/plain/convert")), "into is where copies go")
	_check(intake.describe_lines().size() == 3 and intake.describe_lines()[0].contains("search_depth 0 (no limit)"), "describe_lines: %s" % " / ".join(intake.describe_lines()))
	intake.free()
	_done()


func _test_docs() -> void:
	_section("documents: a game's own map JSON taken from a file, a folder or a zip (GSMapDocDrop)")
	var doc := '{"kind":"demo_map","id":"demo_a","name":"Demo A"}'
	var other := '{"kind":"demo_map","id":"demo_b","name":"Demo B"}'
	_write_bytes(OUTSIDE.path_join("docs/a.json"), doc.to_utf8_buffer())
	_write_bytes(OUTSIDE.path_join("docs/sub/b.json"), other.to_utf8_buffer())
	_write_bytes(OUTSIDE.path_join("docs/notes.json"), '{"kind":"other"}'.to_utf8_buffer())
	_zip(OUTSIDE.path_join("docs.zip"), {"pack/a.json": doc.to_utf8_buffer(), "pack/b.json": other.to_utf8_buffer(), "../evil.json": doc.to_utf8_buffer()})
	_zip(OUTSIDE.path_join("onedoc.zip"), {"x/a.json": doc.to_utf8_buffer(), "readme.txt": "hi".to_utf8_buffer()})
	_zip(OUTSIDE.path_join("nodoc.zip"), {"x/other.json": '{"kind":"other"}'.to_utf8_buffer()})
	var into := BASE.path_join("docs_into")
	var kinds := PackedStringArray(["demo_map"])
	var taken: Array = []
	var take := func(d: Dictionary, text: String, name: String, to: String) -> Dictionary:
		taken.append(name)
		if str(d.get("id", "")) == "demo_b" and name == "b.json" and taken.size() > 100:
			return {"error": "unreachable"}
		var path := GSMapDocDrop.write_doc(to, str(d["id"]), text)
		return {"added": {"id": d["id"], "title": d["name"], "path": path}} if path != "" else {"error": "cannot write"}
	var r := GSMapDocDrop.accept(_abs("docs/a.json"), into, kinds, 3, take)
	_check((r["added"] as Array).size() == 1 and FileAccess.file_exists(into.path_join("demo_a.json")), "one dropped document is stored by id: %s" % str(r))
	r = GSMapDocDrop.accept(_abs("docs"), into, kinds, 3, take)
	_check((r["added"] as Array).size() == 2 and (r["errors"] as PackedStringArray).is_empty(), "a folder gives its documents, a deeper one included, the other kind left: %s" % str(r))
	_write_bytes(OUTSIDE.path_join("docs/sub/deeper/c.json"), '{"kind":"demo_map","id":"demo_c","name":"Demo C"}'.to_utf8_buffer())
	r = GSMapDocDrop.accept(_abs("docs"), into, kinds, 1, take)
	_check((r["added"] as Array).size() == 2, "depth 1 reaches sub/ and not deeper/: %s" % str(r["added"]))
	r = GSMapDocDrop.accept(_abs("onedoc.zip"), into, kinds, 3, take)
	_check((r["added"] as Array).size() == 1 and (r["errors"] as PackedStringArray).is_empty(), "a zip's documents are read in place: %s" % str(r))
	_check(not DirAccess.dir_exists_absolute(into.path_join("x")), "nothing is unpacked beside them")
	r = GSMapDocDrop.accept(_abs("docs.zip"), into, kinds, 3, take)
	_check((r["added"] as Array).size() == 2 and (r["errors"] as PackedStringArray).size() == 1 and (r["errors"] as PackedStringArray)[0].contains("unsafe path"), "an unsafe name in a zip is refused by name, the rest taken: %s" % str(r))
	r = GSMapDocDrop.accept(_abs("nodoc.zip"), into, kinds, 3, take)
	_check((r["added"] as Array).is_empty() and (r["errors"] as PackedStringArray).size() == 1 and (r["errors"] as PackedStringArray)[0] == "nodoc.zip: no map document in the zip", "a zip with no document of the kind says so: %s" % str(r))
	r = GSMapDocDrop.accept(_abs("notes.txt"), into, kinds, 3, take)
	_check(r.is_empty(), "a path holding none of the kind is not claimed (the intake refuses it)")
	r = GSMapDocDrop.accept(_abs("zipped.zip"), into, kinds, 3, take)
	_check((r["errors"] as PackedStringArray).size() == 1, "a zip of a converted mesh map is refused, not silently dropped")
	GSMapDocDrop.max_doc_bytes = 10
	r = GSMapDocDrop.accept(_abs("onedoc.zip"), into, kinds, 3, take)
	_check((r["added"] as Array).is_empty() and (r["errors"] as PackedStringArray)[0].contains("more than max_doc_bytes 10"), "a document over max_doc_bytes is refused, naming the setting: %s" % str(r))
	GSMapDocDrop.max_doc_bytes = 0
	r = GSMapDocDrop.accept(_abs("onedoc.zip"), into, kinds, 3, take)
	_check((r["added"] as Array).size() == 1, "max_doc_bytes 0 is no limit")
	GSMapDocDrop.max_doc_bytes = 16 * 1024 * 1024
	var bad := func(_d: Dictionary, _t: String, _n: String, _to: String) -> Dictionary: return {"error": "no spawns"}
	r = GSMapDocDrop.accept(_abs("docs/a.json"), into, kinds, 3, bad)
	_check((r["errors"] as PackedStringArray) == PackedStringArray(["a.json: no spawns"]), "the game's reason is kept with the file name")
	var lines := GSMapDocDrop.lines({"added": [{"title": "Demo A"}, {"name": "Demo B (local)"}], "errors": PackedStringArray(["x.json: no spawns"])}, "Press M.")
	_check(lines == PackedStringArray(["Added Demo A (local), Demo B (local). Press M.", "Not a map: x.json: no spawns"]), "lines: %s" % str(lines))
	var intake := _intake(false)
	intake.add_acceptor("a demo map .json, folder or zip", func(path: String, to: String) -> Dictionary: return GSMapDocDrop.accept(path, to, kinds, intake.search_depth, take))
	var h := intake.handle(PackedStringArray([_abs("onedoc.zip"), _abs("notes.txt")]))
	_check((h["added"] as Array).size() == 1 and (h["errors"] as PackedStringArray).size() == 1, "through the intake, a zip is added and a text file refused: %s" % str(h))
	intake.free()
	_done()


## GSMapDocCache: a value made from a document file comes back while the file is unchanged, under its own salt only,
## and not once the file is rewritten, the cache is off or cleared.
var _parse_calls := 0


func _test_doc_cache() -> void:
	_section("document cache: a listing kept per unchanged file (GSMapDocCache)")
	GSMapDocCache.clear()
	var path := OUTSIDE.path_join("cache/a.json")
	_write_bytes(path, '{"kind":"demo_map","id":"demo_a"}'.to_utf8_buffer())
	_check(GSMapDocCache.lookup(path, "demo") == null and GSMapDocCache.misses == 1, "an unread file misses")
	var stamp := GSMapDocCache.stamp(path)
	GSMapDocCache.store(path, "demo", {"id": "demo_a"}, stamp)
	var got: Variant = GSMapDocCache.lookup(path, "demo")
	_check(got is Dictionary and str((got as Dictionary).get("id")) == "demo_a" and GSMapDocCache.hits == 1, "the unchanged file hits: %s" % str(got))
	_check(GSMapDocCache.lookup(path, "other") == null, "another salt (kind, limits) misses")
	_write_bytes(path, '{"kind":"demo_map","id":"demo_a","name":"Longer now"}'.to_utf8_buffer())
	_check(GSMapDocCache.lookup(path, "demo") == null, "a rewritten file misses")
	GSMapDocCache.store(path, "demo", {"id": "demo_a2"})
	GSMapDocCache.enabled = false
	_check(GSMapDocCache.lookup(path, "demo") == null, "enabled false always misses")
	GSMapDocCache.enabled = true
	_check(GSMapDocCache.lookup(path, "demo") != null and GSMapDocCache.count() == 1, "on again, the fresh entry is there")
	GSMapDocCache.clear()
	_check(GSMapDocCache.lookup(path, "demo") == null and GSMapDocCache.count() == 0 and GSMapDocCache.hits == 0, "clear forgets everything")
	_parse_calls = 0
	var parse := func(text: String, _file: String) -> GSResult:
		_parse_calls += 1
		var parsed: Variant = JSON.parse_string(text)
		if parsed is Dictionary and (parsed as Dictionary).has("id"):
			return GSResult.success(parsed)
		return GSResult.fail("demo.bad_doc", "no id")
	var make := func(doc: Dictionary) -> Dictionary:
		return {"id": doc["id"], "nested": {"n": 1}}
	var first: Variant = GSMapDocCache.load_doc(path, "a.json", "demo", parse, "gs_map.demo", "a demo doc was refused", make)
	_check(first is Dictionary and str((first as Dictionary).get("id")) == "demo_a" and (first as Dictionary).has("nested"), "load_doc parses and makes: %s" % str(first))
	((first as Dictionary)["nested"] as Dictionary)["n"] = 2
	var second: Variant = GSMapDocCache.load_doc(path, "a.json", "demo", parse, "gs_map.demo", "a demo doc was refused", make)
	_check(_parse_calls == 1 and int(((second as Dictionary)["nested"] as Dictionary)["n"]) == 1, "load_doc parses once and hands out deep copies")
	var bad := OUTSIDE.path_join("cache/bad.json")
	_write_bytes(bad, '{"kind":"demo_map"}'.to_utf8_buffer())
	var refused: Variant = GSMapDocCache.load_doc(bad, "bad.json", "demo", parse, "gs_map.demo", "a demo doc was refused")
	_check(refused is String and str(refused) == "no id", "load_doc gives a refusal as its message: %s" % str(refused))
	_check(GSMapDocCache.load_doc(bad, "bad.json", "demo", parse, "gs_map.demo") is String and _parse_calls == 2, "a refusal is cached too")
	GSMapDocCache.clear()
	_done()


func _intake(converted: bool = true) -> GSMapDropIntake:
	_results.clear()
	var intake := GSMapDropIntake.new()
	intake.into = DROP
	if converted:
		intake.add_converted_maps()
	intake.handled.connect(_on_handled)
	add_child(intake)
	return intake


func _on_handled(result: Dictionary) -> void:
	_results.append(result)


func _abs(rel: String) -> String:
	return ProjectSettings.globalize_path(OUTSIDE.path_join(rel) if rel != "" else OUTSIDE).rstrip("/")


func _write_bytes(path: String, data: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print("    cannot write %s" % path)
		return
	f.store_buffer(data)
	f.close()


func _zip(path: String, files: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var zip := ZIPPacker.new()
	if zip.open(path) != OK:
		print("    cannot write %s" % path)
		return
	for name: String in files:
		zip.start_file(name)
		zip.write_file(files[name])
		zip.close_file()
	zip.close()


func _wipe(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	d.include_hidden = true
	for sub in d.get_directories():
		_wipe(dir.path_join(sub))
	for n in d.get_files():
		DirAccess.remove_absolute(dir.path_join(n))
	DirAccess.remove_absolute(dir)


func _test_replace() -> void:
	_section("a second drop: links are removed, never followed, and a failed copy keeps the first")
	var source := OUTSIDE.path_join("linked")
	var other := OUTSIDE.path_join("other")
	for name: String in ["fixture.json", "fixture.bin"]:
		var bytes := FileAccess.get_file_as_bytes(FIXTURE_DIR.path_join(name))
		_write_bytes(source.path_join(name), bytes)
		_write_bytes(OUTSIDE.path_join("failing/linked").path_join(name), bytes)
	_write_bytes(other.path_join("keep.txt"), PackedByteArray([1]))
	var into := BASE.path_join("linked_into")
	var target := into.path_join("linked")
	DirAccess.make_dir_recursive_absolute(into)
	var dir := DirAccess.open(into)
	dir.create_link(ProjectSettings.globalize_path(source), ProjectSettings.globalize_path(target))
	var r := GSMapLocalMaps.accept_dropped(PackedStringArray([ProjectSettings.globalize_path(source)]), into)
	_check((r["added"] as Array).size() == 1 and FileAccess.file_exists(source.path_join("fixture.bin")), "dropping what the entry links to keeps the source: %s" % str(r["errors"]))
	_check(not dir.is_link(ProjectSettings.globalize_path(target)) and FileAccess.file_exists(target.path_join("fixture.bin")), "the link became a copy")
	dir.create_link(ProjectSettings.globalize_path(other), ProjectSettings.globalize_path(target.path_join("inner")))
	r = GSMapLocalMaps.accept_dropped(PackedStringArray([ProjectSettings.globalize_path(source)]), into)
	_check(FileAccess.file_exists(other.path_join("keep.txt")) and not DirAccess.dir_exists_absolute(target.path_join("inner")), "a linked subfolder of the old copy is unlinked, not emptied")
	var failing := OUTSIDE.path_join("failing/linked")
	DirAccess.open(failing).create_link("/nonexistent/gone", ProjectSettings.globalize_path(failing.path_join("zz_dangling")))
	_write_bytes(target.path_join("first.txt"), PackedByteArray([1]))
	r = GSMapLocalMaps.accept_dropped(PackedStringArray([ProjectSettings.globalize_path(failing)]), into)
	_check((r["added"] as Array).is_empty() and FileAccess.file_exists(target.path_join("first.txt")), "a copy that fails leaves the earlier one: %s" % str(r["errors"]))
	_check(not DirAccess.dir_exists_absolute(into.path_join(".linked.part")), "no half copy is left")
	DirAccess.remove_absolute(failing.path_join("zz_dangling"))
	_done()


func _test_zip_sizes() -> void:
	_section("zip sizes: declared sizes are read before unpacking, and capped")
	var path := BASE.path_join("sizes.zip")
	var big := PackedByteArray()
	big.resize(5000)
	_zip(path, {"a.json": PackedByteArray([1, 2, 3]), "a.bin": big})
	var read: Variant = GSMapLocalMaps.ZipSizes.read(path)
	_check(read != null and int((read as Dictionary)["total"]) == 5003 and int((read as Dictionary)["sizes"]["a.bin"]) == 5000, "the directory's sizes: %s" % str(read))
	GSMapLocalMaps.zip_max_bytes = 5002
	_check(GSMapLocalMaps.zip_problem(path).contains("more than zip_max_bytes 5002"), "a total over zip_max_bytes is refused")
	GSMapLocalMaps.zip_max_bytes = 0
	GSMapLocalMaps.zip_max_file_bytes = 4999
	_check(GSMapLocalMaps.zip_problem(path).contains("more than zip_max_file_bytes 4999"), "one file over zip_max_file_bytes is refused")
	GSMapLocalMaps.zip_max_file_bytes = 0
	_check(GSMapLocalMaps.zip_problem(path).is_empty(), "0 is no limit")
	GSMapLocalMaps.zip_max_bytes = GSMapLocalMaps.ZIP_MAX_BYTES
	GSMapLocalMaps.zip_max_file_bytes = GSMapLocalMaps.ZIP_MAX_FILE_BYTES
	_done()


func _test_import() -> void:
	_section("GSMapImport: one intake, one status line, one menu row")
	var importer := GSMapImport.install(self, false)
	_check(importer != null and importer.intake is GSMapDropIntake and importer.get_parent() == self, "install builds the node with its intake")
	var told: Array[String] = []
	importer.said.connect(func(text: String) -> void: told.append(text))
	var lines := GSMapImport.lines({"added": [{"id": "fixture", "title": "Fixture"}], "errors": []})
	_check(lines.size() == 1 and lines[0].begins_with("Added"), "lines: an added map is said: %s" % str(lines))
	lines = GSMapImport.lines({"added": [], "errors": ["bad.zip: no map"]})
	_check(lines.size() >= 1 and lines[0].begins_with("Not imported"), "lines: a refusal is said: %s" % str(lines))
	lines = GSMapImport.lines({"added": [], "errors": []})
	_check(lines.size() == 1 and lines[0] == "Nothing to import.", "lines: nothing to import")
	importer.say("hello")
	_check(told == ["hello"] and importer.last_said == "hello", "say emits said and keeps last_said")
	var results: Array = []
	importer.imported.connect(func(r: Dictionary) -> void: results.append(r))
	importer.import_paths([OUTSIDE.path_join("notes.txt")], "test")
	_check(results.size() == 1 and (results[0] as Dictionary).get("errors", []).size() >= 1, "an unclaimed file is refused through imported")
	_check(not importer.pick(), "headless: pick says where to drop instead of opening a dialog")
	_check(not GSMapImport.add_menu_row(null, importer) and not GSMapImport.add_menu_row(self, importer), "add_menu_row is false for a non-menu")
	importer.queue_free()
	_done()
