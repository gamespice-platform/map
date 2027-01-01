class_name GSMapDocCache
extends RefCounted

## What a game made of a map document FILE (its catalogue listing, or why it was refused), kept for the whole process
## so the next catalogue read of the same unchanged file skips the JSON parse, the validation and any conversion.
## A game whose catalogue is built per world (a suite building dozens of worlds, a server reloading its maps) otherwise
## parses every mounted pack's documents every time: about a hundred megabytes of JSON for one Murder Mystery world.
##
## An entry is good while the file's modified time and length are the ones it was made from, and only under the same
## [param salt] (the game's kind plus anything else the value depends on, such as its document limits). Keep values
## small (a listing, not the document): every file the process read stays until [method clear]. A file whose modified
## time cannot be read (0, e.g. inside a pck) is never cached. Off with [member enabled] = false.

## false: [method lookup] always misses and [method store] keeps nothing.
static var enabled := true

## Lookups answered from the cache, and ones that were not, since the last [method clear].
static var hits := 0
static var misses := 0

## "<salt>|<path>" -> [stamp, value].
static var _entries: Dictionary = {}


## The modified time and length of [param path] as one string; "" when there is no such file or no modified time.
static func stamp(path: String) -> String:
	var modified := FileAccess.get_modified_time(path)
	if modified == 0:
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	return "%d:%d" % [modified, file.get_length()]


## The value [method store] kept for [param path] under [param salt] while the file is unchanged, else null.
## [param file_stamp] is [method stamp] of the path when the caller has it already ("" reads it).
static func lookup(path: String, salt: String, file_stamp: String = "") -> Variant:
	if not enabled:
		return null
	var entry: Variant = _entries.get(salt + "|" + path)
	var now := file_stamp if file_stamp != "" else stamp(path)
	if entry == null or now == "" or str((entry as Array)[0]) != now:
		misses += 1
		return null
	hits += 1
	return (entry as Array)[1]


## Keeps [param value] for [param path] under [param salt], stamped with the file as it is now, or with
## [param file_stamp] (taken before the file was read, so a write during the read is never cached as current).
## Nothing is kept when the file has no stamp.
static func store(path: String, salt: String, value: Variant, file_stamp: String = "") -> void:
	if not enabled:
		return
	var now := file_stamp if file_stamp != "" else stamp(path)
	if now == "":
		return
	_entries[salt + "|" + path] = [now, value]


## The shared catalogue loader: what a game made of the map document at [param path] (a copy), or why it was refused
## (a String). The file is read and handed to [param parse] ([code](text: String, file: String) -> GSResult[/code], the
## game's doc parse_json) once per unchanged file under [param salt] (the doc kind plus its limits or format); an
## accepted document's value goes through [param make] when one is given (a listing instead of the whole document).
## A refusal warns on [param channel] with [param refused] as the message and the file, why and detail.
## [param deep] false returns a shallow copy (for a value whose nested parts the caller never changes).
static func load_doc(path: String, file: String, salt: String, parse: Callable, channel: String,
		refused: String = "a map was refused", make: Callable = Callable(), deep: bool = true) -> Variant:
	var file_stamp := stamp(path)
	var out: Variant = lookup(path, salt, file_stamp)
	if out == null:
		var text := FileAccess.get_file_as_string(path)
		if text.is_empty():
			out = "empty or unreadable"
		else:
			var parsed: GSResult = parse.call(text, file)
			if parsed.ok:
				out = make.call(parsed.value) if make.is_valid() else parsed.value
			else:
				out = parsed.error.message
				# WARN: a server runs without a map somebody installed, and the mapper needs the sentence. Not ERROR:
				# every other map still plays.
				GSLog.warn(channel, refused, {
					"file": file, "why": parsed.error.message, "detail": parsed.error.detail,
				})
		store(path, salt, out, file_stamp)
	if out is Dictionary:
		return (out as Dictionary).duplicate(deep)
	return out


## Forgets every entry and zeroes the counters.
static func clear() -> void:
	_entries.clear()
	hits = 0
	misses = 0


## How many files are cached.
# hot-script: rules a readout for tests and reports. Per-tick work here: WRITE IT IN RUST.
static func count() -> int:
	return _entries.size()
