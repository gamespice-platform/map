extends Node
## Proves GSMapCredits and GSMapStore on a hand-written manifest and a stand-in cloud client.
## godot --headless --path . res://examples/store_demo.tscn

const CHECKS := 111
const SECTIONS := 11

var _passed := 0
var _failed := 0
var _entered := 0
var _completed := 0

const MANIFEST := {
	"credit": {"author": "Mapper"},
	"licence": {
		"textures": [
			{"kind": "pbr", "generic": "Bricks", "author": "ambientCG", "licence": "CC0-1.0", "url": "u/b", "surfaces": 4},
			{"kind": "pbr", "generic": "Moss", "author": "Jane", "licence": "CC-BY-4.0", "url": "u/m", "surfaces": 2},
			{"kind": "generated", "generic": "flat", "key": "k"},
		],
		"model_stand_ins": [
			{"stand_in": "lib/chair", "author": "Poly", "licence": "CC-BY-4.0", "url": "u/c", "count": 3},
			{"stand_in": "lib/chair2", "author": "Poly", "licence": "CC-BY-4.0", "url": "u/c", "count": 2},
		],
		"sounds": [{"stand_in": "wind", "author": "K", "licence": "CC0-1.0", "url": "u/w", "count": 1}],
		"store_pack": {"id": "gamemann/store-x", "version": "h1234abcd"},
	},
}


class FakeCloud:
	extends RefCounted
	var mounted := {}
	var ensured := 0

	func dependency_prefix(id: StringName, version: String) -> String:
		return mounted.get("%s@%s" % [id, version], "")

	func ensure(id: StringName, version: String, _groups: PackedStringArray, _url: String) -> GSResult:
		ensured += 1
		mounted["%s@%s" % [id, version]] = "res://gs_cloud/%s/%s/" % [id, version]
		return GSResult.success(null)


## A cloud that knows manifests: the root names two slices (one cached, one 3 MB) under it, and a shared one it shares with a mounted map.
class PlanCloud:
	extends FakeCloud
	var resolved := PackedStringArray()
	const DEPS := {"r@1": ["a@1", "b@1"], "a@1": ["s@1"], "b@1": ["s@1"], "s@1": []}
	const MISSING := {"r@1": 1 << 20, "a@1": 0, "b@1": 2 << 20, "s@1": 5 << 20}

	func is_mounted(id: StringName, version: String) -> bool:
		return mounted.has("%s@%s" % [id, version])

	func resolve_manifest(id: StringName, version: String, _url: String = "") -> GSResult:
		resolved.append("%s@%s" % [id, version])
		var m := PlanManifest.new()
		m.key = "%s@%s" % [id, version]
		for d: String in DEPS[m.key]:
			m.dependencies.append({"id": d.get_slice("@", 0), "version": d.get_slice("@", 1)})
		return GSResult.success(m)

	func plan_for(m: Object, _groups: PackedStringArray = PackedStringArray()) -> Dictionary:
		return {"missing_bytes": MISSING[m.key]}


## A PlanCloud whose cache has room for `room` bytes only; its store's make_room records what it was asked.
class TightStore:
	extends RefCounted
	var room := 0
	var asked := -1

	func make_room(incoming: int) -> Dictionary:
		asked = incoming
		return {"fits": incoming <= room, "free": room, "freed": 0}


class TightCloud:
	extends PlanCloud
	var store := TightStore.new()


## A cloud whose download of a tier pack stays open until `done` is emitted.
class TierCloud:
	extends FakeCloud
	signal done
	var resolved := 0
	var downloads: Array = []
	var cancelled := PackedStringArray()

	func resolve_manifest(_id: StringName, _version: String, _url: String = "") -> GSResult:
		resolved += 1
		return GSResult.success(PlanManifest.new())

	func plan_for(_m: Object, _groups: PackedStringArray = PackedStringArray()) -> Dictionary:
		return {"missing_bytes": 1 << 30}

	func download_manifest(_m: Object, groups: PackedStringArray) -> GSResult:
		downloads.append(groups)
		await done
		return GSResult.success(null)

	func cancel(key: String = "") -> void:
		cancelled.append(key)


class PlanManifest:
	extends RefCounted
	var key := ""
	var dependencies: Array = []


## A cloud that cannot reach any server: what a bootstrapped checkout without the slices has.
class OfflineCloud:
	extends RefCounted

	func dependency_prefix(_id: StringName, _version: String) -> String:
		return ""

	func ensure(id: StringName, _version: String, _groups: PackedStringArray, _url: String) -> GSResult:
		return GSResult.fail(GSError.CODE_IO, "Could not get %s's manifest." % id)


