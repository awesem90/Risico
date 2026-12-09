## The start screen: New Game, Join Game and Settings, with a Continue on top
## while a game is going. New Game offers a game against bots or an online game
## with friends; both online paths end in the waiting room, where the host sees
## who joined and starts. It covers the whole screen and keeps running while
## the game underneath is paused.
class_name Menu
extends Control

signal start_game                       ## against bots, from Settings
signal resume_game
signal online_started(state: Dictionary)   ## the host pressed Start

const POLL := 1.5                       ## seconds between waiting-room checks

var online: Online
var can_resume := false
var column: VBoxContainer
var _page := 0                          ## bumped on every page change
var _bots := 0                          ## host's choice in the waiting room
var _error: Label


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
	_page += 1
	_error = null
	for c in column.get_children():
		column.remove_child(c)
		c.queue_free()


func _button(text: String, action: Callable, on: bool = false) -> Button:
	var b := Kit.chip(text, on)
	b.custom_minimum_size = Vector2(0, 58)
	b.add_theme_font_size_override("font_size", 20)
	if action.is_valid():
		b.pressed.connect(action)
	column.add_child(b)
	return b


func _title(text: String, size: int = 30) -> Label:
	var l := Kit.label(text, size, Palette.TEXT, "serif_bold")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(l)
	return l


func _text(text: String, size: int = 15) -> Label:
	var l := Kit.label(text, size, Palette.TEXT_MUTED)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(300, 0)
	column.add_child(l)
	return l


