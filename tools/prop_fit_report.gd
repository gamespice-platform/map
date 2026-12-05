extends SceneTree
## Per library prop with measured bounds, how far the drawn stand-in's box is from the original's: its bottom (metres,
## + floats), its centre across, and its size per side. Fails (exit 1) when a prop floats, sinks or is off-centre
## more than --tol metres, or overshoots the original's box by more than --over (a share) on a side the fit measures.
## godot --headless --path . -s res://tools/prop_fit_report.gd -- --world=/abs/<id>.json --lib=/abs/model-library [--tol=0.1] [--over=0.15] [--worst=12]

func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var path := str(args.get("world", ""))
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not doc is Dictionary:
		printerr("cannot read ", path)
		quit(2)
		return
	var w := GSMapBspMesh.new()
	w.manifest = doc
	w.source_path = path
	w.model_library = str(args.get("lib", ""))
	var tol := float(args.get("tol", "0.1"))
	var over := float(args.get("over", "0.15"))
	var cache := {}
	var longest_of := {}
	var rows: Array[Array] = []
	var placed := 0
	var bad := 0
	for rec: Dictionary in (doc as Dictionary).get("props", []):
		var src: Variant = rec.get("collide", rec.get("bounds", null))
		if rec.has("box") or not src is Dictionary or not str(rec.get("stand_in", "")).begins_with("lib/"):
			continue
		var n := w._place_prop(rec, Callable(), cache, longest_of)
		if n == null:
			continue
		placed += 1
		var m := GSMapPropFit.misfit(n, src)
		n.free()
		var bottom: float = m["bottom"]
		var across: float = m["across"]
		var ratio: Vector3 = m["ratio"]
		# A side the fit leaves out (thinner than GSMapPropFit.THIN, two others thicker) keeps the stand-in's own depth.
		var box: Array = (src as Dictionary).get("box", [0, 0, 0])
		var thick := 0
		for i in 3:
			thick += 1 if float(box[i]) > GSMapPropFit.THIN else 0
		var worst_over := -1.0
		for i in 3:
			if thick < 2 or float(box[i]) > GSMapPropFit.THIN:
				worst_over = maxf(worst_over, ratio[i] - 1.0)
		var off := absf(bottom) > tol or across > tol or worst_over > over
		bad += 1 if off else 0
		rows.append([absf(bottom) + across + maxf(worst_over, 0.0), "%s %-30s %-34s bottom %+.2f across %.2f size x%.2f y%.2f z%.2f" % [
				"OFF" if off else "ok ", str(rec.get("model", "")).get_file(), str(rec.get("stand_in", "")).trim_prefix("lib/"),
				bottom, across, ratio.x, ratio.y, ratio.z]])
	w._free_templates(cache)
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for i in mini(int(args.get("worst", "12")), rows.size()):
		print(rows[i][1])
	print("%s: %d placed, %d off (tol %.2f m, over %.0f%%)" % [path.get_file(), placed, bad, tol, over * 100.0])
	quit(1 if bad > 0 else 0)
