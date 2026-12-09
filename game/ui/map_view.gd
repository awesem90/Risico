## The board: real territory shapes, heavy borders, and an army circle on each.
##
## The land is triangulated once into a single mesh coloured by continent, so a
## pan or a pinch only redraws it under a new transform. Borders, highlights
## and the army circles are drawn on top each frame; the circles and the lines
## keep a steady on-screen size whatever the zoom.
class_name MapView
extends Control

signal territory_tapped(id: String)
signal background_tapped

## Pointer travel, in pixels, past which a press is a drag and not a tap.
const TAP_SLOP := 6.0
## How far a tap may miss a small island and still count, in screen pixels.
const TAP_REACH := 22.0
## Most you can zoom in, relative to filling the screen's height.
const MAX_ZOOM := 3.5

const BORDER_PX := 1.6
const COAST_PX := 6.0

var state: GameState
var selected := ""
var source := ""
var targets: Dictionary = {}     ## territory id -> true: where you may act to
## Armies drafted onto territories but not yet sent: id -> count. They show in
## the token, with a gold ring so you can see what you have added.
var extra: Dictionary = {}
var viewer := -1                 ## the seat this device plays

var view_scale := 1.0
var view_offset := Vector2.ZERO

var _land: ArrayMesh
var _pressing := false
var _press_pos := Vector2.ZERO
var _travel := 0.0
var _rings: Array = []          ## {pos, color, t}
var _touches := {}              ## finger index -> position, for pinch
var _pinch_start := 0.0
var _pinch_scale := 1.0
var _focus := Vector2.INF       ## map point the view centres on when fitted
## Once the player pans or zooms, stop reframing the board out from under them.
var _user_moved := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_land = _build_land()
	resized.connect(_on_resized)
	set_process(true)


## Every territory's pieces, triangulated once, coloured by continent.
func _build_land() -> ArrayMesh:
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	for t in World.all():
		var col := Palette.continent_color(t["cont"])
		for poly in (t["polys"] as Array):
			var p: PackedVector2Array = poly
			var tris := Geometry2D.triangulate_polygon(p)
			if tris.is_empty():
				# A self-touching outline will not triangulate whole; its convex
				# pieces always will.
				for piece in Geometry2D.decompose_polygon_in_convex(p):
					var pt := Geometry2D.triangulate_polygon(piece)
					for i in pt:
						verts.append((piece as PackedVector2Array)[i])
						colors.append(col)
				continue
			for i in tris:
				verts.append(p[i])
				colors.append(col)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Keep the board framed while the layout is still settling and across window
## resizes - but only until the player takes the camera themselves.
func _on_resized() -> void:
	if not _user_moved and size.x > 1.0:
		fit_view()
	queue_redraw()


# --- camera ------------------------------------------------------------------

func to_screen(p: Vector2) -> Vector2:
	return p * view_scale + view_offset


func to_world(p: Vector2) -> Vector2:
	return (p - view_offset) / view_scale


## The zoom at which the board exactly fills the view's height.
func fill_scale() -> float:
	return size.y / World.board_size().y


## The furthest out you may zoom: the whole board in view.
func min_scale() -> float:
	var b := World.board_size()
	return minf(size.x / b.x, size.y / b.y)


## Fill the screen top to bottom, centred sideways on `focus` (a map point),
## as Landrule opens on your own part of the world.
func fit_view(focus: Vector2 = Vector2.INF) -> void:
	if focus != Vector2.INF:
		_focus = focus
	if size.x < 2.0 or size.y < 2.0:
		return
	view_scale = fill_scale()
	var centre := _focus if _focus != Vector2.INF else World.board_size() * 0.5
	view_offset = size * 0.5 - centre * view_scale
	_clamp_view()
	_user_moved = false
	queue_redraw()


## Keep the board covering the view: no panning off into empty space.
func _clamp_view() -> void:
	var b := World.board_size() * view_scale
	if b.x <= size.x:
		view_offset.x = (size.x - b.x) * 0.5
	else:
		view_offset.x = clampf(view_offset.x, size.x - b.x, 0.0)
	if b.y <= size.y:
		view_offset.y = (size.y - b.y) * 0.5
	else:
		view_offset.y = clampf(view_offset.y, size.y - b.y, 0.0)


func zoom_by(factor: float, anchor: Vector2 = Vector2.INF) -> void:
	if anchor == Vector2.INF:
		anchor = size * 0.5
	_zoom_to(view_scale * factor, anchor)


