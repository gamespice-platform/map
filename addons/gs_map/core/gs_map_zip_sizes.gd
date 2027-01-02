extends RefCounted

## The unpacked sizes a zip's central directory declares, read before anything is decompressed ([ZIPReader] gives none).
## [method ZIPReader.read_file] fills a buffer of the declared size, so these bound what unpacking takes.

const END_SIG := 0x06054b50
const END64_SIG := 0x06064b50
const LOCATOR_SIG := 0x07064b50
const ENTRY_SIG := 0x02014b50
## The end record, its longest comment and the zip64 locator before it.
const TAIL := 22 + 65535 + 20
## A declared size past this is not a real file, and keeps the total from overflowing.
const ABSURD := 1 << 50


## [code]{sizes: {name: bytes}, total: bytes}[/code], or null when the directory cannot be followed.
static func read(zip_path: String) -> Variant:
	var f := FileAccess.open(zip_path, FileAccess.READ)
	if f == null:
		return null
	var directory := _directory(f)
	if directory.is_empty():
		return null
	var sizes := {}
	var total := 0
	var at := 0
	while at + 46 <= directory.size() and directory.decode_u32(at) == ENTRY_SIG:
		var size := directory.decode_u32(at + 24)
		var name_end := at + 46 + directory.decode_u16(at + 28)
		var extra_end := name_end + directory.decode_u16(at + 30)
		if extra_end > directory.size():
			return null
		if size == 0xFFFFFFFF:
			size = _zip64_size(directory.slice(name_end, extra_end))
		if size < 0 or size > ABSURD:
			return null
		var name := directory.slice(at + 46, name_end).get_string_from_utf8()
		sizes[name] = maxi(size, int(sizes.get(name, 0)))
		total = mini(total + size, ABSURD)
		at = extra_end + directory.decode_u16(at + 32)
	if at < directory.size():
		return null
	return {"sizes": sizes, "total": total}


## The central directory's bytes, found the way the engine's unzip finds them; empty when it cannot be.
static func _directory(f: FileAccess) -> PackedByteArray:
	var length := f.get_length()
	var tail_at := maxi(0, length - TAIL)
	f.seek(tail_at)
	var tail := f.get_buffer(length - tail_at)
	var end := _last(tail, END_SIG)
	if end < 0 or end + 22 > tail.size():
		return PackedByteArray()
	var size := tail.decode_u32(end + 12)
	var stop := tail_at + end
	var locator := _last(tail, LOCATOR_SIG)
	if locator >= 0:
		if locator != end - 20:
			return PackedByteArray()
		var at := tail.decode_s64(locator + 8)
		if at < 0 or at > length - 56:
			return PackedByteArray()
		f.seek(at)
		var big := f.get_buffer(56)
		if big.decode_u32(0) != END64_SIG:
			return PackedByteArray()
		size = big.decode_s64(40)
		stop = at
	if size <= 0 or size > stop:
		return PackedByteArray()
	f.seek(stop - size)
	return f.get_buffer(size)


static func _last(bytes: PackedByteArray, signature: int) -> int:
	for i in range(bytes.size() - 4, -1, -1):
		if bytes[i] == 0x50 and bytes.decode_u32(i) == signature:
			return i
	return -1


## The uncompressed size in an entry's zip64 extra field, or -1.
static func _zip64_size(extra: PackedByteArray) -> int:
	var at := 0
	while at + 4 <= extra.size():
		var length := extra.decode_u16(at + 2)
		if extra.decode_u16(at) == 1 and length >= 8 and at + 12 <= extra.size():
			return extra.decode_s64(at + 4)
		at += 4 + length
	return -1
