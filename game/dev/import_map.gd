## Dev tool. Turns the Risk board SVG into the board data the game draws.
##
## Source: "Risk board.svg" by Gr0gmint, Wikimedia Commons, CC BY-SA 3.0
## (https://commons.wikimedia.org/wiki/File:Risk_board.svg). The output,
## data/board.json, is a derivative and is shared under the same licence.
##
## The SVG keeps one named path per territory in its "countries" layer and the
## dotted sea routes in its "flightpaths" layer. This flattens the curves into
## polygons, finds a spot well inside each territory for its army circle, and
## writes it all out in the SVG's own coordinates.
##
## Run: godot --headless --path game --script res://dev/import_map.gd -- <svg>
extends SceneTree

const OUT := "res://data/board.json"
const CURVE_STEPS := 5

## SVG path id -> our territory id.
const IDS := {
	"alaska": "alaska", "northwest_territory": "nwt", "greenland": "greenland",
	"alberta": "alberta", "ontario": "ontario", "quebec": "quebec",
	"western_united_states": "wus", "eastern_united_states": "eus",
	"central_america": "camerica", "venezuela": "venezuela", "peru": "peru",
	"brazil": "brazil", "argentina": "argentina", "iceland": "iceland",
	"great_britain": "gb", "scandinavia": "scandinavia", "northern_europe": "neurope",
	"ukraine": "ukraine", "western_europe": "weurope", "southern_europe": "seurope",
	"north_africa": "nafrica", "egypt": "egypt", "east_africa": "eafrica",
	"congo": "congo", "south_africa": "safrica", "madagascar": "madagascar",
	"ural": "ural", "siberia": "siberia", "yakursk": "yakutsk", "kamchatka": "kamchatka",
	"irkutsk": "irkutsk", "mongolia": "mongolia", "japan": "japan",
	"afghanistan": "afghanistan", "china": "china", "middle_east": "meast",
	"india": "india", "siam": "siam", "indonesia": "indonesia", "new_guinea": "newguinea",
	"western_australia": "waustralia", "eastern_australia": "eaustralia",
}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <path to Risk_board.svg>")
		quit(1)
		return
	var parser := XMLParser.new()
	if parser.open(args[0]) != OK:
		push_error("cannot open %s" % args[0])
		quit(1)
		return

	var width := 0.0
	var height := 0.0
	var layer := ""
	var shift := Vector2.ZERO
	var depth := 0
	var layer_depth := -1
	var territories := {}
	var flights: Array = []

	while parser.read() == OK:
		var kind := parser.get_node_type()
		if kind == XMLParser.NODE_ELEMENT:
			var tag := parser.get_node_name()
			var empty := parser.is_empty()
			if tag == "svg":
				width = float(parser.get_named_attribute_value_safe("width"))
				height = float(parser.get_named_attribute_value_safe("height"))
			elif tag == "g" and parser.get_named_attribute_value_safe("inkscape:groupmode") == "layer":
				layer = parser.get_named_attribute_value_safe("inkscape:label")
				shift = _translate(parser.get_named_attribute_value_safe("transform"))
				layer_depth = depth
			elif tag == "path" and layer != "":
				var d := parser.get_named_attribute_value_safe("d")
				var id := parser.get_named_attribute_value_safe("id")
				var arc := parser.get_named_attribute_value_safe("sodipodi:type") == "arc"
				if layer == "countries" and IDS.has(id):
					territories[IDS[id]] = _clean(_path_polys(d, shift))
				elif layer == "flightpaths" and not arc:
					var pts: Array = _path_polys(d, shift, false)
					if not pts.is_empty() and (pts[0] as PackedVector2Array).size() >= 2:
						var line: PackedVector2Array = pts[0]
						flights.append([line[0], line[line.size() - 1]])
			if tag == "g" and not empty:
				depth += 1
		elif kind == XMLParser.NODE_ELEMENT_END and parser.get_node_name() == "g":
			depth -= 1
			if depth == layer_depth:
				layer = ""
				layer_depth = -1

	var missing: Array = []
	for svg_id in IDS:
		if not territories.has(IDS[svg_id]):
			missing.append(svg_id)
	if not missing.is_empty():
		push_error("territories missing from the SVG: %s" % str(missing))
		quit(1)
		return

	var out := {
		"source": "Risk board.svg by Gr0gmint, Wikimedia Commons, CC BY-SA 3.0",
		"size": [snappedf(width, 0.1), snappedf(height, 0.1)],
		"territories": {},
		"flights": [],
	}
	var total_pts := 0
	for id in territories:
		var polys: Array = territories[id]
		var flat_polys: Array = []
		for p in polys:
			var flat: Array = []
			for v in (p as PackedVector2Array):
				flat.append(snappedf(v.x, 0.1))
				flat.append(snappedf(v.y, 0.1))
			flat_polys.append(flat)
			total_pts += (p as PackedVector2Array).size()
		out["territories"][id] = {"polys": flat_polys, "anchor": _anchor(polys)}
	for f in flights:
		out["flights"].append([
			snappedf(f[0].x, 0.1), snappedf(f[0].y, 0.1),
			snappedf(f[1].x, 0.1), snappedf(f[1].y, 0.1),
		])

	var file := FileAccess.open(OUT, FileAccess.WRITE)
	file.store_string(JSON.stringify(out))
	file.close()
	print("wrote %s: %d territories, %d points, %d sea routes, %.0f x %.0f"
		% [OUT, territories.size(), total_pts, flights.size(), width, height])
	quit(0)


