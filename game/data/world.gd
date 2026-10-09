## The map: 42 territories, their geometry, and who borders whom.
##
## Transcribed verbatim from the Claude Design source (Dominion.dc.html) so the
## board matches the artwork exactly. Polygon points are in the design's own SVG
## space (roughly 0..970 x 45..570); the map view applies pan/zoom on top.
class_name World
extends RefCounted

const CONTINENTS := {
	"NA": {"name": "North America", "bonus": 5},
	"SA": {"name": "South America", "bonus": 2},
	"EU": {"name": "Europe", "bonus": 5},
	"AF": {"name": "Africa", "bonus": 3},
	"AS": {"name": "Asia", "bonus": 7},
	"OC": {"name": "Oceania", "bonus": 2},
}

## id, display name, continent, polygon points
const RAW := [
	["alaska", "Alaska", "NA", "45,95 110,80 125,120 95,150 45,140"],
	["nwt", "Northwest Territory", "NA", "128,88 218,78 232,128 132,142"],
	["greenland", "Greenland", "NA", "250,55 330,45 345,110 275,135 245,100"],
	["alberta", "Alberta", "NA", "132,148 200,140 205,190 135,195"],
	["ontario", "Ontario", "NA", "208,138 272,140 272,192 210,192"],
	["quebec", "Quebec", "NA", "278,140 340,150 330,200 278,192"],
	["wus", "Western US", "NA", "130,200 200,198 198,258 128,252"],
	["eus", "Eastern US", "NA", "204,198 272,196 268,262 202,258"],
	["camerica", "Central America", "NA", "170,268 240,265 230,320 185,315"],
	["venezuela", "Venezuela", "SA", "232,330 300,335 295,380 235,378"],
	["brazil", "Brazil", "SA", "302,338 372,358 358,468 298,452"],
	["peru", "Peru", "SA", "232,385 295,385 292,462 240,455"],
	["argentina", "Argentina", "SA", "250,468 320,472 300,570 262,555"],
	["iceland", "Iceland", "EU", "398,120 438,112 442,150 400,155"],
	["gb", "Great Britain", "EU", "400,180 442,178 440,232 400,228"],
	["scandinavia", "Scandinavia", "EU", "470,70 530,60 540,130 478,140"],
	["neurope", "Northern Europe", "EU", "455,150 525,145 528,205 458,205"],
	["ukraine", "Ukraine", "EU", "535,120 625,110 632,215 535,210"],
	["weurope", "Western Europe", "EU", "400,240 455,238 452,300 405,295"],
	["seurope", "Southern Europe", "EU", "462,212 528,212 525,268 460,265"],
	["nafrica", "North Africa", "AF", "432,305 540,300 545,395 440,390"],
	["egypt", "Egypt", "AF", "548,300 605,305 600,360 548,355"],
	["eafrica", "East Africa", "AF", "552,365 615,368 608,470 550,462"],
	["congo", "Congo", "AF", "462,398 545,398 545,470 468,468"],
	["safrica", "South Africa", "AF", "472,478 545,478 535,565 485,560"],
	["madagascar", "Madagascar", "AF", "622,478 655,485 648,548 618,540"],
	["ural", "Ural", "AS", "640,105 700,100 705,190 642,190"],
	["siberia", "Siberia", "AS", "710,90 775,85 778,200 710,198"],
	["yakutsk", "Yakutsk", "AS", "785,75 855,80 852,145 788,145"],
	["kamchatka", "Kamchatka", "AS", "862,80 925,88 920,190 868,185"],
	["irkutsk", "Irkutsk", "AS", "785,152 852,152 852,215 788,212"],
	["mongolia", "Mongolia", "AS", "790,222 858,222 858,285 792,282"],
	["japan", "Japan", "AS", "900,215 940,225 932,290 898,280"],
	["afghanistan", "Afghanistan", "AS", "645,200 715,198 718,268 648,265"],
	["china", "China", "AS", "725,205 800,208 795,300 728,295"],
	["meast", "Middle East", "AS", "610,278 678,275 680,345 612,342"],
	["india", "India", "AS", "702,282 772,305 752,392 700,362"],
	["siam", "Siam", "AS", "780,310 840,315 832,382 782,375"],
	["indonesia", "Indonesia", "OC", "790,400 862,405 858,462 792,455"],
	["newguinea", "New Guinea", "OC", "878,412 935,420 928,468 875,458"],
	["waustralia", "Western Australia", "OC", "838,478 898,482 890,565 842,558"],
	["eaustralia", "Eastern Australia", "OC", "905,478 962,485 955,568 902,560"],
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

## Continent name plates, positioned in design space.
const LABELS := [
	{"text": "NORTH AMERICA", "x": 190.0, "y": 35.0},
	{"text": "SOUTH AMERICA", "x": 300.0, "y": 600.0},
	{"text": "EUROPE", "x": 512.0, "y": 45.0},
	{"text": "AFRICA", "x": 520.0, "y": 595.0},
	{"text": "ASIA", "x": 800.0, "y": 48.0},
	{"text": "OCEANIA", "x": 900.0, "y": 598.0},
]

static var _terr: Array = []
static var _by_id: Dictionary = {}
static var _ids: PackedStringArray = PackedStringArray()


static func _build() -> void:
	for row in RAW:
		var poly := PackedVector2Array()
		var sum := Vector2.ZERO
		for pair in (row[3] as String).split(" ", false):
			var xy: PackedStringArray = pair.split(",")
			var p := Vector2(float(xy[0]), float(xy[1]))
			poly.append(p)
			sum += p
		var t := {
			"id": row[0],
			"name": row[1],
			"cont": row[2],
			"poly": poly,
			# Mean of the vertices, matching the centroid() in the design source.
			"centroid": sum / float(poly.size()),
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


static func centroid(id: String) -> Vector2:
	return get_terr(id)["centroid"]


static func polygon(id: String) -> PackedVector2Array:
	return get_terr(id)["poly"]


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
