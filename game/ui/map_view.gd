## The board: polygons, garrisons, and the pan/zoom camera over them.
##
## Everything is painted in a single _draw() rather than as forty-two nodes. The
## map moves by transforming points on the way out, which keeps one source of
## truth for the camera and lets the army badges stay a fixed size while the
## territories under them scale - the behaviour the design specifies.
class_name MapView
extends Control

signal territory_tapped(id: String)
signal background_tapped

## Zoom limits, matching the design.
const MIN_SCALE := 0.30
const MAX_SCALE := 2.60

## Pointer travel, in pixels, past which a press is a drag and not a tap.
const TAP_SLOP := 4.0

const BADGE_RADIUS := 10.5

## The player map behind the territories, and where it lands in world space.
## The rect was fitted by eye so each painted continent sits under its block
## of territories. The art carries its own ocean, so it is dimmed rather than
## keyed, to keep the seat colours and garrison badges readable on top.
const MAP_ART := preload("res://assets/player_map.webp")
const MAP_ART_RECT := Rect2(39.0, 30.0, 900.0, 568.0)
const MAP_ART_TINT := Color(1.0, 1.0, 1.0, 0.55)

var state: GameState
var selected := ""
var source := ""
var show_adjacency := false

var view_scale := 0.5
var view_offset := Vector2.ZERO

var _bg: GradientTexture2D
var _pressing := false
var _press_pos := Vector2.ZERO
var _travel := 0.0
var _dash_phase := 0.0
var _rings: Array = []          ## {pos, color, t}
var _touches := {}              ## finger index -> position, for pinch
var _pinch_start := 0.0
var _pinch_scale := 1.0
## Once the player pans or zooms, stop reframing the board out from under them.
var _user_moved := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	var g := Gradient.new()
	g.set_color(0, Palette.MAP_INNER)
	g.set_color(1, Palette.MAP_OUTER)
	_bg = GradientTexture2D.new()
	_bg.gradient = g
	_bg.fill = GradientTexture2D.FILL_RADIAL
	# The design's radial-gradient(120% 90% at 30% 20%).
	_bg.fill_from = Vector2(0.3, 0.2)
	_bg.fill_to = Vector2(1.3, 1.0)
	_bg.width = 192
	_bg.height = 192
	resized.connect(_on_resized)
	set_process(true)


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


func world_bounds() -> Rect2:
	var r := Rect2()
	var first := true
	for t in World.all():
		for p in (t["poly"] as PackedVector2Array):
			if first:
				r = Rect2(p, Vector2.ZERO)
				first = false
			else:
				r = r.expand(p)
	return r


## Frame the whole board with a little breathing room. Used on launch and by the
## FIT control, so neither depends on hardcoded offsets that break at other
## window sizes.
func fit_view() -> void:
	if size.x < 2.0 or size.y < 2.0:
		return
	var b := world_bounds().grow(16.0)
	var s: float = minf(size.x / b.size.x, size.y / b.size.y)
	view_scale = clampf(s, MIN_SCALE, MAX_SCALE)
	view_offset = size * 0.5 - (b.position + b.size * 0.5) * view_scale
	_user_moved = false
	queue_redraw()


func zoom_by(factor: float, anchor: Vector2 = Vector2.INF) -> void:
	if anchor == Vector2.INF:
		anchor = size * 0.5
	var next: float = clampf(view_scale * factor, MIN_SCALE, MAX_SCALE)
	# Keep the world point under the anchor pinned while the scale changes.
	view_offset = anchor - (anchor - view_offset) * (next / view_scale)
	view_scale = next
	_user_moved = true
	queue_redraw()


## Badges hold a near-constant screen size, but shrink a little when the board
## is zoomed right out so forty-two of them do not merge into one blob.
func badge_radius() -> float:
	return clampf(BADGE_RADIUS * view_scale / 0.62, 7.0, 11.5)


func ping(world_pos: Vector2, color: Color) -> void:
	_rings.append({"pos": world_pos, "color": color, "t": 0.0})