## A cloud whose first `fail_times` downloads fail with `code` (a dropped connection, or a 404 which is CODE_INVALID), then succeeds.
class FlakyCloud:
	extends FakeCloud
	var fail_times := 1
	var code := GSError.CODE_NETWORK
	var tries := 0

	func ensure(_id: StringName, _version: String, _groups: PackedStringArray, _url: String) -> GSResult:
		tries += 1
		if tries <= fail_times:
			return GSResult.fail(code, "Could not download the content manifest.")
		return GSResult.success(null)


## A cloud whose download runs out of browser storage part way (the pre-flight said it would fit).
class FullDuringCloud:
	extends FakeCloud

	func ensure(_id: StringName, _version: String, _groups: PackedStringArray, _url: String) -> GSResult:
		return GSResult.fail(GSError.CODE_QUOTA, "no room")


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _check(label: String, ok: bool) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		print("  FAIL ", label)


func _run() -> void:
	_credits()
	await _store()
	await _plan()
	await _quota()
	await _retry()
	await _tier_pack()
	_surfaces()
	await _missing_slices()
	_stand_ins()
	_missing_models()
	_stale_import()
	print("%d checks, %d failed, %d/%d sections" % [_passed + _failed, _failed, _completed, SECTIONS])
	var bad := _failed > 0 or _passed + _failed != CHECKS or _completed != SECTIONS or _entered != SECTIONS
	get_tree().quit(1 if bad else 0)


func _credits() -> void:
	_entered += 1
	var all := GSMapCredits.works(MANIFEST)
	_check("generated textures are skipped, same url merges", all.size() == 4)
	var chair := all.filter(func(w: Dictionary) -> bool: return w["url"] == "u/c")
	_check("merged uses add up", chair.size() == 1 and chair[0]["uses"] == 5)
	var need := GSMapCredits.works(MANIFEST, true)
	_check("attribution filter keeps CC-BY only", need.size() == 2)
	_check("CC0 never needs a credit", not need.any(func(w: Dictionary) -> bool: return w["licence"] == "CC0-1.0"))
	var line := GSMapCredits.line(MANIFEST)
	_check("line names the map author", line.begins_with("Map by Mapper"))
	_check("line names the art authors", line.contains("Jane") and line.contains("Poly") and not line.contains("ambientCG"))
	_check("empty manifest gives an empty line", GSMapCredits.line({}) == "")
	_completed += 1


func _store() -> void:
	_entered += 1
	var lic: Dictionary = MANIFEST["licence"]
	var cloud := FakeCloud.new()
	_check("pack_of reads the slice", GSMapStore.pack_of(lic)["version"] == "h1234abcd")
	_check("no slice, no pack", GSMapStore.pack_of({}).is_empty())
	_check("not mounted gives no dir", GSMapStore.mount_dir(lic, cloud) == "")
	var res: GSResult = await GSMapStore.ensure(lic, cloud, "")
	_check("ensure with no manifest url lets the client resolve it", res.ok and cloud.ensured == 1)
	res = await GSMapStore.ensure(lic, cloud, "https://x/manifest.json")
	_check("ensure mounts it", res.ok and cloud.ensured == 1 and str(res.value).begins_with("res://gs_cloud/gamemann/store-x"))
	await GSMapStore.ensure(lic, cloud, "https://x/manifest.json")
	_check("a second ensure downloads nothing", cloud.ensured == 1)
	_completed += 1


## The player's opt-in: off until asked, then a background download a map load does not wait for. A map with no slice of its own.
func _tier_opt_in() -> void:
	var downloads := GSMapStore.TierDownloads
	var kept: String = downloads.path
	downloads.path = "user://store_demo_tiers.cfg"
	DirAccess.remove_absolute(downloads.path)
	var cloud := TierCloud.new()
	GSMapStore.tier_download = false
	GSMapTextureTier.current_quality = 3
	GSMapStore.ensure_tier({}, cloud)
	_check("not opted in: a map with no slice asks for nothing", cloud.resolved == 0 and not downloads.wanted("2k"))
	downloads.set_wanted("2k", true)
	_check("the tier opted into comes before the quality's own", GSMapStore.tier_pack_of({})["folder"] == "2k")
	GSMapStore.ensure_tier({}, cloud)
	_check("the load returns with the download still running", downloads.downloading("2k") and cloud.ensured == 0)
	_check("it downloads this game's group only", cloud.downloads.size() == 1 and cloud.downloads[0] == PackedStringArray(["game-x"]))
	GSMapStore.ensure_tier({}, cloud)
	_check("a second load starts no second download", cloud.downloads.size() == 1)
	downloads.stop(cloud, "2k")
	_check("stop cancels that pack's download", cloud.cancelled == PackedStringArray(["gamemann/props-2k@1.0.0"]))
	_check("and turns the tier off", not downloads.wanted("2k"))
	cloud.done.emit()
	_check("the download is over", not downloads.downloading("2k"))
	cloud.mounted["gamemann/props-4k@1.0.0"] = "res://gs_cloud/gamemann/props-4k/1.0.0/"
	var surfaces := GSMapSurfaces.new()
	var world := GSMapBspMesh.new()
	_check("apply still says the map has no slice", not GSMapStore.apply({}, cloud, surfaces, world))
	_check("but the tier pack is drawn from", surfaces.pbr_libraries[0].contains("props-4k") and world.model_libraries[0].contains("props-4k"))
	var alone := GSMapBspMesh.new()
	var drawn := GSMapSurfaces.new()
	GSMapStore.attach_tier({}, cloud, drawn, alone)
	_check("a world built on its own draws from the tier pack", drawn.pbr_libraries[0].contains("props-4k") and alone.model_libraries[0].contains("props-4k"))
	var sliced := GSMapBspMesh.new()
	GSMapStore.attach_tier(MANIFEST["licence"], cloud, null, sliced)
	_check("a map with a slice is left to its own apply", sliced.model_libraries.is_empty())
	DirAccess.remove_absolute(downloads.path)
	downloads.path = kept


