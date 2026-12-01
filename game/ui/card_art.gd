## Drawing for the cards: a small parchment card with a troop on it - an
## infantryman, a horse's head for cavalry, or a cannon for artillery - drawn in
## ink, with a coloured strip along the top so the three tell apart at a glance.
## Used by the hand on the map and the Settings screen.
class_name CardArt
extends RefCounted

const TYPE_COLORS := [Color("#3D6DB3"), Color("#C2434F"), Color("#DDA62A")]
const CARD_BG := Color("#FBF6EA")
const INK := Color("#2B2520")


## Points in a unit box (-1..1 each way), placed at `c` and scaled by `s`.
static func _pts(unit: Array, c: Vector2, s: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in unit:
		out.append(c + Vector2(p[0], p[1]) * s)
	return out


static func draw_troop(ci: CanvasItem, kind: int, c: Vector2, s: float) -> void:
	match kind:
		Rules.INFANTRY:
			_infantry(ci, c, s)
		Rules.CAVALRY:
			_cavalry(ci, c, s)
		_:
			_artillery(ci, c, s)


## A standing soldier with a rifle beside him.
static func _infantry(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_circle(c + Vector2(-0.05, -0.68) * s, 0.2 * s, INK)
	# Cap brim.
	ci.draw_colored_polygon(_pts([[-0.3, -0.8], [0.18, -0.8], [0.22, -0.7], [-0.3, -0.7]], c, s), INK)
	ci.draw_colored_polygon(_pts([
		[-0.34, -0.44], [0.24, -0.44], [0.3, 0.2], [-0.38, 0.2],
	], c, s), INK)
	ci.draw_colored_polygon(_pts([[-0.34, 0.18], [-0.1, 0.18], [-0.12, 0.95], [-0.34, 0.95]], c, s), INK)
	ci.draw_colored_polygon(_pts([[0.0, 0.18], [0.26, 0.18], [0.3, 0.95], [0.06, 0.95]], c, s), INK)
	# Rifle, held upright.
	ci.draw_line(c + Vector2(0.48, -0.98) * s, c + Vector2(0.48, 0.55) * s, INK, maxf(2.0, 0.17 * s))
	ci.draw_line(c + Vector2(0.24, -0.2) * s, c + Vector2(0.48, -0.2) * s, INK, maxf(2.0, 0.17 * s))


## A horse's head and neck, like a chess knight, facing left.
static func _cavalry(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_colored_polygon(_pts([
		[0.55, 0.82], [-0.45, 0.82], [-0.3, 0.5], [-0.08, 0.22], [-0.5, 0.12],
		[-0.78, 0.0], [-0.74, -0.26], [-0.28, -0.6], [-0.12, -0.98], [0.04, -0.7],
		[0.36, -0.56], [0.6, -0.08],
	], c, s), INK)
	ci.draw_colored_polygon(_pts([[-0.62, 0.78], [0.66, 0.78], [0.66, 0.98], [-0.62, 0.98]], c, s), INK)
	ci.draw_circle(c + Vector2(-0.3, -0.34) * s, maxf(1.0, 0.09 * s), CARD_BG)


## A field cannon: a long barrel over a spoked wheel.
static func _artillery(ci: CanvasItem, c: Vector2, s: float) -> void:
	var a := c + Vector2(-0.55, 0.42) * s
	var b := c + Vector2(0.9, -0.42) * s
	var n := (b - a).normalized().orthogonal()
	var w0 := 0.27 * s
	var w1 := 0.18 * s
	ci.draw_colored_polygon(PackedVector2Array([a + n * w0, b + n * w1, b - n * w1, a - n * w0]), INK)
	ci.draw_circle(b, w1 * 1.35, INK)                       # muzzle
	var wheel := c + Vector2(-0.2, 0.48) * s
	var r := 0.5 * s
	ci.draw_circle(wheel, r, INK)
	ci.draw_circle(wheel, r * 0.62, CARD_BG)
	for i in 4:
		var d := Vector2.from_angle(PI * i / 4.0) * r * 0.62
		ci.draw_line(wheel - d, wheel + d, INK, maxf(1.0, 0.08 * s))
	ci.draw_circle(wheel, r * 0.2, INK)


## A card filling `rect`, outlined in brass when it is in the set that a trade
## would hand in.
static func draw_card(ci: CanvasItem, rect: Rect2, kind: int, marked: bool = false) -> void:
	ci.draw_rect(rect, CARD_BG)
	var strip := maxf(3.0, rect.size.y * 0.1)
	ci.draw_rect(Rect2(rect.position, Vector2(rect.size.x, strip)), TYPE_COLORS[kind])
	ci.draw_rect(rect, Palette.CHIP_ON if marked else INK, false, 3.0 if marked else 1.5)
	var art := Rect2(rect.position + Vector2(0, strip), rect.size - Vector2(0, strip))
	draw_troop(ci, kind, art.get_center(), minf(art.size.x, art.size.y) * 0.47)
