## Colours, in the plain look of Landrule: a light sea, flat continent fills,
## heavy dark borders, and bright player colours on round army markers.
class_name Palette
extends RefCounted

# --- map ---------------------------------------------------------------------
const SEA := Color("#DDF9FC")
const COAST := Color("#9CC9F2")        ## the soft blue halo round the land
const BORDER_INK := Color("#2A2A2A")   ## territory borders and marker outlines
const ROUTE := Color("#2A2A2A")        ## dotted sea routes

## One flat fill per continent, as on the board.
const CONTINENT := {
	"NA": Color("#E9E77B"),
	"SA": Color("#E99379"),
	"EU": Color("#9FC2EA"),
	"AF": Color("#F0B866"),
	"AS": Color("#AEDB8D"),
	"OC": Color("#CDA6DE"),
}

# --- chrome ------------------------------------------------------------------
const BAR := Color("#2F2F2F")          ## the top bar
const BAR_TEXT := Color("#FFFFFF")
const BAR_MUTED := Color("#BDBDBD")
const CHIP := Color("#BEE1F5")         ## a choice you can make
const CHIP_ON := Color("#5BB4E6")      ## the choice that is set
const CHIP_OFF := Color("#5C5C5C")     ## nothing to choose here
const CHIP_TEXT := Color("#1E1E1E")
const PANEL := Color("#FFFFFF")
const TEXT := Color("#1E1E1E")
const TEXT_MUTED := Color("#555555")
const HILITE := Color("#FFFFFF")       ## the territory you act from
const TARGET := Color("#FFD43B")       ## where you may act to

## Six seats. Bright, clearly different colours; seat 0 (you) is green.
const SEATS := [
	{"name": "Rook", "color": Color("#62BA6C")},
	{"name": "Vespa", "color": Color("#E8506E")},
	{"name": "Marlowe", "color": Color("#4C8EDB")},
	{"name": "Quill", "color": Color("#F39235")},
	{"name": "Sable", "color": Color("#9D6FD6")},
	{"name": "Wren", "color": Color("#F2F2F2")},
]

## Territories nobody holds (only while a board is being set up).
const UNCLAIMED := Color("#BDBDBD")


static func seat_color(seat: int) -> Color:
	if seat < 0:
		return UNCLAIMED
	return SEATS[seat % SEATS.size()]["color"]


static func seat_name(seat: int) -> String:
	return SEATS[seat % SEATS.size()]["name"]


static func continent_color(code: String) -> Color:
	return CONTINENT.get(code, Color("#DDDDDD"))


static func with_alpha(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, a)