func _field(placeholder: String, value: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.text = value
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	e.custom_minimum_size = Vector2(0, 54)
	e.add_theme_font_override("font", Kit.font("medium"))
	e.add_theme_font_size_override("font_size", 20)
	e.add_theme_color_override("font_color", Palette.TEXT)
	e.add_theme_color_override("font_placeholder_color", Color("#8A8A8A"))
	var sb := Kit.flat(Palette.PANEL)
	sb.border_color = Palette.BORDER_INK
	sb.set_border_width_all(2)
	e.add_theme_stylebox_override("normal", sb)
	e.add_theme_stylebox_override("focus", sb)
	column.add_child(e)
	return e


func _gap(h: float) -> void:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	column.add_child(c)


func _show_error(text: String) -> void:
	if _error == null:
		_error = _text("")
		_error.add_theme_color_override("font_color", Color("#C62828"))
	_error.text = text


func _remember_name(e: LineEdit) -> String:
	var n := e.text.strip_edges().left(16)
	if n != Settings.player_name:
		Settings.player_name = n
		Settings.save()
	return n if n != "" else "Player"


# --- pages -------------------------------------------------------------------

func show_main() -> void:
	_clear()
	var icon := TextureRect.new()
	icon.texture = load("res://icon.png")
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(0, 120)
	var frame := PanelContainer.new()
	var fsb := Kit.flat(Color.WHITE, 4)
	fsb.border_color = Palette.BORDER_INK
	fsb.set_border_width_all(2)
	fsb.border_width_bottom = 4
	fsb.set_content_margin_all(2)
	frame.add_theme_stylebox_override("panel", fsb)
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.custom_minimum_size = Vector2(116, 116)
	frame.add_child(icon)
	column.add_child(frame)
	_title("Risico", 46)
	_gap(18)
	if can_resume:
		_button("Continue", func(): hide(); resume_game.emit(), true)
	_button("New Game", show_new, not can_resume)
	_button("Join Game", show_join)
	_button("Settings", show_settings)
	_load_games(_page)


## The online games this phone is in, fetched from the server by its player
## token, so they survive closing the app. Tap one to sit back down.
func _load_games(page: int) -> void:
	if online == null:
		return
	var r := await online.my_games()
	if page != _page or not r["ok"] or not (r["data"] is Array):
		return
	var games: Array = (r["data"] as Array).slice(0, 5)
	if games.is_empty():
		return
	_gap(6)
	_section("Your games")
	for g in games:
		var game: Dictionary = g
		var b := Kit.chip("%s   %s" % [str(game["code"]), _game_line(game)], _game_waits_on_me(game))
		b.custom_minimum_size = Vector2(0, 50)
		b.add_theme_font_size_override("font_size", 17)
		b.pressed.connect(func(): _open_game(game, b))
		column.add_child(b)


func _game_waits_on_me(g: Dictionary) -> bool:
	if str(g["status"]) != "playing" or g["winner"] == null or int(g["winner"]) != -1:
		return false
	if str(g["phase"]) == "setup":
		return g["setup_left"] != null and int(g["setup_left"]) > 0
	return int(g["current"]) == int(g["seat"])


func _game_line(g: Dictionary) -> String:
	if str(g["status"]) == "lobby":
		return "waiting room"
	if g["winner"] != null and int(g["winner"]) != -1:
		return "you won" if int(g["winner"]) == int(g["seat"]) else "finished"
	if _game_waits_on_me(g):
		return "your move!"
	if str(g["phase"]) == "setup":
		return "placing armies"
	var who := "seat %d" % int(g["current"])
	for p in g["players"]:
		if int(p["seat"]) == int(g["current"]):
			who = str(p["name"])
	return "%s to move" % who


func _open_game(game: Dictionary, b: Button) -> void:
	b.disabled = true
	online.resume(game)
	var r := await online.get_room()
	if not is_inside_tree():
		return
	if not r["ok"] or r["data"] == null:
		online.step_out()
		b.disabled = false
		_show_error(r["error"] if not r["ok"] else "That game is gone.")
		return
	var room: Dictionary = r["data"]
	if str(room["status"]) == "playing" and room["state"] != null:
		online.version = int(room["version"])
		hide()
		online_started.emit(room["state"])
	else:
		show_lobby(room["players"])


func show_new() -> void:
	Settings.ensure_loaded()
	_clear()
	_title("New Game")
	_gap(6)
	_button("Against bots", func(): hide(); start_game.emit(), true)
	_text("%d %s, set in Settings." % [Settings.opponents,
		"opponent" if Settings.opponents == 1 else "opponents"], 14)
	_gap(10)
	_text("Your nickname in this game", 14)
	var name_field := _field("Nickname", Settings.player_name)
	var b := _button("Online with friends", Callable())
	b.pressed.connect(func(): _create(name_field, b))
	_text("You get a code to share. Up to six players; bots fill the empty seats.", 14)
	_gap(6)
	_button("Back", show_main)


func _create(name_field: LineEdit, b: Button) -> void:
	b.disabled = true
	b.text = "Opening…"
	var r := await online.create_room(_remember_name(name_field))
	if not is_inside_tree():
		return
	if r["ok"]:
		_bots = 0
		show_lobby()
	else:
		b.disabled = false
		b.text = "Online with friends"
		_show_error(r["error"])


func show_join() -> void:
	Settings.ensure_loaded()
	_clear()
	_title("Join Game")
	_gap(6)
	var code := _field("Game code", "")
	code.max_length = 5
	_text("Your nickname in this game", 14)
	var name_field := _field("Nickname", Settings.player_name)
	var b := _button("Join", Callable(), true)
	b.pressed.connect(func(): _join(code, name_field, b))
	_text("Ask the friend who opened the game for its five-letter code.", 14)
	_gap(6)
	_button("Back", show_main)


func _join(code: LineEdit, name_field: LineEdit, b: Button) -> void:
	if code.text.strip_edges().length() != 5:
		_show_error("A game code has five letters.")
		return
	b.disabled = true
	b.text = "Joining…"
	var r := await online.join_room(code.text, _remember_name(name_field))
	if not is_inside_tree():
		return
	if r["ok"]:
		show_lobby()
	else:
		b.disabled = false
		b.text = "Join"
		_show_error(r["error"])


## The waiting room. Checks the room every few seconds until the host starts.
func show_lobby(players: Array = []) -> void:
	_clear()
	var page := _page
	_text("Game code", 15)
	var code := _title(online.code, 52)
	code.add_theme_font_override("font", Kit.font("serif_black"))
	_text("Share this code with your friends." if online.is_host
		else "Waiting for the host to start…", 15)
	_gap(4)

	for p in players:
		var seat := int(p["seat"])
		var row := Kit.hbox(10)
		var dot := ColorRect.new()
		dot.color = Palette.seat_color(seat)
		dot.custom_minimum_size = Vector2(24, 24)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(dot)
		var you := " (you)" if seat == online.my_seat else ""
		row.add_child(Kit.label(str(p["name"]) + you, 20, Palette.TEXT, "serif_bold"))
		column.add_child(row)

	if online.is_host:
		var free := 6 - players.size()
		_bots = clampi(_bots, 0, free)
		column.add_child(Kit.label("Bots", 18, Palette.TEXT, "serif_bold"))
		var row := Kit.hbox(6)
		for n in free + 1:
			var pick: int = n
			var c := Kit.chip(str(n), _bots == n)
			c.pressed.connect(func(): _bots = pick; show_lobby(players))
			row.add_child(c)
		column.add_child(row)
		var start := _button("Start", func(): _start(players), true)
		start.disabled = players.size() + _bots < 2
	_button("Leave", func(): online.leave_room(); show_main())
	_button("Back to menu", func(): online.step_out(); show_main())
	_poll_lobby(page, players)


func _poll_lobby(page: int, shown: Array) -> void:
	await get_tree().create_timer(0.2 if shown.is_empty() else POLL).timeout
	if page != _page or online.code == "":
		return
	var r := await online.get_room()
	if page != _page:
		return
	if not r["ok"] or r["data"] == null:
		_show_error("The game is closed." if r["ok"] else r["error"])
		if r["ok"]:
			online.leave_room()
		else:
			_poll_lobby(page, shown)
		return
	var room: Dictionary = r["data"]
	if str(room["status"]) == "playing" and room["state"] != null:
		online.version = int(room["version"])
		hide()
		online_started.emit(room["state"])
		return
	var players: Array = room["players"]
	if players != shown:
		show_lobby(players)
	else:
		_poll_lobby(page, shown)


## The host deals the board: joined players keep their seats, bots fill the rest.
func _start(players: Array) -> void:
	var humans: Array = []
	var names := {}
	var top := 0
	for p in players:
		humans.append(int(p["seat"]))
		names[int(p["seat"])] = str(p["name"])
		top = maxi(top, int(p["seat"]) + 1)
	var count := clampi(maxi(top, players.size() + _bots), 2, 6)
	var gs := GameState.new()
	gs.setup(count, humans, true, true)
	for seat in names:
		gs.seats[seat]["name"] = names[seat]
	_page += 1
	var r := await online.start_room(gs.to_dict())
	if r["ok"]:
		hide()
		online_started.emit(gs.to_dict())
	else:
		show_lobby(players)
		_show_error(r["error"])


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
	var l := Kit.label(text, 18, Palette.TEXT, "serif_bold")
	column.add_child(l)


## The four sets and what they pay, drawn as little cards.
func _card_table() -> Control:
	var rows := [
		[[Rules.INFANTRY, Rules.INFANTRY, Rules.INFANTRY], "3 infantry",
			Rules.SET_THREE[Rules.INFANTRY]],
		[[Rules.CAVALRY, Rules.CAVALRY, Rules.CAVALRY], "3 cavalry",
			Rules.SET_THREE[Rules.CAVALRY]],
		[[Rules.ARTILLERY, Rules.ARTILLERY, Rules.ARTILLERY], "3 artillery",
			Rules.SET_THREE[Rules.ARTILLERY]],
		[[Rules.INFANTRY, Rules.CAVALRY, Rules.ARTILLERY], "one of each", Rules.SET_MIXED],
	]
	const ROW := 54.0
	var table := Control.new()
	table.custom_minimum_size = Vector2(300, rows.size() * ROW)
	table.draw.connect(func():
		var bold := Kit.font("serif_bold")
		var small := Kit.font("regular")
		for r in rows.size():
			var y := r * ROW
			var kinds: Array = rows[r][0]
			for i in 3:
				CardArt.draw_card(table, Rect2(i * 38, y + 2, 34, 48), kinds[i])
			table.draw_string(small, Vector2(126, y + 22), rows[r][1],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.TEXT_MUTED)
			table.draw_string(bold, Vector2(126, y + 44), "%d armies" % rows[r][2],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Palette.TEXT)
	)
	return table
