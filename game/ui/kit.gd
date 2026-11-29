## Small widget factory so the look lives in one place.
##
## One plain sans-serif family (Libre Franklin, a variable font, so each weight
## is a FontVariation on the one file) and flat chip buttons like Landrule's.
class_name Kit
extends RefCounted

const SANS := "res://fonts/LibreFranklin.ttf"

const WEIGHTS := {
	"regular": 400,
	"medium": 500,
	"semibold": 600,
	"bold": 700,
}

static var _cache := {}


static func font(weight: String = "regular") -> Font:
	if _cache.has(weight):
		return _cache[weight]
	var f: Font
	if ResourceLoader.exists(SANS):
		var fv := FontVariation.new()
		fv.base_font = load(SANS)
		var tag := TextServerManager.get_primary_interface().name_to_tag("wght")
		fv.variation_opentype = {tag: WEIGHTS.get(weight, 400)}
		f = fv
	else:
		# The face is a nicety, not a dependency - never let it stop a build.
		f = ThemeDB.fallback_font
	_cache[weight] = f
	return f


static func label(text: String, size: int, color: Color, weight: String = "regular") -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(weight))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


static func flat(bg: Color, radius: int = 3) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


## A Landrule chip: light blue when it can be pressed, bright blue when it is
## the choice in force, dark grey when there is nothing to do.
static func chip(text: String, on: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 46)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_text = true
	b.add_theme_font_override("font", font("medium"))
	b.add_theme_font_size_override("font_size", 17)
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(key, Palette.CHIP_TEXT)
	b.add_theme_color_override("font_disabled_color", Color("#9A9A9A"))
	var base := Palette.CHIP_ON if on else Palette.CHIP
	b.add_theme_stylebox_override("normal", flat(base))
	b.add_theme_stylebox_override("hover", flat(base))
	b.add_theme_stylebox_override("pressed", flat(Palette.CHIP_ON))
	b.add_theme_stylebox_override("focus", flat(Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("disabled", flat(Palette.CHIP_OFF))
	return b


static func vbox(gap: int = 0) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	return v


static func hbox(gap: int = 0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	return h
