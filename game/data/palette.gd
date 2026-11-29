## Weekend-magazine design tokens, from option C of the Risiko look and feel.
##
## Cream newsprint, near-black ink, heavy rules, and one rust accent. Players
## wear muted print colours, and each also gets a shape, so seats stay tellable
## apart for anyone who cannot rely on colour alone.
class_name Palette
extends RefCounted

# --- grounds -----------------------------------------------------------------
const BG := Color("#F1EADC")           ## the paper
const SURFACE := Color("#E6DCC8")      ## the map's darker stock
const PANEL := Color("#F1EADC")        ## bottom bar, sheets, combat card
const DEEP := Color("#E6DCC8")         ## card chips, the phase track
const GRID := Color("#D4C8B3")         ## hairline rules

# --- ink ---------------------------------------------------------------------
const INK := Color("#1B1713")
const TEXT := Color("#1B1713")
const TEXT_BRIGHT := Color("#1B1713")
const TEXT_MUTED := Color("#4A3F35")   ## italic decks, secondary copy
const TEXT_DIM := Color("#5F5347")     ## captions; 5.6:1 on the paper
const TEXT_FAINT := Color("#8A7C6C")   ## decoration only, never body copy
const LABEL_INK := Color("#4A3F35")    ## continent names, set in italic serif

# --- rules -------------------------------------------------------------------
const BORDER := Color("#D4C8B3")       ## the thin rule between rows
const BORDER_MID := Color("#1B1713")   ## outlined controls
const BORDER_HI := Color("#1B1713")    ## the heavy rule

# --- accent ------------------------------------------------------------------
const ACCENT := Color("#B5482A")       ## rust: the one call to action
const ACCENT_200 := Color("#F1EADC")   ## text sitting on rust
const ACCENT_300 := Color("#8F3519")   ## rust text, kickers, links
const ACCENT_400 := Color("#B5482A")   ## highlighted target outline
const ACCENT_600 := Color("#8F3519")
const ACCENT_800 := Color("#5E220F")

# --- radii / metrics ---------------------------------------------------------
const RADIUS_SM := 4
const RADIUS_MD := 8
const RADIUS_LG := 10
const RULE_HEAVY := 2

## Six seats in muted print colours, each with a marker shape. The first five
## are the design's; the sixth is a deep teal chosen to sit apart from both the
## green and the navy in lightness as well as hue.
const SEATS := [
	{"name": "Rook", "color": Color("#B5482A"), "shape": "circle"},
	{"name": "Vespa", "color": Color("#6E4A86"), "shape": "hexagon"},
	{"name": "Marlowe", "color": Color("#4C7A5E"), "shape": "diamond"},
	{"name": "Quill", "color": Color("#34567F"), "shape": "square"},
	{"name": "Sable", "color": Color("#D19A2E"), "shape": "triangle"},
	{"name": "Wren", "color": Color("#2E7F86"), "shape": "star"},
]

## Territories nobody has claimed yet, during setup.
const UNCLAIMED := Color("#B8AC98")


static func seat_color(seat: int) -> Color:
	if seat < 0:
		return UNCLAIMED
	return SEATS[seat % SEATS.size()]["color"]


static func seat_name(seat: int) -> String:
	return SEATS[seat % SEATS.size()]["name"]


static func seat_shape(seat: int) -> String:
	if seat < 0:
		return ""
	return SEATS[seat % SEATS.size()]["shape"]


## Ink that reads on top of a seat's colour: paper on the dark ones, ink on the
## light mustard (as the design does).
static func on_seat(seat: int) -> Color:
	var c := seat_color(seat)
	return INK if c.get_luminance() > 0.45 else BG


## Territory fill for a seat that is selected, deployable, or otherwise active.
static func seat_fill(seat: int) -> Color:
	var c := seat_color(seat)
	return Color(c.r, c.g, c.b, 0.95)


## Resting territory fill: a touch lighter, so the active ones stand forward.
static func seat_dim(seat: int) -> Color:
	var c := seat_color(seat)
	return Color(c.r, c.g, c.b, 0.80)


static func with_alpha(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, a)


## The seat's marker, drawn into any CanvasItem: the design's shape legend.
static func draw_shape(ci: CanvasItem, seat: int, center: Vector2, r: float) -> void:
	var col := seat_color(seat)
	var pts := PackedVector2Array()
	match seat_shape(seat):
		"circle":
			ci.draw_circle(center, r, col)
			return
		"hexagon":
			for i in 6:
				var a := TAU * i / 6.0 - PI / 2.0
				pts.append(center + Vector2(cos(a), sin(a)) * r)
		"diamond":
			pts = PackedVector2Array([
				center + Vector2(0, -r), center + Vector2(r, 0),
				center + Vector2(0, r), center + Vector2(-r, 0),
			])
		"square":
			var s := r * 0.88
			pts = PackedVector2Array([
				center + Vector2(-s, -s), center + Vector2(s, -s),
				center + Vector2(s, s), center + Vector2(-s, s),
			])
		"triangle":
			pts = PackedVector2Array([
				center + Vector2(0, -r), center + Vector2(r, r * 0.85),
				center + Vector2(-r, r * 0.85),
			])
		"star":
			for i in 10:
				var a := TAU * i / 10.0 - PI / 2.0
				pts.append(center + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.45))
		_:
			ci.draw_circle(center, r, col)
			return
	ci.draw_colored_polygon(pts, col)
