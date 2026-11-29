## Drawing for the cards: a small white card with one shape on it, a circle,
## a diamond or a star. Used by the hand on the map and the Settings screen.
class_name CardArt
extends RefCounted

const SHAPE_COLORS := [Color("#4C8EDB"), Color("#E8506E"), Color("#F2B705")]
const CARD_BG := Color("#FFFFFF")


static func shape_points(shape: int, c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match shape:
		Rules.CIRCLE:
			for i in 24:
				pts.append(c + Vector2.from_angle(TAU * i / 24.0) * r * 0.85)
		Rules.DIAMOND:
			pts.append(c + Vector2(0, -r))
			pts.append(c + Vector2(r * 0.72, 0))
			pts.append(c + Vector2(0, r))
			pts.append(c + Vector2(-r * 0.72, 0))
		_:
			for i in 10:
				var rr := r if i % 2 == 0 else r * 0.45
				pts.append(c + Vector2.from_angle(-PI / 2 + TAU * i / 10.0) * rr)
	return pts


static func draw_shape(ci: CanvasItem, shape: int, c: Vector2, r: float) -> void:
	var pts := shape_points(shape, c, r)
	ci.draw_colored_polygon(pts, SHAPE_COLORS[shape])
	var ring := pts.duplicate()
	ring.append(pts[0])
	ci.draw_polyline(ring, Palette.BORDER_INK, 1.5, true)


## A card filling `rect`, raised and outlined in blue when it is in the set
## that a trade would hand in.
static func draw_card(ci: CanvasItem, rect: Rect2, shape: int, marked: bool = false) -> void:
	ci.draw_rect(rect, CARD_BG)
	ci.draw_rect(rect, Palette.CHIP_ON if marked else Palette.BORDER_INK, false,
		3.0 if marked else 2.0)
	draw_shape(ci, shape, rect.get_center(), minf(rect.size.x, rect.size.y) * 0.36)
