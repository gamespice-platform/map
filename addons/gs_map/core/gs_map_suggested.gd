class_name GSMapSuggested
extends RefCounted

## The game's curated "suggested maps" and the player's switch for them (API 53).
## A game declares its suggestions (the maps of a pack it picked, the maps its CDN list names) with [method mark] and asks
## [method is_listed] of every map a chooser would draw. Workshop, local and imported maps are never marked, so they always show.
## The switch is the setting [constant KEY] (gs-menu's `GSMenuStock.declare_suggested_maps` declares it, default on, with the row
## "Show suggested maps in map chooser"); [method shown] reads it from a settings store.

## The setting key. gs-menu declares the same string; it is the family's and a contract (renaming resets every player's choice).
const KEY := &"suggested_maps_shown"
const DEFAULT := true
const META := "suggested"


## Marks [param def] as one of the game's suggestions. Returns it, so a builder can chain.
# hot-script: rules runs while a file loads. Per-tick work here: WRITE IT IN RUST.
static func mark(def: GSMapDef) -> GSMapDef:
	if def != null:
		def.meta[META] = true
	return def


static func is_suggested(def: GSMapDef) -> bool:
	return def != null and bool(def.meta.get(META, false))


## Whether a chooser lists [param def] when suggestions are [param show_suggested]: anything unmarked always, a suggestion only when shown.
static func is_listed(def: GSMapDef, show_suggested: bool = DEFAULT) -> bool:
	return def != null and (show_suggested or not bool(def.meta.get(META, false)))


## The switch from [param store] (anything with `get_bool(key, fallback)`, a GSSettingsManager); on with no store.
static func shown(store: Object) -> bool:
	if store == null or not store.has_method(&"get_bool"):
		return DEFAULT
	return bool(store.call(&"get_bool", KEY, DEFAULT))


## [param maps] without the suggestions when they are hidden; a new array, order kept.
static func filter(maps: Array, show_suggested: bool = DEFAULT) -> Array:
	var out: Array = []
	for each: Variant in maps:
		if each is GSMapDef and is_listed(each as GSMapDef, show_suggested):
			out.append(each)
	return out
