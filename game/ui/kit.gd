## Small widget factory so the look lives in one place.
##
## Two families, both variable fonts: Playfair Display, a sturdy serif for
## headings, buttons and army numbers, and Libre Franklin for small print where
## a serif would get thin. Each weight is a FontVariation on the one file.
class_name Kit
extends RefCounted

const SANS := "res://fonts/LibreFranklin.ttf"
const SERIF := "res://fonts/PlayfairDisplay.ttf"

const WEIGHTS := {
	"regular": 400,
	"medium": 500,
	"semibold": 600,
	"bold": 700,
	"serif": 500,
	"serif_bold": 700,
	"serif_black": 850,
}

static var _cache := {}


static func font(weight: String = "regular") -> Font:
	if _cache.has(weight):
		return _cache[weight]
	var f: Font
	var path := SERIF if weight.begins_with("serif") else SANS
	if ResourceLoader.exists(path):
		var fv := FontVariation.new()
		fv.base_font = load(path)
		var tag := TextServerManager.get_primary_interface().name_to_tag("wght")
		fv.variation_opentype = {tag: WEIGHTS.get(weight, 400)}
		if path == SERIF:
			# Full-height numbers: the default old-style ones dip and shrink.
			var ts := TextServerManager.get_primary_interface()
			fv.opentype_features = {ts.name_to_tag("lnum"): 1}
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


## A raised parchment button with a brass edge; brass when it is the choice in
## force, dark when there is nothing to do. Labels in the bold serif.
static func chip(text: String, on: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 46)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_text = true
	b.add_theme_font_override("font", font("serif_bold"))
	b.add_theme_font_size_override("font_size", 18)
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(key, Palette.CHIP_TEXT)
	b.add_theme_color_override("font_disabled_color", Palette.CHIP_OFF_TEXT)
	var base := Palette.CHIP_ON if on else Palette.CHIP
	b.add_theme_stylebox_override("normal", button_box(base, Palette.BAR_EDGE))
	b.add_theme_stylebox_override("hover", button_box(base, Palette.BAR_EDGE))
	b.add_theme_stylebox_override("pressed", button_box(Palette.CHIP_ON, Palette.BAR_EDGE, true))
	b.add_theme_stylebox_override("focus", flat(Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("disabled", button_box(Palette.CHIP_OFF, Color("#6B6255")))
	return b


## The box behind a chip: a thin edge, rounded corners, and a darker bottom
## edge so it sits up off the page. Pressed, it sits flat.
static func button_box(bg: Color, edge: Color, pressed: bool = false) -> StyleBoxFlat:
	var sb := flat(bg, 5)
	sb.border_color = edge
	sb.set_border_width_all(1)
	sb.border_width_bottom = 1 if pressed else 3
	sb.border_blend = false
	return sb


static func vbox(gap: int = 0) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	return v


static func hbox(gap: int = 0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	return h