func _tier_pack() -> void:
	_entered += 1
	var lic: Dictionary = MANIFEST["licence"]
	var cloud := FakeCloud.new()
	GSMapStore.tier_pack = {"id": "gamemann/props-{tier}", "version": "1.0.0", "group": "game-x"}
	GSMapStore.tier_packs_headless = true
	GSMapStore.tier_download = false
	GSMapTextureTier.current_quality = 1
	_check("medium takes no tier pack", GSMapStore.tier_pack_of(lic).is_empty())
	GSMapTextureTier.current_quality = 3
	_check("ultra takes the 4k pack", GSMapStore.tier_pack_of(lic)["id"] == "gamemann/props-4k")
	GSMapTextureTier.current_quality = 0
	_check("low takes the 512 pack", GSMapStore.tier_pack_of(lic)["id"] == "gamemann/props-512")
	GSMapTextureTier.current_quality = 2
	await GSMapStore.ensure_tier(lic, cloud)
	_check("nothing is downloaded unasked", cloud.ensured == 0)
	GSMapStore.tier_download = true
	await GSMapStore.ensure(lic, cloud, "")
	_check("ensure takes the slice and the tier pack", cloud.ensured == 2)
	_check("the pack is mounted", GSMapStore.tier_dir(lic, cloud).ends_with("gamemann/props-2k/1.0.0"))
	var surfaces := GSMapSurfaces.new()
	var world := GSMapBspMesh.new()
	GSMapStore.apply(lic, cloud, surfaces, world)
	_check("its textures and models come first", surfaces.pbr_libraries[0].contains("props-2k") and world.model_libraries[0].contains("props-2k"))
	_check("the slice stays the map's own library", not surfaces.pbr_library.contains("props-2k") and not world.model_library.contains("props-2k"))
	GSMapTextureTier.current_quality = -1
	_check("no quality set, no tier pack", GSMapStore.tier_pack_of(lic).is_empty())
	_tier_opt_in()
	GSMapStore.tier_pack = {}
	GSMapStore.tier_packs_headless = false
	GSMapStore.tier_download = false
	_completed += 1


func _plan() -> void:
	_entered += 1
	var lic := {"store_pack": {"id": "r", "version": "1"}}
	var cloud := PlanCloud.new()
	var res: GSResult = await GSMapStore.plan(lic, cloud)
	_check("plan adds the root and every dependency", res.ok and int(res.value["bytes"]) == 8 << 20)
	_check("a slice two others share is counted once", cloud.resolved.count("s@1") == 1 and res.value["slices"] == 3)
	cloud.mounted["s@1"] = "res://x/"
	res = await GSMapStore.plan(lic, cloud)
	_check("a mounted slice costs nothing", int(res.value["bytes"]) == 3 << 20)
	res = await GSMapStore.plan({}, cloud)
	_check("a map with no slices costs nothing", res.ok and int(res.value["bytes"]) == 0)
	res = await GSMapStore.plan(lic, FakeCloud.new())
	_check("a client that cannot plan is not an error", res.ok and int(res.value["bytes"]) == 0)
	_completed += 1