## Make every piece something a triangulator will accept: drop repeated
## points, and let Clipper untangle any outline that crosses itself (a union
## with nothing returns the same area as clean, simple polygons).
func _clean(polys: Array) -> Array:
	var out: Array = []
	for p in polys:
		# Round to the precision the file stores first, so every check below
		# runs on exactly the points the game will load.
		var tidy := PackedVector2Array()
		for raw in (p as PackedVector2Array):
			var v := Vector2(snappedf(raw.x, 0.1), snappedf(raw.y, 0.1))
			if tidy.is_empty() or tidy[tidy.size() - 1].distance_to(v) > 0.05:
				tidy.append(v)
		if tidy.size() > 3 and tidy[0].distance_to(tidy[tidy.size() - 1]) <= 0.05:
			tidy.remove_at(tidy.size() - 1)
		if tidy.size() < 3:
			continue
		if not Geometry2D.triangulate_polygon(tidy).is_empty():
			out.append(tidy)
			continue
		var pieces: Array = []
		for piece in Geometry2D.merge_polygons(tidy, PackedVector2Array()):
			var snapped := PackedVector2Array()
			for raw in (piece as PackedVector2Array):
				var v := Vector2(snappedf(raw.x, 0.1), snappedf(raw.y, 0.1))
				if snapped.is_empty() or snapped[snapped.size() - 1].distance_to(v) > 0.05:
					snapped.append(v)
			pieces.append(snapped)
		var kept := 0
		var biggest := PackedVector2Array()
		for piece in pieces:
			if absf(_area(piece)) > absf(_area(biggest)):
				biggest = piece
			# Clipper hands back holes as clockwise pieces; only the rest is land.
			if Geometry2D.is_polygon_clockwise(piece) or (piece as PackedVector2Array).size() < 3:
				continue
			out.append(piece)
			kept += 1
		if kept == 0 and biggest.size() >= 3:
			out.append(biggest)
	# Anything still refused gets its outline simplified a hair at a time - far
	# below what shows on screen - until it triangulates.
	for i in out.size():
		var tol := 0.05
		while Geometry2D.triangulate_polygon(out[i]).is_empty() and tol < 2.0:
			out[i] = _simplify(out[i], tol)
			tol *= 1.6
		if Geometry2D.triangulate_polygon(out[i]).is_empty():
			push_warning("a piece still will not triangulate (%d points)" % out[i].size())
	return out


