## Dev tool. Derives the six player colors from the Nocturne accent.
##
## Nocturne is a single-hue purple system - it only ever needed three players.
## To get six that are actually tellable apart, we keep the accent's own OKLCH
## lightness and chroma (the styles.css comments show the system is tuned in
## OKLCH, holding L 0.660 / C 0.125) and rotate the hue in even steps. Same
## perceived weight, six different families.
##
## Run: godot --headless --path game --script res://dev/derive_palette.gd
extends SceneTree


func _srgb_encode(c: float) -> float:
	c = clampf(c, 0.0, 1.0)
	return 12.92 * c if c <= 0.0031308 else 1.055 * pow(c, 1.0 / 2.4) - 0.055


func _srgb_decode(c: float) -> float:
	return c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)


func oklch_to_color(L: float, C: float, H: float) -> Color:
	var h := deg_to_rad(H)
	var a := C * cos(h)
	var b := C * sin(h)
	var l_ := L + 0.3963377774 * a + 0.2158037573 * b
	var m_ := L - 0.1055613458 * a - 0.0638541728 * b
	var s_ := L - 0.0894841775 * a - 1.2914855480 * b
	var l := l_ * l_ * l_
	var m := m_ * m_ * m_
	var s := s_ * s_ * s_
	var r := 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
	var g := -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
	var bb := -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
	return Color(_srgb_encode(r), _srgb_encode(g), _srgb_encode(bb))


func color_to_oklch(col: Color) -> Vector3:
	var r := _srgb_decode(col.r)
	var g := _srgb_decode(col.g)
	var b := _srgb_decode(col.b)
	var l := pow(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b, 1.0 / 3.0)
	var m := pow(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b, 1.0 / 3.0)
	var s := pow(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b, 1.0 / 3.0)
	var L := 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
	var A := 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
	var B := 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
	var hue := rad_to_deg(atan2(B, A))
	if hue < 0.0:
		hue += 360.0
	return Vector3(L, sqrt(A * A + B * B), hue)


func _initialize() -> void:
	var anchor := Color("#9184d9")
	var lch := color_to_oklch(anchor)
	print("anchor #9184d9 -> L=%.3f C=%.3f H=%.1f" % [lch.x, lch.y, lch.z])
	print("")
	var names := ["Rook", "Vespa", "Marlowe", "Quill", "Sable", "Wren"]
	for i in names.size():
		var h: float = fmod(lch.z + i * 60.0, 360.0)
		var c := oklch_to_color(lch.x, lch.y, h)
		print("%-8s H=%5.1f  #%s" % [names[i], h, c.to_html(false)])
	quit()