func _quota() -> void:
	_entered += 1
	var lic := {"store_pack": {"id": "r", "version": "1"}}
	var seen: Array = []
	var on_problem := func(p: Dictionary) -> void: seen.append(p)
	GSMapStore.events.art_problem.connect(on_problem)
	GSMapStore.reset()
	var tight := TightCloud.new()
	tight.store.room = 1 << 20
	var res: GSResult = await GSMapStore.ensure(lic, tight)
	_check("art that cannot fit is refused", not res.ok and res.error.code == GSError.CODE_QUOTA)
	_check("make_room was asked for the whole plan", tight.store.asked == 8 << 20)
	_check("nothing was downloaded", tight.ensured == 0)
	_check("art_problem fires once with the clear action", seen.size() == 1 and seen[0]["action"] == "clear_downloaded_content" and int(seen[0]["bytes"]) == 8 << 20)
	_check("the notice names the storage, not a missing server", GSMapStore.notice(lic).contains("no room"))
	var roomy := TightCloud.new()
	roomy.store.room = 64 << 20
	GSMapStore.reset()
	res = await GSMapStore.ensure(lic, roomy)
	_check("art that fits is downloaded", res.ok and roomy.ensured == 1 and seen.size() == 1)
	var old := PlanCloud.new()
	res = await GSMapStore.ensure(lic, old)
	_check("a client without make_room downloads as before", res.ok and old.ensured == 1)
	var tiny := TightCloud.new()
	GSMapStore.reset()
	var mounted_lic := {"store_pack": {"id": "m", "version": "1"}}
	tiny.mounted["m@1"] = "res://x/"
	res = await GSMapStore.ensure(mounted_lic, tiny)
	_check("a mounted map never asks for room", res.ok and tiny.store.asked == -1)
	_check("no problem is reported for it", seen.size() == 1)
	GSMapStore.reset()
	var full := FullDuringCloud.new()
	res = await GSMapStore.ensure(lic, full)
	_check("a download that runs out of storage part way reports art_problem", not res.ok and seen.size() == 2 and seen[1]["action"] == "clear_downloaded_content")
	_check("and the notice names the storage", GSMapStore.notice(lic).contains("no room"))
	GSMapStore.events.art_problem.disconnect(on_problem)
	GSMapStore.reset()
	_completed += 1


func _retry() -> void:
	_entered += 1
	var lic := {"store_pack": {"id": "r", "version": "1"}}
	var old_delay := GSMapStore.retry_delay
	GSMapStore.retry_delay = 0.0
	GSMapStore.reset()
	var flaky := FlakyCloud.new()
	var res: GSResult = await GSMapStore.ensure(lic, flaky)
	_check("a dropped connection is retried and then succeeds", res.ok and flaky.tries == 2)
	var gone := FlakyCloud.new()
	gone.fail_times = 99
	gone.code = GSError.CODE_INVALID
	GSMapStore.reset()
	res = await GSMapStore.ensure(lic, gone)
	_check("a slice that is not published (404) is not retried", not res.ok and gone.tries == 1)
	var down := FlakyCloud.new()
	down.fail_times = 99
	GSMapStore.reset()
	res = await GSMapStore.ensure(lic, down)
	_check("a network that stays down is tried 1 + retries times", not res.ok and down.tries == 1 + GSMapStore.retries)
	_check("and the map is noted as drawn without art, quietly", GSMapStore.notice(lic).begins_with("Some map art is missing"))
	_check("no busy-indicator banner is raised in play", GSBusyIndicator.current() == null or not GSBusyIndicator.current().has_method(&"error_text") or str(GSBusyIndicator.current().call(&"error_text")) == "")
	_check("the cloud's own error survives for the caller", res.error.code == GSError.CODE_NETWORK)
	GSMapStore.retry_delay = old_delay
	GSMapStore.reset()
	_completed += 1


func _surfaces() -> void:
	_entered += 1
	var cloud := FakeCloud.new()
	cloud.mounted["gamemann/store-x@h1234abcd"] = "res://gs_cloud/gamemann/store-x/h1234abcd/"
	var s := GSMapSurfaces.new()
	var w := GSMapBspMesh.new()
	_check("apply points both at the slice", GSMapStore.apply(MANIFEST["licence"], cloud, s, w)
			and s.pbr_library.ends_with("h1234abcd/pbr") and w.model_library.ends_with("h1234abcd/models"))
	_check("apply is false when unmounted", not GSMapStore.apply(MANIFEST["licence"], FakeCloud.new(), s, w))
	_check("one mounted dir without shared slices", s.pbr_libraries.size() == 1 and w.model_libraries.size() == 1)
	var lic: Dictionary = MANIFEST["licence"].duplicate(true)
	lic["store_pack"]["shared"] = [{"id": "gamemann/store-shared-aa", "version": "h1"}, {"id": "gamemann/store-shared-bb", "version": "h2"}]
	cloud.mounted["gamemann/store-shared-aa@h1"] = "res://gs_cloud/gamemann/store-shared-aa/h1/"
	var s2 := GSMapSurfaces.new()
	var w2 := GSMapBspMesh.new()
	GSMapStore.apply(lic, cloud, s2, w2)
	_check("mounted shared slices are searched after the map's own", s2.pbr_libraries.size() == 2 and w2.model_libraries.size() == 2
			and s2.pbr_libraries[1] == "res://gs_cloud/gamemann/store-shared-aa/h1/pbr" and w2.model_libraries[0].ends_with("h1234abcd/models"))
	_check("an unmounted shared slice is skipped", GSMapStore.mount_dirs(lic, cloud).size() == 2)
	s2.pbr_libraries = PackedStringArray(["res://nothing_a/pbr", "res://nothing_b/pbr"])
	_check("a set in no shared folder falls back to the single library", s2._pbr_dir("res://m", "", {"file": "pbr/x", "tier": "2k"}) == "res://gs_cloud/gamemann/store-x/h1234abcd/pbr/x/2k")
	_completed += 1