func territory_at(local_pos: Vector2) -> String:
	var w := to_world(local_pos)
	for t in World.all():
		if Geometry2D.is_point_in_polygon(w, t["poly"]):
			return t["id"]
	return ""


# --- input -------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_by(1.08, mb.position)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_by(0.92, mb.position)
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
			_user_moved = true
			view_offset += mm.relative
			queue_redraw()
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
			var spread := _touch_spread()
			if _pinch_start > 1.0:
				var target: float = clampf(
					_pinch_scale * (spread / _pinch_start), MIN_SCALE, MAX_SCALE
				)
				var mid := _touch_midpoint()
				view_offset = mid - (mid - view_offset) * (target / view_scale)
				view_scale = target
				_user_moved = true
				queue_redraw()
		else:
			_travel += sd.relative.length()
			if _travel > TAP_SLOP:
				_user_moved = true
				view_offset += sd.relative
				queue_redraw()
		accept_event()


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
	var dirty := false
	if source != "" and selected != "":
		_dash_phase = fmod(_dash_phase + delta * 26.0, 24.0)
		dirty = true
	if not _rings.is_empty():
		for r in _rings:
			r["t"] += delta
		_rings = _rings.filter(func(r): return r["t"] < 0.52)
		dirty = true
	if dirty:
		queue_redraw()


# --- painting ----------------------------------------------------------------

func _draw() -> void:
	draw_texture_rect(_bg, Rect2(Vector2.ZERO, size), false)
	if state == null:
		return
	_draw_grid()
	draw_texture_rect(
		MAP_ART,
		Rect2(to_screen(MAP_ART_RECT.position), MAP_ART_RECT.size * view_scale),
		false, MAP_ART_TINT
	)
	_draw_links()
	_draw_territories()
	_draw_arrow()
	_draw_rings()
	_draw_labels()
	_draw_badges()


func _draw_grid() -> void:
	# The faint graticule behind the continents.
	for i in range(0, 11):
		var x := to_screen(Vector2(i * 100.0, 0.0)).x
		if x > -2.0 and x < size.x + 2.0:
			draw_line(Vector2(x, 0), Vector2(x, size.y), Palette.GRID, 1.0)
	for j in range(0, 9):
		var y := to_screen(Vector2(0.0, j * 80.0)).y
		if y > -2.0 and y < size.y + 2.0:
			draw_line(Vector2(0, y), Vector2(size.x, y), Palette.GRID, 1.0)


func _highlights() -> Dictionary:
	## Neighbours of the mustered territory that are legal to act on.
	var out := {}
	if source == "":
		return out
	var seat: int = state.current
	for n in World.neighbours(source):
		if state.phase == GameState.PHASE_ATTACK and state.owner[n] != seat:
			out[n] = true
		elif state.phase == GameState.PHASE_FORTIFY and state.owner[n] == seat:
			out[n] = true
	return out


func _draw_links() -> void:
	if show_adjacency:
		var seen := {}
		for a in World.ADJACENCY:
			for b in World.ADJACENCY[a]:
				var key: String = a + "|" + b if a < b else b + "|" + a
				if seen.has(key):
					continue
				seen[key] = true
				draw_line(
					to_screen(World.centroid(a)), to_screen(World.centroid(b)),
					Color("#2a2d44"), 1.0
				)
	if source != "":
		for n in World.neighbours(source):
			_dashed(
				to_screen(World.centroid(source)), to_screen(World.centroid(n)),
				Palette.with_alpha(Palette.ACCENT_400, 0.35), 1.2, 4.0, 4.0, 0.0
			)


