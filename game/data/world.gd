## The map: 42 territories, their shapes, and who borders whom.
##
## Shapes come from data/board.json, built by dev/import_map.gd from "Risk
## board.svg" by Gr0gmint (Wikimedia Commons, CC BY-SA 3.0). Coordinates are
## that SVG's own (about 750 x 519); the map view applies pan and zoom on top.
## Names, continents and borders are the classic board's.
class_name World
extends RefCounted

const BOARD := "res://data/board.json"

const CONTINENTS := {
	"NA": {"name": "North America", "bonus": 5},
	"SA": {"name": "South America", "bonus": 2},
	"EU": {"name": "Europe", "bonus": 5},
	"AF": {"name": "Africa", "bonus": 3},
	"AS": {"name": "Asia", "bonus": 7},
	"OC": {"name": "Oceania", "bonus": 2},
}

## id, display name, continent
const RAW := [
	["alaska", "Alaska", "NA"],
	["nwt", "Northwest Territory", "NA"],
	["greenland", "Greenland", "NA"],
	["alberta", "Alberta", "NA"],
	["ontario", "Ontario", "NA"],
	["quebec", "Quebec", "NA"],
	["wus", "Western US", "NA"],
	["eus", "Eastern US", "NA"],
	["camerica", "Central America", "NA"],
	["venezuela", "Venezuela", "SA"],
	["brazil", "Brazil", "SA"],
	["peru", "Peru", "SA"],
	["argentina", "Argentina", "SA"],
	["iceland", "Iceland", "EU"],
	["gb", "Great Britain", "EU"],
	["scandinavia", "Scandinavia", "EU"],
	["neurope", "Northern Europe", "EU"],
	["ukraine", "Ukraine", "EU"],
	["weurope", "Western Europe", "EU"],
	["seurope", "Southern Europe", "EU"],
	["nafrica", "North Africa", "AF"],
	["egypt", "Egypt", "AF"],
	["eafrica", "East Africa", "AF"],
	["congo", "Congo", "AF"],
	["safrica", "South Africa", "AF"],
	["madagascar", "Madagascar", "AF"],
	["ural", "Ural", "AS"],
	["siberia", "Siberia", "AS"],
	["yakutsk", "Yakutsk", "AS"],
	["kamchatka", "Kamchatka", "AS"],
	["irkutsk", "Irkutsk", "AS"],
	["mongolia", "Mongolia", "AS"],
	["japan", "Japan", "AS"],
	["afghanistan", "Afghanistan", "AS"],
	["china", "China", "AS"],
	["meast", "Middle East", "AS"],
	["india", "India", "AS"],
	["siam", "Siam", "AS"],
	["indonesia", "Indonesia", "OC"],
	["newguinea", "New Guinea", "OC"],
	["waustralia", "Western Australia", "OC"],
	["eaustralia", "Eastern Australia", "OC"],
]