func _missing_slices() -> void:
	_entered += 1
	var lic: Dictionary = MANIFEST["licence"].duplicate(true)
	lic["store_pack"]["shared"] = [{"id": "gamemann/store-shared-aa", "version": "h1"}]
	GSMapStore.reset()
	var warns: Array[Dictionary] = []
	var sink := func(rec: Dictionary) -> void:
		if rec["channel"] == GSMapStore.CHANNEL and rec["level"] == GSLog.Level.WARN:
			warns.append(rec)
	GSLog.set_level(GSLog.Level.WARN)
	GSLog.add_sink(sink)
	_check("no notice before anything was tried", GSMapStore.notice(lic) == "")
	var res: GSResult = await GSMapStore.ensure(lic, OfflineCloud.new())
	_check("an unreachable slice fails ensure", not res.ok)
	warns.clear()  # ensure logs its own plain-materials warning; this section counts the one from apply
	_check("both slices are named missing", GSMapStore.missing(lic, OfflineCloud.new()) == PackedStringArray(["gamemann/store-x@h1234abcd", "gamemann/store-shared-aa@h1"]))
	_check("the notice says the art is low-detail", GSMapStore.notice(lic).begins_with("Some map art is missing (2"))
	_check("the credits line carries the notice", GSMapCredits.line({"licence": lic}).contains("map art is missing"))
	var w := GSMapBspMesh.new()
	w.source_path = "res://nowhere/m.json"
	_check("apply is false without the slices", not GSMapStore.apply(lic, OfflineCloud.new(), GSMapSurfaces.new(), w))
	GSMapStore.apply(lic, null, GSMapSurfaces.new(), w)
	_check("one warning however often it is applied", warns.size() == 1)
	_check("the warning names every slice and how to get them", warns.size() == 1 and str(warns[0]["fields"].get("slices", "")).contains("store-shared-aa@h1")
			and str(warns[0]["message"]).contains("stage_stores.sh"))
	GSMapStore.reset()
	await GSMapStore.ensure(lic, null)
	_check("no cloud at all is a notice too, and ensure stays ok", GSMapStore.notice(lic) != "")
	var art := lic.duplicate(true)
	art["pbr_store"] = "stores/pbr-library"
	art["textures"] = [{"kind": "pbr", "file": "pbr/Bricks", "tier": "1k"}]
	var base := ProjectSettings.globalize_path("user://store_demo_art")
	GSMapStore.reset()
	await GSMapStore.ensure(art, null, "", base)
	_check("no cloud and no staged art is a notice without a dev script name", GSMapStore.notice(art) != "" and not GSMapStore.notice(art).contains("stage_stores"))
	DirAccess.make_dir_recursive_absolute(base.path_join("stores/pbr-library/Bricks/1k"))
	GSMapStore.reset()
	res = await GSMapStore.ensure(art, null, "", base)
	_check("no cloud but the raw stores staged beside the pack is installed art", res.ok and GSMapStore.notice(art) == "")
	DirAccess.remove_absolute(base.path_join("stores/pbr-library/Bricks/1k"))
	GSMapStore.reset()
	var cloud := FakeCloud.new()
	await GSMapStore.ensure(lic, cloud)
	_check("a later fetch clears the notice", GSMapStore.notice(lic) == "")
	GSLog.remove_sink(sink)
	GSLog.set_level(GSLog.Level.ERROR)
	GSMapStore.reset()
	_completed += 1


