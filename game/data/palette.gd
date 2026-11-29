## Nocturne design tokens, lifted from the design system's styles.css.
##
## Interface chrome stays strictly in the single-hue purple system. The only
## place we leave it is the six player colors, which have to be tellable apart
## at a glance - those hold the accent's own OKLCH lightness and chroma and
## rotate hue in 60 degree steps. See dev/derive_palette.gd for the derivation.
class_name Palette
extends RefCounted

# --- grounds -----------------------------------------------------------------
const BG := Color("#161826")           ## --color-bg, the app ground
const SURFACE := Color("#232532")      ## --color-surface
const PANEL := Color("#1b1d2b")        ## bottom bar, sheets, combat card
const DEEP := Color("#14151f")         ## phase-pill track, map outer fade
const MAP_INNER := Color("#1b1e30")    ## map radial gradient, centre
const MAP_OUTER := Color("#14151f")    ## map radial gradient, edge
const GRID := Color("#20233a")         ## background grid lines

# --- text --------------------------------------------------------------------
const TEXT := Color("#e9e9ed")         ## --color-text
const TEXT_BRIGHT := Color("#cfd3e5")  ## neutral-300
const TEXT_MUTED := Color("#9397ab")   ## neutral-500
const TEXT_DIM := Color("#75798c")     ## neutral-600
const TEXT_FAINT := Color("#595d6c")   ## neutral-700
const LABEL_INK := Color("#4a4e68")    ## continent name plates

# --- lines -------------------------------------------------------------------
const BORDER := Color("#2c2f42")       ## hairlines between panels
const BORDER_MID := Color("#3f424d")   ## neutral-800, control outlines
const BORDER_HI := Color("#595d6c")    ## neutral-700

# --- accent ramp -------------------------------------------------------------
const ACCENT := Color("#9184d9")       ## --color-accent
const ACCENT_200 := Color("#e7e5fe")
const ACCENT_300 := Color("#d2cefd")   ## bright accent text, source outline
const ACCENT_400 := Color("#b5abfc")   ## highlighted target outline
const ACCENT_600 := Color("#796cbf")   ## active pill border, dashed pool
const ACCENT_800 := Color("#423a6a")   ## own-chip border, odds panel border

# --- radii / metrics ---------------------------------------------------------
const RADIUS_SM := 4
const RADIUS_MD := 8
const RADIUS_LG := 14

## Six seats. Colors derived in OKLCH at the accent's L=0.660 / C=0.124,
## hue stepped by 60 degrees so every seat carries the same visual weight.
const SEATS := [
	{"name": "Rook", "color": Color("#9184d9")},
	{"name": "Vespa", "color": Color("#ca709d")},
	{"name": "Marlowe", "color": Color("#ce7948")},
	{"name": "Quill", "color": Color("#98982f")},
	{"name": "Sable", "color": Color("#20aa86")},
	{"name": "Wren", "color": Color("#1d9fcf")},
]


## Territories nobody has claimed yet, during setup.
const UNCLAIMED := Color("#595d6c")


static func seat_color(seat: int) -> Color:
	if seat < 0:
		return UNCLAIMED
	return SEATS[seat % SEATS.size()]["color"]


static func seat_name(seat: int) -> String:
	return SEATS[seat % SEATS.size()]["name"]


## Territory fill for a seat that is selected, deployable, or otherwise active.
## Matches the design's 0.30 alpha on the owner color.
static func seat_fill(seat: int) -> Color:
	var c := seat_color(seat)
	return Color(c.r, c.g, c.b, 0.30)


## Resting territory fill - the design's 0.18 "dim" state.
static func seat_dim(seat: int) -> Color:
	var c := seat_color(seat)
	return Color(c.r, c.g, c.b, 0.18)


static func with_alpha(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, a)