func _zoom_to(target: float, anchor: Vector2) -> void:
	var next: float = clampf(target, min_scale(), fill_scale() * MAX_ZOOM)
	# Keep the map point under the anchor pinned while the scale changes.
	view_offset = anchor - (anchor - view_offset) * (next / view_scale)
	view_scale = next
	_clamp_view()
	_user_moved = true
	queue_redraw()


func ping(world_pos: Vector2, color: Color) -> void:
	_rings.append({"pos": world_pos, "color": color, "t": 0.0})


## The territory under a point on screen: inside its shape, or failing that
## the nearest army circle within reach, so small islands stay tappable.
func territory_at(local_pos: Vector2) -> String:
	var w := to_world(local_pos)
	for t in World.all():
		for poly in (t["polys"] as Array):
			if Geometry2D.is_point_in_polygon(w, poly):
				return t["id"]
	var best := ""
	var best_d := TAP_REACH
	for t in World.all():
		var d := to_screen(t["centroid"]).distance_to(local_pos)
		if d < best_d:
			best_d = d
			best = t["id"]
	return best


# --- input -------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	# On a phone every touch also arrives as an emulated mouse event. Handling
	# both would count each tap twice, so only real mice go down the mouse path.
	# (-1 is InputEvent.DEVICE_ID_EMULATION, a name Godot 4.2 does not have yet.)
	if event is InputEventMouse and event.device == -1:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_by(1.1, mb.position)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_by(0.9, mb.position)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_pressing = true
				_press_pos = mb.position
				_travel = 0.0
			else:
				if _pressing and _travel <= TAP_SLOP:
					_emit_tap(mb.position)
				_pressing = false
			accept_event()

	elif event is InputEventMouseMotion and _pressing:
		var mm := event as InputEventMouseMotion
		_travel += mm.relative.length()
		if _travel > TAP_SLOP:
			_pan(mm.relative)
		accept_event()

	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touches[st.index] = st.position
			if _touches.size() == 1:
				_press_pos = st.position
				_travel = 0.0
			elif _touches.size() == 2:
				_pinch_start = _touch_spread()
				_pinch_scale = view_scale
		else:
			if _touches.size() == 1 and _travel <= TAP_SLOP:
				_emit_tap(st.position)
			_touches.erase(st.index)
		accept_event()

	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_touches[sd.index] = sd.position
		if _touches.size() >= 2:
			# A pinch can never count as a tap once it is over.
			_travel = INF
			var spread := _touch_spread()
			if _pinch_start > 1.0:
				_zoom_to(_pinch_scale * (spread / _pinch_start), _touch_midpoint())
		else:
			_travel += sd.relative.length()
			if _travel > TAP_SLOP:
				_pan(sd.relative)
		accept_event()


func _pan(by: Vector2) -> void:
	_user_moved = true
	view_offset += by
	_clamp_view()
	queue_redraw()


func _touch_spread() -> float:
	var pts: Array = _touches.values()
	if pts.size() < 2:
		return 0.0
	return (pts[0] as Vector2).distance_to(pts[1] as Vector2)


func _touch_midpoint() -> Vector2:
	var pts: Array = _touches.values()
	if pts.size() < 2:
		return size * 0.5
	return ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5


func _emit_tap(pos: Vector2) -> void:
	var id := territory_at(pos)
	if id == "":
		background_tapped.emit()
	else:
		territory_tapped.emit(id)


func _process(delta: float) -> void:
	if _rings.is_empty():
		return
	for r in _rings:
		r["t"] += delta
	_rings = _rings.filter(func(r): return r["t"] < 0.5)
	queue_redraw()


# --- painting ----------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Palette.SEA)
	if state == null:
		return
	var px := 1.0 / view_scale   ## one screen pixel, in map units

	draw_set_transform(view_offset, 0.0, Vector2(view_scale, view_scale))
	_draw_routes(px)
	# A soft grey halo round every coast, then the land on top of it.
	for t in World.all():
		for poly in (t["polys"] as Array):
			_outline(poly, Palette.COAST, COAST_PX * px)
	draw_mesh(_land, null)
	for t in World.all():
		for poly in (t["polys"] as Array):
			_outline(poly, Palette.BORDER_INK, BORDER_PX * px)
	_draw_highlights(px)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	_draw_rings()
	_draw_armies()


func _outline(poly: PackedVector2Array, color: Color, width: float) -> void:
	var ring := poly.duplicate()
	ring.append(poly[0])
	draw_polyline(ring, color, width, true)