func _stand_ins() -> void:
	_entered += 1
	var dir := "user://store_demo_pack"
	DirAccess.make_dir_recursive_absolute(dir + "/textures")
	var img := Image.create(8, 8, false, Image.FORMAT_RGB8)
	img.fill(Color(0.2, 0.6, 0.3))
	img.save_webp(dir + "/textures/fb_Moss.webp")
	var w := GSMapBspMesh.new()
	w.source_path = dir + "/m.json"
	w.manifest = {"licence": {"pbr_store": "../.stores/pbr-library", "textures": [
		{"kind": "pbr", "key": "pbr:pbr_Bricks059", "file": "pbr/Bricks059", "tier": "1k", "colour": [0.5, 0.3, 0.2], "sources": ["walls/red01"]},
		{"kind": "pbr", "key": "pbr:pbr_Xq7", "file": "pbr/Xq7", "tier": "1k", "colour": [0.25, 0.5, 0.75], "sources": ["models/blank"]},
		{"kind": "pbr", "key": "pbr:pbr_Moss", "file": "pbr/Moss", "tier": "1k", "fallback_file": "textures/fb_Moss.webp"},
	]}}
	var s := GSMapSurfaces.new()
	s.use_lightmap = false
	var mat_for := s.world_material_for(w, dir)
	_check("every missing set is listed", s.missing_sets.size() == 3)
	var brick: Material = mat_for.call({"free": "pbr:pbr_Bricks059", "colour": [0.4, 0.2, 0.1]})
	_check("a named set stands in as its kind's photo", brick is StandardMaterial3D and (brick as StandardMaterial3D).albedo_texture != null
			and (brick as StandardMaterial3D).resource_name == "brick")
	_check("tinted to the face's own colour, never white", (brick as StandardMaterial3D).albedo_color != Color.WHITE)
	var flat: Material = mat_for.call({"free": "pbr:pbr_Xq7", "colour": [0.25, 0.5, 0.75]})
	var fc: Color = (flat as StandardMaterial3D).albedo_color if flat is StandardMaterial3D else Color.BLACK
	_check("an unnamed set is neutral grey at the face's luma, never its own hue",
			flat is StandardMaterial3D and is_equal_approx(fc.r, fc.g) and is_equal_approx(fc.g, fc.b) and absf(fc.r - 0.4538) < 0.002)
	var saturated: Material = mat_for.call({"free": "pbr:pbr_Xq7", "colour": [0.0, 0.0, 1.0]})
	var sc: Color = (saturated as StandardMaterial3D).albedo_color
	_check("a saturated blue average is grey, floored at STAND_IN_FLOOR", is_equal_approx(sc.r, sc.b) and is_equal_approx(sc.g, sc.b)
			and is_equal_approx(sc.b, GSMapSurfaces.STAND_IN_FLOOR))
	var small: Material = mat_for.call({"free": "pbr:pbr_Moss"})
	_check("the pack's small albedo wins over a guess", small is StandardMaterial3D and (small as StandardMaterial3D).albedo_texture != null
			and (small as StandardMaterial3D).albedo_texture.get_width() == 8)
	_check("nothing is drawn the blank grey", not [brick, flat, small].any(func(m: Material) -> bool:
			return m is StandardMaterial3D and (m as StandardMaterial3D).albedo_color.is_equal_approx(Color(0.55, 0.55, 0.55))))
	w.manifest["lightmap"] = {"pages": [{"width": 1, "height": 1, "offset": 0}]}
	w._blob = PackedByteArray([0, 0, 0, 0])
	var lit_s := GSMapSurfaces.new()
	var lit_for := lit_s.world_material_for(w, dir)
	var lit_flat: Material = lit_for.call({"free": "pbr:pbr_Xq7", "colour": [0.25, 0.5, 0.75], "lightmap_page": 0})
	_check("a lit map keeps its lightmap on a flat stand-in", lit_flat is ShaderMaterial and (lit_flat as ShaderMaterial).get_shader_parameter("lightmap") != null
			and (lit_flat as ShaderMaterial).get_shader_parameter("albedo_tex") != null)
	var lit_brick: Material = lit_for.call({"free": "pbr:pbr_Bricks059", "colour": [0.4, 0.2, 0.1], "lightmap_page": 0})
	var lit_tint: Variant = (lit_brick as ShaderMaterial).get_shader_parameter("tint") if lit_brick is ShaderMaterial else null
	_check("and on a kind stand-in, tinted with a Color (a Vector3 skips the sRGB conversion)", lit_tint is Color and lit_tint != Color.WHITE)
	_check("stand_in_kind reads the converter's words", s.stand_in_kind("Bricks059") == &"brick" and s.stand_in_kind("nature/grass01") == &"grass"
			and s.stand_in_kind("models/blank") == &"")
	_completed += 1


