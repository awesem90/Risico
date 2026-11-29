## Small widget factory so the weekend-magazine tokens live in one place.
##
## Two families, as in the design: Playfair Display for headlines, numbers and
## italic decks, Libre Franklin for everything you operate. Both ship as
## variable fonts, so each weight is a FontVariation on the one file. CSS
## letter-spacing is rebuilt with glyph spacing rather than padding.
class_name Kit
extends RefCounted

const SANS := "res://fonts/LibreFranklin.ttf"
const SERIF := "res://fonts/PlayfairDisplay.ttf"
const SERIF_ITALIC := "res://fonts/PlayfairDisplay-Italic.ttf"

## weight name -> [file, wght axis]
const WEIGHTS := {
	"regular": [SANS, 400],
	"medium": [SANS, 500],
	"semibold": [SANS, 600],
	"bold": [SANS, 700],
	"serif": [SERIF, 700],
	"display": [SERIF, 900],
	"italic": [SERIF_ITALIC, 400],
	"italic_bold": [SERIF_ITALIC, 700],
}

static var _cache := {}


static func font(weight: String = "regular") -> Font:
	if _cache.has(weight):
		return _cache[weight]
	var spec: Array = WEIGHTS.get(weight, WEIGHTS["regular"])
	var f: Font
	if ResourceLoader.exists(spec[0]):
		var fv := FontVariation.new()
		fv.base_font = load(spec[0])
		fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): spec[1]}
		f = fv
	else:
		# The faces are a nicety, not a dependency - never let one stop a build.
		f = ThemeDB.fallback_font
	_cache[weight] = f
	return f


## A face with extra space between glyphs, standing in for CSS letter-spacing.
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


## The small bold uppercase kickers the design sets above headlines.
static func kicker(text: String, color: Color = Palette.TEXT_DIM) -> Label:
	return label(text.to_upper(), 10, color, "bold", 1.5)


static func flat(
	bg: Color, border: Color = Color(0, 0, 0, 0), radius: int = Palette.RADIUS_MD, width: int = 1
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	if border.a > 0.0:
		sb.set_border_width_all(width)
		sb.border_color = border
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	return sb


## The design's three controls: a solid rust pill for the one main action, an
## ink-outlined pill for the rest, and a plain rust link for backing out.
static func button(text: String, variant: String = "primary") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 14)

	var ink := Palette.ACCENT_200
	var fill := Palette.ACCENT
	var edge := Color(0, 0, 0, 0)
	var weight := "bold"
	match variant:
		"secondary":
			ink = Palette.INK
			fill = Color(0, 0, 0, 0)
			edge = Palette.INK
			weight = "semibold"
		"ghost":
			ink = Palette.ACCENT_300
			fill = Color(0, 0, 0, 0)
			weight = "semibold"
	b.add_theme_font_override("font", font(weight))

	b.add_theme_color_override("font_color", ink)
	b.add_theme_color_override("font_hover_color", ink)
	b.add_theme_color_override("font_pressed_color", ink)
	b.add_theme_color_override("font_focus_color", ink)
	var off_ink := Palette.TEXT_FAINT if variant == "primary" else Palette.with_alpha(ink, 0.45)
	b.add_theme_color_override("font_disabled_color", off_ink)

	var pill := 999
	var press := fill.darkened(0.18) if fill.a > 0.0 else Palette.with_alpha(Palette.INK, 0.08)
	b.add_theme_stylebox_override("normal", flat(fill, edge, pill))
	b.add_theme_stylebox_override("hover", flat(fill.darkened(0.08) if fill.a > 0.0 else fill, edge, pill))
	b.add_theme_stylebox_override("pressed", flat(press, edge, pill))
	b.add_theme_stylebox_override("focus", flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), pill))
	# Disabled main actions go to an outlined, greyed pill rather than a faded
	# rust one, so they cannot be mistaken for something to press.
	var off_edge := Palette.TEXT_FAINT if variant != "ghost" else Color(0, 0, 0, 0)
	b.add_theme_stylebox_override("disabled", flat(Color(0, 0, 0, 0), off_edge, pill))
	return b


## A sheet of paper with a heavy ink rule across the top, like a column head.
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


## A sheet: paper, a heavy rule on top, square corners, a soft shadow below.
static func sheet(pad: int = 14) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Palette.PANEL
	sb.border_color = Palette.INK
	sb.border_width_top = Palette.RULE_HEAVY
	sb.shadow_color = Color(0.106, 0.09, 0.075, 0.18)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 2)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	p.add_theme_stylebox_override("panel", sb)
	return p


## A horizontal rule: heavy ink, or the thin tan line between rows.
static func rule(heavy: bool = false) -> ColorRect:
	var r := ColorRect.new()
	r.color = Palette.INK if heavy else Palette.BORDER
	r.custom_minimum_size = Vector2(0, Palette.RULE_HEAVY if heavy else 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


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