const ADJACENCY := {
	"alaska": ["nwt", "alberta", "kamchatka"],
	"nwt": ["alaska", "alberta", "ontario", "greenland"],
	"greenland": ["nwt", "ontario", "quebec", "iceland"],
	"alberta": ["alaska", "nwt", "ontario", "wus"],
	"ontario": ["nwt", "alberta", "greenland", "quebec", "wus", "eus"],
	"quebec": ["ontario", "greenland", "eus"],
	"wus": ["alberta", "ontario", "eus", "camerica"],
	"eus": ["wus", "ontario", "quebec", "camerica"],
	"camerica": ["wus", "eus", "venezuela"],
	"venezuela": ["camerica", "peru", "brazil"],
	"peru": ["venezuela", "brazil", "argentina"],
	"brazil": ["venezuela", "peru", "argentina", "nafrica"],
	"argentina": ["peru", "brazil"],
	"iceland": ["greenland", "gb", "scandinavia"],
	"gb": ["iceland", "scandinavia", "neurope", "weurope"],
	"scandinavia": ["iceland", "gb", "neurope", "ukraine"],
	"neurope": ["gb", "scandinavia", "ukraine", "seurope", "weurope"],
	"weurope": ["gb", "neurope", "seurope", "nafrica"],
	"seurope": ["weurope", "neurope", "ukraine", "meast", "egypt", "nafrica"],
	"ukraine": ["scandinavia", "neurope", "seurope", "ural", "afghanistan", "meast"],
	"nafrica": ["brazil", "weurope", "seurope", "egypt", "eafrica", "congo"],
	"egypt": ["nafrica", "seurope", "meast", "eafrica"],
	"eafrica": ["egypt", "nafrica", "congo", "safrica", "madagascar", "meast"],
	"congo": ["nafrica", "eafrica", "safrica"],
	"safrica": ["congo", "eafrica", "madagascar"],
	"madagascar": ["eafrica", "safrica"],
	"ural": ["ukraine", "siberia", "china", "afghanistan"],
	"siberia": ["ural", "yakutsk", "irkutsk", "mongolia", "china"],
	"yakutsk": ["siberia", "kamchatka", "irkutsk"],
	"kamchatka": ["yakutsk", "irkutsk", "mongolia", "japan", "alaska"],
	"irkutsk": ["siberia", "yakutsk", "kamchatka", "mongolia"],
	"mongolia": ["siberia", "irkutsk", "kamchatka", "japan", "china"],
	"japan": ["kamchatka", "mongolia"],
	"afghanistan": ["ukraine", "ural", "china", "india", "meast"],
	"china": ["siberia", "ural", "afghanistan", "india", "siam", "mongolia"],
	"meast": ["ukraine", "afghanistan", "india", "egypt", "eafrica", "seurope"],
	"india": ["meast", "afghanistan", "china", "siam"],
	"siam": ["india", "china", "indonesia"],
	"indonesia": ["siam", "newguinea", "waustralia"],
	"newguinea": ["indonesia", "eaustralia", "waustralia"],
	"waustralia": ["indonesia", "newguinea", "eaustralia"],
	"eaustralia": ["waustralia", "newguinea"],
}

static var _terr: Array = []
static var _by_id: Dictionary = {}
static var _ids: PackedStringArray = PackedStringArray()
static var _flights: Array = []
static var _size := Vector2(750, 519)


static func _build() -> void:
	var text := FileAccess.get_file_as_string(BOARD)
	var data: Dictionary = JSON.parse_string(text) if text != "" else {}
	var shapes: Dictionary = data.get("territories", {})
	if data.has("size"):
		_size = Vector2(float(data["size"][0]), float(data["size"][1]))
	for f in data.get("flights", []):
		_flights.append([Vector2(f[0], f[1]), Vector2(f[2], f[3])])

	for row in RAW:
		var shape: Dictionary = shapes.get(row[0], {})
		var polys: Array = []
		var biggest := PackedVector2Array()
		for flat in shape.get("polys", []):
			var poly := PackedVector2Array()
			for i in range(0, (flat as Array).size() - 1, 2):
				poly.append(Vector2(flat[i], flat[i + 1]))
			polys.append(poly)
			if poly.size() > biggest.size():
				biggest = poly
		var anchor: Array = shape.get("anchor", [0, 0])
		var t := {
			"id": row[0],
			"name": row[1],
			"cont": row[2],
			"polys": polys,
			"poly": biggest,
			"centroid": Vector2(float(anchor[0]), float(anchor[1])),
		}
		_terr.append(t)
		_by_id[row[0]] = t
		_ids.append(row[0])


static func _ensure() -> void:
	if _terr.is_empty():
		_build()


static func all() -> Array:
	_ensure()
	return _terr


static func ids() -> PackedStringArray:
	_ensure()
	return _ids


static func get_terr(id: String) -> Dictionary:
	_ensure()
	return _by_id[id]


static func terr_name(id: String) -> String:
	return get_terr(id)["name"]


## Where the army circle sits: well inside the territory's largest piece.
static func centroid(id: String) -> Vector2:
	return get_terr(id)["centroid"]


## Every piece of a territory (islands make several).
static func polygons(id: String) -> Array:
	return get_terr(id)["polys"]


## The dotted sea routes, as [from, to] pairs.
static func sea_routes() -> Array:
	_ensure()
	return _flights


## The board's extent in map units.
static func board_size() -> Vector2:
	_ensure()
	return _size


static func neighbours(id: String) -> Array:
	return ADJACENCY[id]


static func are_adjacent(a: String, b: String) -> bool:
	return ADJACENCY.has(a) and b in ADJACENCY[a]


static func continent_of(id: String) -> String:
	return get_terr(id)["cont"]


static func in_continent(code: String) -> Array:
	_ensure()
	var out: Array = []
	for t in _terr:
		if t["cont"] == code:
			out.append(t["id"])
	return out