func _missing_models() -> void:
	_entered += 1
	var w := GSMapBspMesh.new()
	w.source_path = "user://store_demo_models/m.json"
	w.manifest = {"licence": {"model_store": "../.stores/model-library", "model_stand_ins": [
		{"stand_in": "lib/ph_shelf", "store_file": "polyhaven/ph_shelf/ph_shelf.gltf"},
		{"stand_in": "lib/ph_lamp", "store_file": "polyhaven/ph_lamp/ph_lamp.gltf"},
		{"stand_in": "lib/ph_truck", "store_file": "polyhaven/ph_truck/ph_truck.gltf"},
		{"stand_in": "lib/sf_pine_tree_d45218", "store_file": "sketchfab/pine/pine.glb"},
	]}, "props": [
		{"stand_in": "lib/ph_shelf", "at": [2, 0, 3], "yaw": 90.0, "size": 1.6, "solid": 6,
			"collide": {"box": [1.0, 1.5, 0.4], "at": [2, 0.75, 3], "yaw": 90.0}},
		{"stand_in": "lib/ph_lamp", "at": [-4, 0, 1], "yaw": 0.0, "size": 0.6,
			"bounds": {"box": [0.3, 0.6, 0.3], "at": [-4, 0.3, 1], "yaw": 0.0}},
		{"stand_in": "lib/ph_truck", "at": [9, 0, 9], "yaw": 0.0, "size": 5.0, "solid": 6},
		{"stand_in": "lib/ph_shelf", "at": [6, 0, -2], "yaw": 0.0, "size": 1.6, "solid": 6,
			"collide": {"box": [1.0, 1.5, 0.4], "at": [6, 0.75, -2], "yaw": 0.0}},
		{"stand_in": "lib/sf_pine_tree_d45218", "at": [20, 0, 20], "yaw": 0.0, "size": 11.7, "solid": 6,
			"collide": {"box": [3.6, 11.7, 3.6], "at": [20, 5.85, 20], "yaw": 0.0}},
		{"stand_in": "lib/ph_crate", "at": [-9, 0, -9], "yaw": 0.0, "solid": 6},
	]}
	var warns: Array[Dictionary] = []
	var sink := func(rec: Dictionary) -> void:
		if rec["channel"] == GSMapBspMesh.CHANNEL and rec["level"] == GSLog.Level.WARN:
			warns.append(rec)
	GSLog.set_level(GSLog.Level.WARN)
	GSLog.add_sink(sink)
	var bodies: Array[StaticBody3D] = []
	var props := w.build_props(Callable(), func(b: StaticBody3D) -> void: bodies.append(b))
	var proxies := props.get_children().filter(func(c: Node) -> bool: return c.has_meta(&"gs_map_proxy"))
	_check("a missing library model with measured bounds is drawn as a box", proxies.size() == 5 and w.missing_proxied == 5)
	_check("one with neither a measure nor a size is left out, and counted; one with only a size gets a sized block", w.missing_models == 6)
	var shelf := proxies[0] as MeshInstance3D
	_check("the box is the original's measured size", (shelf.mesh as BoxMesh).size.is_equal_approx(Vector3(1.0, 1.5, 0.4))
			and shelf.position.is_equal_approx(Vector3(2, 0.75, 3)))
	_check("only the solid proxies collide", bodies.size() == 3)
	var drawn := proxies.map(func(p: MeshInstance3D) -> AABB: return p.global_transform * p.get_aabb() if p.is_inside_tree() else p.transform * p.get_aabb())
	var server := w.build_prop_collision()
	var unseen := 0
	for cs: Node in server.get_children():
		var c := (cs as CollisionShape3D).transform.origin
		if not drawn.any(func(b: AABB) -> bool: return b.grow(0.01).has_point(c)):
			unseen += 1
	_check("no invisible solid: every collision box has a drawn box around it", server.get_child_count() == 3 and unseen == 0)
	_check("nothing collides where nothing is drawn (the unmeasured crate)", not bodies.any(func(b: StaticBody3D) -> bool: return b.position.distance_to(Vector3(-9, 0, -9)) < 3.0))
	w.build_props().free()
	var unseen_root := w.draw_unseen_boxes([[-9.02, 1.5, -9.0, 2.0, 3.0, 5.0, 0.0], [-9.0, 10.0, -9.0, 2.0, 3.0, 5.0, 0.0], [-40.0, 1.0, -40.0, 1.0, 2.0, 1.0, 0.0]])
	_check("a game's own box at the unmeasured crate is drawn, and only that one", unseen_root != null and unseen_root.get_child_count() == 1
			and (unseen_root.get_child(0) as Node3D).position.is_equal_approx(Vector3(-9.02, 1.5, -9.0)))
	if unseen_root != null:
		unseen_root.free()
	_check("one warning per map, however often it is built", warns.size() == 1)
	_check("the warning counts the boxes and says how to get the models", warns.size() == 1 and str(warns[0]["message"]).contains("5 drawn as low-detail boxes, 1 left out")
			and str(warns[0]["message"]).contains("stage_stores.sh"))
	_check("a map without a store_pack warns too", warns.size() == 1 and str(warns[0]["fields"].get("store_pack", "")) == "none")
	var tree_box := (bodies.back().get_child(0) as CollisionShape3D).shape as BoxShape3D
	_check("a tree collides as its trunk, not its crown", tree_box.size.is_equal_approx(Vector3(0.54, 11.7, 0.54)))
	var server_tree := ((server.get_child(server.get_child_count() - 1) as CollisionShape3D).shape as BoxShape3D).size
	_check("and the same on a server", server_tree.is_equal_approx(Vector3(0.54, 11.7, 0.54)))
	_check("its proxy is a trunk with a crown that does not collide", (proxies[4] as MeshInstance3D).get_aabb().size.x < 1.0 and proxies[4].get_child_count() == 1)
	_check("a street lamp is not a tree", GSMapBspMesh.is_tree({"stand_in": "lib/ph_street_lamp_01"}) == false
			and GSMapBspMesh.is_tree({"stand_in": "tree"}) and GSMapBspMesh.is_tree({"stand_in": "lib/kenney_retro-urban-kit_tree-large"})
			and GSMapBspMesh.is_tree({"stand_in": "lib/fxbaretreewide"}) and GSMapBspMesh.is_tree({"stand_in": "lib/fxbaretreetall"}))
	for id: String in ["fxleaftree", "fxleaftreebig", "fxleaftreewide", "fxpalm", "fxpalmtall", "fxpine", "fxpinetall", "fxpinecluster"]:
		_check("%s collides as a trunk, not as its crown" % id, GSMapBspMesh.is_tree({"stand_in": "lib/" + id}))
	GSLog.remove_sink(sink)
	GSLog.set_level(GSLog.Level.ERROR)
	server.free()
	props.free()
	GSMapBspMesh._support_material = null
	GSMapBspMesh._tinted.clear()
	_completed += 1