## Ramer-Douglas-Peucker on a closed ring: drop points that sit within `tol`
## of the line between their neighbours.
func _simplify(poly: PackedVector2Array, tol: float) -> PackedVector2Array:
	if poly.size() < 5:
		return poly
	# Split the ring at its first point and the point furthest from it.
	var far := 0
	var far_d := -1.0
	for i in poly.size():
		var d := poly[0].distance_to(poly[i])
		if d > far_d:
			far_d = d
			far = i
	var a := _rdp(poly.slice(0, far + 1), tol)
	var tail := poly.slice(far)
	tail.append(poly[0])
	var b := _rdp(tail, tol)
	var out := a.slice(0, a.size() - 1)
	out.append_array(b.slice(0, b.size() - 1))
	return out


func _rdp(pts: PackedVector2Array, tol: float) -> PackedVector2Array:
	if pts.size() < 3:
		return pts
	var first := pts[0]
	var last := pts[pts.size() - 1]
	var idx := 0
	var best := -1.0
	for i in range(1, pts.size() - 1):
		var d := pts[i].distance_to(Geometry2D.get_closest_point_to_segment(pts[i], first, last))
		if d > best:
			best = d
			idx = i
	if best <= tol:
		return PackedVector2Array([first, last])
	var left := _rdp(pts.slice(0, idx + 1), tol)
	var right := _rdp(pts.slice(idx), tol)
	var out := left.slice(0, left.size() - 1)
	out.append_array(right)
	return out


func _translate(t: String) -> Vector2:
	if not t.begins_with("translate("):
		return Vector2.ZERO
	var nums := t.trim_prefix("translate(").trim_suffix(")").replace(",", " ").split(" ", false)
	return Vector2(float(nums[0]), float(nums[1]) if nums.size() > 1 else 0.0)


## Split path data into commands and numbers ("M10-5.5.5" -> M, 10, -5.5, .5).
func _tokens(d: String) -> Array:
	var out: Array = []
	var re := RegEx.new()
	re.compile("[MmLlHhVvCcSsQqTtAaZz]|[-+]?(?:\\d+\\.?\\d*|\\.\\d+)(?:[eE][-+]?\\d+)?")
	for m in re.search_all(d):
		out.append(m.get_string())
	return out