## The dotted lines that join territories across the sea.
func _draw_routes(px: float) -> void:
	for r in World.sea_routes():
		_dotted(r[0], r[1], Palette.ROUTE, 1.6 * px, 3.0 * px, 4.0 * px)


## The territory you act from in white, where you may act to in yellow, and a
## territory you are just looking at in white too.
func _draw_highlights(px: float) -> void:
	for id in targets:
		for poly in World.polygons(id):
			_outline(poly, Palette.BORDER_INK, 6.5 * px)
			_outline(poly, Palette.TARGET, 3.5 * px)
	for id in [selected, source]:
		if id == "":
			continue
		for poly in World.polygons(id):
			_outline(poly, Palette.HILITE, 4.5 * px)
			_outline(poly, Palette.BORDER_INK, 1.4 * px)


func _draw_rings() -> void:
	for r in _rings:
		var k: float = clampf(r["t"] / 0.5, 0.0, 1.0)
		var col: Color = r["color"]
		draw_arc(to_screen(r["pos"]), lerpf(14.0, 40.0, k), 0.0, TAU, 32,
			Color(col.r, col.g, col.b, (1.0 - k)), 3.0, true)


## The army tokens: a coin in the owner's colour with a brass rim, a small
## shadow under it, and the count in a bold serif. They hold one size on
## screen, growing a little as you zoom in.
func army_radius() -> float:
	return clampf(14.0 * sqrt(view_scale / maxf(fill_scale(), 0.01)) + 4.0, 16.0, 27.0)


func _draw_armies() -> void:
	var r := army_radius()
	var f := Kit.font("serif_black")
	var pt := int(round(r * 1.2))
	for t in World.all():
		var id: String = t["id"]
		var seat: int = state.owner[id]
		if seat == GameState.UNCLAIMED:
			continue
		var c := to_screen(t["centroid"])
		if c.x < -r or c.x > size.x + r or c.y < -r or c.y > size.y + r:
			continue
		var col := Palette.seat_color(seat)
		draw_circle(c + Vector2(0, 2), r + 1.0, Palette.SHADOW)
		draw_circle(c, r, Palette.BORDER_INK)
		draw_circle(c, r - 1.2, Palette.RIM)
		draw_circle(c, r - 3.2, col)
		draw_arc(c, r - 3.2, 0.0, TAU, 36, Palette.BORDER_INK.lerp(col, 0.4), 1.0, true)
		var added := int(extra.get(id, 0))
		if added > 0:
			draw_arc(c, r + 3.0, 0.0, TAU, 40, Palette.BORDER_INK, 5.0, true)
			draw_arc(c, r + 3.0, 0.0, TAU, 40, Palette.TARGET, 3.0, true)
		var text := str(int(state.armies[id]) + added)
		# While everyone places in secret, the others' stacks stay hidden.
		if state.phase == GameState.PHASE_SETUP and seat != viewer:
			text = "?"
		var size_pt := pt if text.length() < 3 else int(pt * 0.78)
		var m := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_pt)
		draw_string(f, c + Vector2(-m.x * 0.5, size_pt * 0.36), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size_pt, Palette.text_on(col))
	_draw_marks(r)


## Emoji the conqueror left, perched on the top right of the army token.
func _draw_marks(r: float) -> void:
	var f := emoji_font()
	var pt := int(round(r * 1.5))
	for id in state.marks:
		var c := to_screen(World.centroid(id)) + Vector2(r * 0.85, -r * 0.95)
		if c.x < -r * 2 or c.x > size.x + r * 2 or c.y < -r * 2 or c.y > size.y + r * 2:
			continue
		var e: String = state.marks[id]["e"]
		var m := f.get_string_size(e, HORIZONTAL_ALIGNMENT_LEFT, -1, pt)
		draw_string(f, c + Vector2(-m.x * 0.5, pt * 0.38), e, HORIZONTAL_ALIGNMENT_LEFT, -1, pt)


static var _emoji: Font


## The phone's own colour emoji font.
static func emoji_font() -> Font:
	if _emoji == null:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(["Noto Color Emoji", "Segoe UI Emoji", "Apple Color Emoji", "sans-serif"])
		_emoji = sf
	return _emoji


func _dotted(from: Vector2, to: Vector2, color: Color, width: float, dash: float, gap: float) -> void:
	var span := from.distance_to(to)
	if span < 0.001:
		return
	var dir := (to - from) / span
	var pos := 0.0
	while pos < span:
		draw_line(from + dir * pos, from + dir * minf(pos + dash, span), color, width)
		pos += dash + gap