func _draw_territories() -> void:
	var hi := _highlights()
	var seat: int = state.current
	for t in World.all():
		var id: String = t["id"]
		var owner_seat: int = state.owner[id]
		var pts := PackedVector2Array()
		for p in (t["poly"] as PackedVector2Array):
			pts.append(to_screen(p))

		var is_sel := id == selected
		var is_src := id == source
		var is_hi: bool = hi.has(id)
		var deployable: bool = (
			(state.pool > 0 and owner_seat == seat
				and (state.phase == GameState.PHASE_DEPLOY or state.phase == GameState.PHASE_ATTACK))
			or (state.phase == GameState.PHASE_CLAIM and owner_seat == GameState.UNCLAIMED)
			or (state.phase == GameState.PHASE_PLACE and owner_seat == seat)
		)

		var fill: Color
		if is_hi:
			fill = Palette.with_alpha(Palette.ACCENT_300, 0.20)
		elif deployable or is_sel or is_src:
			fill = Palette.seat_fill(owner_seat)
		else:
			fill = Palette.seat_dim(owner_seat)

		var stroke: Color
		var width: float
		if is_src:
			stroke = Palette.ACCENT_300
			width = 2.4
		elif is_sel:
			stroke = Palette.seat_color(owner_seat)
			width = 1.8
		elif is_hi:
			stroke = Palette.ACCENT_400
			width = 1.8
		else:
			stroke = Palette.seat_color(owner_seat)
			width = 0.9

		draw_colored_polygon(pts, fill)
		var ring := pts.duplicate()
		ring.append(pts[0])
		draw_polyline(ring, stroke, width, true)


func _draw_arrow() -> void:
	if source == "" or selected == "" or selected == source:
		return
	if not World.are_adjacent(source, selected):
		return
	_dashed(
		to_screen(World.centroid(source)), to_screen(World.centroid(selected)),
		Palette.ACCENT_300, 2.0, 7.0, 5.0, _dash_phase
	)


func _draw_rings() -> void:
	for r in _rings:
		var k: float = clampf(r["t"] / 0.52, 0.0, 1.0)
		var radius: float = lerpf(11.0, 36.0, k)
		var col: Color = r["color"]
		draw_arc(
			to_screen(r["pos"]), radius, 0.0, TAU, 32,
			Color(col.r, col.g, col.b, (1.0 - k) * 0.8), 2.0, true
		)


func _draw_labels() -> void:
	var f := Kit.tracked("medium", 1.6)
	for l in World.LABELS:
		var p := to_screen(Vector2(float(l["x"]), float(l["y"])))
		if p.x < -80.0 or p.x > size.x + 80.0 or p.y < -20.0 or p.y > size.y + 20.0:
			continue
		var text: String = l["text"]
		var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		draw_string(
			f, p - Vector2(w * 0.5, -3.0), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Palette.LABEL_INK
		)


## Garrison counts. Deliberately drawn at a fixed pixel size so they stay
## readable at every zoom level, exactly as the design keeps them at 21px.
func _draw_badges() -> void:
	var f := Kit.font("semibold")
	var r := badge_radius()
	var pt := int(round(clampf(r * 1.15, 9.0, 13.0)))
	for t in World.all():
		var id: String = t["id"]
		var c := to_screen(t["centroid"])
		if c.x < -20.0 or c.x > size.x + 20.0 or c.y < -20.0 or c.y > size.y + 20.0:
			continue
		var seat: int = state.owner[id]
		# Nothing to count on an empty territory during the claiming round.
		if seat == GameState.UNCLAIMED:
			continue
		draw_circle(c, r, Palette.BG)
		draw_arc(c, r, 0.0, TAU, 24, Palette.seat_color(seat), 1.3, true)
		var text := str(int(state.armies[id]))
		var m := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pt)
		draw_string(
			f, c + Vector2(-m.x * 0.5, m.y * 0.34), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, pt,
			Palette.ACCENT_200 if seat == state.current else Palette.TEXT_BRIGHT
		)


func _dashed(
	from: Vector2, to: Vector2, color: Color, width: float,
	dash: float, gap: float, phase: float
) -> void:
	var span := from.distance_to(to)
	if span < 0.5:
		return
	var dir := (to - from) / span
	var step := dash + gap
	var pos := -fmod(phase, step)
	while pos < span:
		var a: float = maxf(pos, 0.0)
		var b: float = minf(pos + dash, span)
		if b > a:
			draw_line(from + dir * a, from + dir * b, color, width, true)
		pos += step
