## The start screen: New Game, Join Game and Settings, with a Continue on top
## while a game is going. It covers the whole screen and keeps running while
## the game underneath is paused.
class_name Menu
extends Control

signal start_game
signal resume_game

var can_resume := false
var column: VBoxContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Palette.SEA
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	column = Kit.vbox(14)
	column.custom_minimum_size = Vector2(300, 0)
	center.add_child(column)
	show_main()


func open(resumable: bool) -> void:
	can_resume = resumable
	show_main()
	show()


func _clear() -> void:
	for c in column.get_children():
		column.remove_child(c)
		c.queue_free()


func _button(text: String, action: Callable, on: bool = false) -> Button:
	var b := Kit.chip(text, on)
	b.custom_minimum_size = Vector2(0, 58)
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(action)
	column.add_child(b)
	return b


func _title(text: String, size: int = 30) -> void:
	var l := Kit.label(text, size, Palette.TEXT, "bold")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(l)


func _text(text: String, size: int = 15) -> Label:
	var l := Kit.label(text, size, Palette.TEXT_MUTED)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(300, 0)
	column.add_child(l)
	return l


func _gap(h: float) -> void:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	column.add_child(c)


# --- pages -------------------------------------------------------------------

func show_main() -> void:
	_clear()
	var icon := TextureRect.new()
	icon.texture = load("res://icon.png")
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(0, 120)
	column.add_child(icon)
	_title("Risico", 46)
	_gap(18)
	if can_resume:
		_button("Continue", func(): hide(); resume_game.emit(), true)
	_button("New Game", func(): hide(); start_game.emit(), not can_resume)
	_button("Join Game", show_join)
	_button("Settings", show_settings)


func show_join() -> void:
	_clear()
	_title("Join Game")
	_gap(6)
	var code := LineEdit.new()
	code.placeholder_text = "Game code"
	code.editable = false
	code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	code.custom_minimum_size = Vector2(0, 54)
	code.add_theme_font_override("font", Kit.font("medium"))
	code.add_theme_font_size_override("font_size", 20)
	column.add_child(code)
	_text("Playing online with friends is coming in the next update. "
		+ "Then you type the code a friend shares with you here.")
	_gap(10)
	_button("Back", show_main)


func show_settings() -> void:
	Settings.ensure_loaded()
	_clear()
	_title("Settings")
	_gap(4)

	_section("Opponents")
	var row := Kit.hbox(6)
	for n in range(1, 6):
		var pick: int = n
		var b := Kit.chip(str(n), Settings.opponents == n)
		b.pressed.connect(func(): Settings.opponents = pick; Settings.save(); show_settings())
		row.add_child(b)
	column.add_child(row)

	_section("Bot speed")
	row = Kit.hbox(6)
	for i in Settings.SPEED_NAMES.size():
		var pick: int = i
		var b := Kit.chip(Settings.SPEED_NAMES[i], Settings.speed == i)
		b.pressed.connect(func(): Settings.speed = pick; Settings.save(); show_settings())
		row.add_child(b)
	column.add_child(row)

	_section("Cards")
	_text("Take a territory on your turn and you earn a card when the turn ends. "
		+ "Trade three at the start of a turn; holding five, you must.", 14)
	column.add_child(_card_table())
	_gap(6)
	_button("Back", show_main)


func _section(text: String) -> void:
	var l := Kit.label(text, 16, Palette.TEXT, "semibold")
	column.add_child(l)


## The four sets and what they pay, drawn as little cards.
func _card_table() -> Control:
	var rows := [
		[[Rules.CIRCLE, Rules.CIRCLE, Rules.CIRCLE], Rules.SET_THREE[Rules.CIRCLE]],
		[[Rules.DIAMOND, Rules.DIAMOND, Rules.DIAMOND], Rules.SET_THREE[Rules.DIAMOND]],
		[[Rules.CIRCLE, Rules.DIAMOND, Rules.STAR], Rules.SET_MIXED],
		[[Rules.STAR, Rules.STAR, Rules.STAR], Rules.SET_THREE[Rules.STAR]],
	]
	var table := Control.new()
	table.custom_minimum_size = Vector2(300, rows.size() * 44)
	table.draw.connect(func():
		var f := Kit.font("bold")
		for r in rows.size():
			var y := r * 44.0
			var shapes: Array = rows[r][0]
			for i in 3:
				CardArt.draw_card(table, Rect2(40 + i * 34, y + 2, 28, 38), shapes[i])
			table.draw_string(f, Vector2(160, y + 28), "= %d armies" % rows[r][1],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Palette.TEXT)
	)
	return table