## A stale .import (exists() true, load() null) must not turn a prop into a box: the source file is read with GLTFDocument.
func _stale_import() -> void:
	_entered += 1
	var dir := "res://examples/_stale_import_tmp"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var scene := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	scene.add_child(mi)
	mi.owner = scene
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	_check("the test model is written", doc.append_from_scene(scene, state) == OK and doc.write_to_filesystem(state, dir + "/box.glb") == OK)
	scene.free()
	var imp := FileAccess.open(dir + "/box.glb.import", FileAccess.WRITE)
	imp.store_string("[remap]\n\nimporter=\"scene\"\ntype=\"PackedScene\"\npath=\"res://.godot/imported/box.glb-0000stale.scn\"\n")
	imp.close()
	var w := GSMapBspMesh.new()
	w.source_path = "user://store_demo_stale/m.json"
	w.model_library = dir
	w.manifest = {"licence": {"model_stand_ins": [{"stand_in": "lib/box", "store_file": "box.glb"}]}}
	var stale := ResourceLoader.exists(dir + "/box.glb") and load(dir + "/box.glb") == null
	_check("the setup is a stale import: exists() true, load() null (else the fallback is not exercised)", stale)
	var logs: Array[Dictionary] = []
	var sink := func(rec: Dictionary) -> void:
		if rec["channel"] == GSMapBspMesh.CHANNEL:
			logs.append(rec)
	GSLog.set_level(GSLog.Level.WARN)
	GSLog.add_sink(sink)
	var model := w._library_model("lib/box")
	_check("a stale import is read through GLTFDocument, not drawn as a box", model != null and model.get_child_count() == 1)
	_check("and says so, as a warning rather than an error", logs.size() == 1 and logs[0]["level"] == GSLog.Level.WARN)
	if model != null:
		model.free()
	# Both routes failing is logged loudly.
	logs.clear()
	var bad := FileAccess.open(dir + "/bad.glb", FileAccess.WRITE)
	bad.store_string("not a glb at all")
	bad.close()
	var imp2 := FileAccess.open(dir + "/bad.glb.import", FileAccess.WRITE)
	imp2.store_string("[remap]\n\nimporter=\"scene\"\ntype=\"PackedScene\"\npath=\"res://.godot/imported/bad.glb-0000stale.scn\"\n")
	imp2.close()
	w.manifest = {"licence": {"model_stand_ins": [{"stand_in": "lib/bad", "store_file": "bad.glb"}]}}
	_check("a model neither route can read is null and logged", w._library_model("lib/bad") == null and logs.size() >= 1)
	GSLog.remove_sink(sink)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(f)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))
	_completed += 1