## Every subpath as a polygon (or an open polyline when `closed_only` is off).
func _path_polys(d: String, shift: Vector2, closed_only: bool = true) -> Array:
	var toks := _tokens(d)
	var polys: Array = []
	var cur := PackedVector2Array()
	var pos := Vector2.ZERO
	var start := Vector2.ZERO
	var last_ctrl := Vector2.ZERO
	var cmd := ""
	var i := 0
	while i < toks.size():
		var t: String = toks[i]
		if t.length() == 1 and "MmLlHhVvCcSsQqTtAaZz".contains(t):
			cmd = t
			i += 1
			if cmd == "Z" or cmd == "z":
				if cur.size() >= 3:
					polys.append(cur)
				cur = PackedVector2Array()
				pos = start
				continue
		var rel := cmd == cmd.to_lower()
		var base := pos if rel else Vector2.ZERO
		match cmd.to_upper():
			"M":
				if cur.size() >= (3 if closed_only else 2):
					polys.append(cur)
				pos = base + Vector2(float(toks[i]), float(toks[i + 1]))
				i += 2
				start = pos
				cur = PackedVector2Array([pos + shift])
				# Coordinates after a moveto are implicit linetos.
				cmd = "l" if rel else "L"
			"L":
				pos = base + Vector2(float(toks[i]), float(toks[i + 1]))
				i += 2
				cur.append(pos + shift)
			"H":
				pos = Vector2((pos.x if rel else 0.0) + float(toks[i]), pos.y)
				i += 1
				cur.append(pos + shift)
			"V":
				pos = Vector2(pos.x, (pos.y if rel else 0.0) + float(toks[i]))
				i += 1
				cur.append(pos + shift)
			"C":
				var c1 := base + Vector2(float(toks[i]), float(toks[i + 1]))
				var c2 := base + Vector2(float(toks[i + 2]), float(toks[i + 3]))
				var to := base + Vector2(float(toks[i + 4]), float(toks[i + 5]))
				i += 6
				_cubic(cur, pos, c1, c2, to, shift)
				last_ctrl = c2
				pos = to
			"S":
				var c1 := pos * 2.0 - last_ctrl
				var c2 := base + Vector2(float(toks[i]), float(toks[i + 1]))
				var to := base + Vector2(float(toks[i + 2]), float(toks[i + 3]))
				i += 4
				_cubic(cur, pos, c1, c2, to, shift)
				last_ctrl = c2
				pos = to
			"Q":
				var c := base + Vector2(float(toks[i]), float(toks[i + 1]))
				var to := base + Vector2(float(toks[i + 2]), float(toks[i + 3]))
				i += 4
				_cubic(cur, pos, pos.lerp(c, 2.0 / 3.0), to.lerp(c, 2.0 / 3.0), to, shift)
				last_ctrl = c
				pos = to
			"T":
				var to := base + Vector2(float(toks[i]), float(toks[i + 1]))
				i += 2
				cur.append(to + shift)
				pos = to
			"A":
				# Arcs only draw the little route dots; their endpoint is enough.
				var to := base + Vector2(float(toks[i + 5]), float(toks[i + 6]))
				i += 7
				cur.append(to + shift)
				pos = to
			_:
				i += 1
		if not "CcSsQq".contains(cmd):
			last_ctrl = pos
	if cur.size() >= (3 if closed_only else 2):
		polys.append(cur)
	return polys


func _cubic(
	out: PackedVector2Array, a: Vector2, b: Vector2, c: Vector2, d: Vector2, shift: Vector2
) -> void:
	for s in range(1, CURVE_STEPS + 1):
		var t := float(s) / CURVE_STEPS
		var u := 1.0 - t
		out.append(a * u * u * u + b * 3.0 * u * u * t + c * 3.0 * u * t * t + d * t * t * t + shift)


## Where the army circle goes: the point of the largest piece that sits
## furthest from any edge, so it never lands on a border or in the sea.
func _anchor(polys: Array) -> Array:
	var big: PackedVector2Array = polys[0]
	var big_area := 0.0
	for p in polys:
		var a := absf(_area(p))
		if a > big_area:
			big_area = a
			big = p
	var lo := big[0]
	var hi := big[0]
	for v in big:
		lo = Vector2(minf(lo.x, v.x), minf(lo.y, v.y))
		hi = Vector2(maxf(hi.x, v.x), maxf(hi.y, v.y))
	var best := (lo + hi) * 0.5
	var best_d := -1.0
	var step := maxf(0.5, minf(hi.x - lo.x, hi.y - lo.y) / 40.0)
	var y := lo.y
	while y <= hi.y:
		var x := lo.x
		while x <= hi.x:
			var q := Vector2(x, y)
			if Geometry2D.is_point_in_polygon(q, big):
				var dist := _edge_distance(q, big)
				if dist > best_d:
					best_d = dist
					best = q
			x += step
		y += step
	return [snappedf(best.x, 0.1), snappedf(best.y, 0.1)]


func _edge_distance(q: Vector2, poly: PackedVector2Array) -> float:
	var best := INF
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		best = minf(best, q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b)))
	return best


func _area(p: PackedVector2Array) -> float:
	var s := 0.0
	for i in p.size():
		var a := p[i]
		var b := p[(i + 1) % p.size()]
		s += a.x * b.y - b.x * a.y
	return s * 0.5
