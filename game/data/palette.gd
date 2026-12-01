## Colours for the board-game look: warm parchment, muted continent fills, dark
## ink borders and brass-rimmed army tokens. Kept flat and high in contrast so
## everything stays easy to read on a phone.
class_name Palette
extends RefCounted

# --- map ---------------------------------------------------------------------
const SEA := Color("#EEE3C8")          ## parchment
const COAST := Color("#B7AE9A")        ## the soft grey halo round the land
const BORDER_INK := Color("#2B2520")   ## territory borders and marker outlines
const ROUTE := Color("#3A322B")        ## dotted sea routes

## One flat fill per continent, as on the board.
const CONTINENT := {
	"NA": Color("#DCC46E"),
	"SA": Color("#CC7F62"),
	"EU": Color("#93AACB"),
	"AF": Color("#DDA05A"),
	"AS": Color("#A3B886"),
	"OC": Color("#B39CC2"),
}

# --- chrome ------------------------------------------------------------------
const BAR := Color("#2A2622")          ## the top bar, dark warm leather
const BAR_EDGE := Color("#9C8152")     ## brass line under the bar and round chips
const BAR_TEXT := Color("#F3E9D2")
const BAR_MUTED := Color("#CBBD9F")
const CHIP := Color("#E9DDC1")         ## a choice you can make
const CHIP_ON := Color("#CDA75E")      ## the choice that is set
const CHIP_OFF := Color("#4A443D")     ## nothing to choose here
const CHIP_TEXT := Color("#2B2520")
const CHIP_OFF_TEXT := Color("#B9AD95")
const PANEL := Color("#F7F0DF")
const TEXT := Color("#2B2520")
const TEXT_MUTED := Color("#5E5449")
const RIM := Color("#B8975A")          ## brass ring round army tokens
const SHADOW := Color(0, 0, 0, 0.28)
const HILITE := Color("#FFFFFF")       ## the territory you act from
const TARGET := Color("#FFD43B")       ## where you may act to

## Six seats, clearly different from each other and from the continents;
## seat 0 (you) is green.
const SEATS := [
	{"name": "Rook", "color": Color("#4F9A5C")},
	{"name": "Vespa", "color": Color("#C2434F")},
	{"name": "Marlowe", "color": Color("#3D6DB3")},
	{"name": "Quill", "color": Color("#E17A2C")},
	{"name": "Sable", "color": Color("#8659B3")},
	{"name": "Wren", "color": Color("#EEE8DA")},
]

## Territories nobody holds (only while a board is being set up).
const UNCLAIMED := Color("#B5AC9C")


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


## Ink for a number on a token of this colour: cream on dark ones, dark on light.
static func text_on(c: Color) -> Color:
	return Color("#2B2520") if c.get_luminance() > 0.55 else Color("#FBF6EA")
