## Small widget factory so the Nocturne tokens live in one place.
##
## The design leans on CSS features Godot has no direct equivalent for -
## letter-spacing especially - so those are rebuilt here with FontVariation
## glyph spacing rather than approximated with padding.
class_name Kit
extends RefCounted

const REGULAR := "res://fonts/Inter-Regular.ttf"
const MEDIUM := "res://fonts/Inter-Medium.ttf"
const SEMIBOLD := "res://fonts/Inter-SemiBold.ttf"

static var _cache := {}


static func font(weight: String = "regular") -> Font:
	if _cache.has(weight):
		return _cache[weight]
	var path := REGULAR
	match weight:
		"medium":
			path = MEDIUM
		"semibold":
			path = SEMIBOLD
	var f: Font
	if ResourceLoader.exists(path):
		f = load(path)
	else:
		# Inter is a nicety, not a dependency - never let a missing font stop a build.
		f = ThemeDB.fallback_font
	_cache[weight] = f
	return f


## Inter with extra space between glyphs, standing in for CSS letter-spacing.
static func tracked(weight: String, px: float) -> Font:
	var key := "%s@%.2f" % [weight, px]
	if _cache.has(key):
		return _cache[key]
	var fv := FontVariation.new()
	fv.base_font = font(weight)
	fv.spacing_glyph = int(round(px))
	_cache[key] = fv
	return fv


static func label(
	text: String, size: int, color: Color, weight: String = "regular", track: float = 0.0
) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", tracked(weight, track) if track > 0.0 else font(weight))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


## The small uppercase kickers the design uses above titles.
static func kicker(text: String, color: Color = Palette.TEXT_DIM) -> Label:
	return label(text.to_upper(), 10, color, "regular", 1.4)


static func flat(
	bg: Color, border: Color = Color(0, 0, 0, 0), radius: int = Palette.RADIUS_MD, width: int = 1
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	if border.a > 0.0:
		sb.set_border_width_all(width)
		sb.border_color = border
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	return sb


## Reproduces .btn / .btn-primary / .btn-secondary / .btn-ghost from styles.css:
## transparent ground, hairline border, tinted on hover and press.
static func button(text: String, variant: String = "primary") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", font("medium"))
	b.add_theme_font_size_override("font_size", 14)

	var ink := Palette.ACCENT
	var edge := Palette.ACCENT
	match variant:
		"secondary":
			ink = Palette.TEXT
			edge = Palette.BORDER_MID
		"ghost":
			ink = Palette.ACCENT
			edge = Color(0, 0, 0, 0)

	b.add_theme_color_override("font_color", ink)
	b.add_theme_color_override("font_hover_color", ink)
	b.add_theme_color_override("font_pressed_color", ink)
	b.add_theme_color_override("font_focus_color", ink)
	b.add_theme_color_override("font_disabled_color", Color(ink.r, ink.g, ink.b, 0.45))

	b.add_theme_stylebox_override("normal", flat(Color(0, 0, 0, 0), edge))
	b.add_theme_stylebox_override("hover", flat(Palette.with_alpha(ink, 0.12), edge))
	b.add_theme_stylebox_override("pressed", flat(Palette.with_alpha(ink, 0.22), edge))
	b.add_theme_stylebox_override("focus", flat(Color(0, 0, 0, 0), edge))
	var off := flat(Color(0, 0, 0, 0), Palette.with_alpha(edge, 0.45))
	b.add_theme_stylebox_override("disabled", off)
	return b


## A rounded panel with a hairline edge - cards, sheets, the combat dialog.
static func panel(
	bg: Color, border: Color, radius: int = Palette.RADIUS_LG, pad: int = 12
) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(1)
	sb.border_color = border
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	p.add_theme_stylebox_override("panel", sb)
	return p


static func spacer(h: float = 0.0, w: float = 0.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	if h <= 0.0 and w <= 0.0:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


static func vbox(gap: int = 0) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	return v


static func hbox(gap: int = 0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	return h
