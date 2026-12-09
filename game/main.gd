## The table, in the plain Landrule style: one slim bar on top that says what
## to do and offers a row of choices, and the map filling the rest of the
## screen. Everything else happens by tapping territories.
extends Control

const AMOUNTS := [1, 3, 10, 0]   ## armies per tap when placing; 0 means all
const HAND_WIDTH := 170.0        ## room for your cards, bottom right
const CARD_SIZE := Vector2(28, 40)

var gs: GameState
var bots: Dictionary = {}
var player_count := 6
var human_seats: Array = [0]

var selected := ""           ## the territory just attacked, for "Again"
var source := ""             ## the territory you act from
var fortify_to := ""         ## fortify target waiting for an amount
var amount := 1              ## armies per tap when placing; 0 means all
var busy := false            ## bots are moving, or the game is over
var last_roll := ""          ## what the last battle came to, for the bar
var game_id := 0             ## bumped per game, so an old bot loop knows to stop
var me := 0                  ## the seat this device plays, -1 for none
var draft: Dictionary = {}   ## opening armies placed here but not yet sent
var draft_sent := false      ## the opening placement is on its way
var mark_for := ""           ## a territory just taken, waiting for an emoji

const EMOJIS := ["😎", "💪", "😂", "🔥", "👋"]
## A player has a week to take their turn; after that anyone at the table
## plays it for them with the bot brain.
const SHOT_CLOCK := 7 * 24 * 3600

# --- online ------------------------------------------------------------------
var online: Online
var online_game := false     ## the current game is played with friends online
var _dirty := false          ## the state changed here and should be sent
var _loading := false        ## taking in a state from the server
var _polling := false
var _poll_wait := 0.0
const POLL_EVERY := 0.8
var stand_in := -1           ## a seat whose overdue turn this device is playing
var turn_age := 0            ## seconds the player on move has had, per the server
var _turn_age_at := 0        ## when turn_age was read, in ticks

# --- nodes -------------------------------------------------------------------
var map: MapView
var status: Label
var detail: Label
var chips: HBoxContainer
var legend: HBoxContainer
var hand_view: Control
var overlay: Control
var menu: Menu


func _ready() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0
	Settings.ensure_loaded()
	online = Online.new()
	add_child(online)
	_build()
	menu.online = online
	menu.online_started.connect(_start_online)
	var shot := _arg("--shot")
	if shot != "":
		_screenshot_mode(shot, _arg("--state", "board"))
	else:
		_open_menu()


func _open_menu() -> void:
	get_tree().paused = true
	menu.open(gs != null and gs.winner_seat == -1)


func _from_menu_new_game() -> void:
	online.leave_room()
	get_tree().paused = false
	new_game(Settings.opponents + 1, [0])


func _from_menu_resume() -> void:
	get_tree().paused = false
	_refresh()


## Read a flag from the command line, accepting it either before or after the
## `--` separator so it works the same for the editor and the exported build.
func _arg(flag: String, fallback: String = "") -> String:
	var all := Array(OS.get_cmdline_args()) + Array(OS.get_cmdline_user_args())
	var i := all.find(flag)
	if i >= 0 and i + 1 < all.size():
		return str(all[i + 1])
	return fallback


## Boot straight into a named state and save a PNG, so a change can be checked
## from a headless build without anyone sitting in front of the game.
func _screenshot_mode(path: String, state_name: String) -> void:
	if state_name == "bots":
		new_game(6, [], 20260826)
		await get_tree().create_timer(10.0).timeout
		await _write_shot(path)
		return
	if state_name in ["menu", "settings", "join"]:
		if state_name == "menu":
			new_game(6, [0], 20260826, false)
		_open_menu()
		if state_name == "settings":
			menu.show_settings()
		elif state_name == "join":
			menu.show_join()
		await _write_shot(path)
		return

	new_game(6, [0], 20260826, false)
	if state_name == "setup":
		var mine := Rules.territories_of(gs.owner, 0)
		draft = {mine[0]: 5, mine[2]: 3}
		map.extra = draft
		amount = 3
		busy = false
		_refresh()
		await _write_shot(path)
		return
	gs._bot_place(0)
	gs.finish_setup()
	# The opening roll picks who starts; these shots want the human on move.
	if gs.current != 0:
		gs.first_seat = 0
		gs.current = 0
		gs.begin_turn()
	match state_name:
		"attack", "capture", "mark":
			gs.deploy(Rules.territories_of(gs.owner, 0)[0], gs.pool)
			gs.set_phase(GameState.PHASE_ATTACK)
			for id in Rules.territories_of(gs.owner, 0):
				var target := ""
				for n in World.neighbours(id):
					if gs.owner[n] != 0:
						target = n
						break
				if target == "":
					continue
				gs.armies[id] = 9
				source = id
				selected = target
				if state_name != "attack":
					gs.armies[target] = 1
					while gs.pending_occupy.is_empty():
						gs.armies[target] = 1
						gs.owner[target] = 1
						gs.armies[id] = 9
						_strike(target)
				if state_name == "mark":
					_occupy(int(gs.pending_occupy["max"]))
					gs.captured_ids.append(id)
					gs.marks[id] = {"e": "🔥", "seat": 0}
					map.fit_view(World.centroid(target))
				break
		"cards":
			gs.hands[0] = [{"type": Rules.ARTILLERY}, {"type": Rules.INFANTRY}, {"type": Rules.CAVALRY}, {"type": Rules.ARTILLERY}, {"type": Rules.INFANTRY}]
	busy = true
	_refresh()
	await _write_shot(path)


func _write_shot(path: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(path)
	if err != OK:
		push_error("could not write %s (%d)" % [path, err])
	print("wrote %s" % path)
	get_tree().quit(0 if err == OK else 1)


# --- construction ------------------------------------------------------------

func _build() -> void:
	var root := Kit.vbox(0)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	# The bar: what to do, the last thing that happened, and the choices.
	var bar := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Palette.BAR
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	sb.border_color = Palette.BAR_EDGE
	sb.border_width_bottom = 2
	bar.add_theme_stylebox_override("panel", sb)
	var col := Kit.vbox(4)
	var top := Kit.hbox(8)
	status = Kit.label("", 20, Palette.BAR_TEXT, "serif_bold")
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(status)
	var menu_button := Kit.chip("Menu")
	menu_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	menu_button.custom_minimum_size = Vector2(80, 36)
	menu_button.add_theme_font_size_override("font_size", 16)
	menu_button.pressed.connect(_open_menu)
	top.add_child(menu_button)
	col.add_child(top)
	detail = Kit.label("", 15, Palette.BAR_MUTED, "serif")
	detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(detail)
	col.add_child(_gap(4))
	chips = Kit.hbox(6)
	col.add_child(chips)
	bar.add_child(col)
	root.add_child(bar)

	# The map takes every remaining pixel of the screen.
	map = MapView.new()
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map.territory_tapped.connect(_on_territory_tapped)
	map.background_tapped.connect(_on_background_tapped)
	root.add_child(map)

	# Who is playing, bottom left on the map, as Landrule shows it.
	legend = Kit.hbox(6)
	legend.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	legend.offset_left = 10
	legend.offset_top = -52
	legend.offset_bottom = -10
	legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map.add_child(legend)

	# Your cards, bottom right, the set a trade would hand in marked in blue.
	hand_view = Control.new()
	hand_view.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	hand_view.offset_left = -HAND_WIDTH - 10
	hand_view.offset_right = -10
	hand_view.offset_top = -52
	hand_view.offset_bottom = -10
	hand_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hand_view.draw.connect(_draw_hand)
	map.add_child(hand_view)

	overlay = Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	menu = Menu.new()
	menu.start_game.connect(_from_menu_new_game)
	menu.resume_game.connect(_from_menu_resume)
	menu.hide()
	add_child(menu)


func _gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


# --- game lifecycle ----------------------------------------------------------

## Every game starts with the board dealt and the armies placed automatically.
func new_game(count: int, humans: Array, seed_value: int = 0, run_bots: bool = true) -> void:
	game_id += 1
	busy = not run_bots
	player_count = count
	human_seats = humans
	me = humans[0] if not humans.is_empty() else -1
	online_game = false
	gs = GameState.new(seed_value)
	gs.setup(count, humans, true, true)
	_reset_table()
	bots.clear()
	for i in count:
		if not (i in humans):
			bots[i] = Bot.new()
	gs.game_over.connect(_on_game_over)
	map.state = gs
	map.viewer = me
	selected = ""
	source = ""
	fortify_to = ""
	amount = 1
	last_roll = ""
	for c in overlay.get_children():
		c.queue_free()
	# Open on your own part of the world, filling the screen top to bottom.
	map.fit_view(_home_point())
	_rebuild_legend()
	_refresh()
	if not busy:
		_maybe_run_bot()


## The middle of the human's territories, where the view opens.
func _home_point() -> Vector2:
	if me < 0:
		return Vector2.INF
	var mine := Rules.territories_of(gs.owner, me)
	if mine.is_empty():
		return Vector2.INF
	var sum := Vector2.ZERO
	for id in mine:
		sum += World.centroid(id)
	return sum / mine.size()


func _reset_table() -> void:
	draft = {}
	draft_sent = false
	mark_for = ""
	map.extra = draft


func _on_game_over(seat: int) -> void:
	busy = true
	_show_victory(seat)


# --- online ------------------------------------------------------------------

## A game with friends: everyone holds the same state. Whoever is on move plays
## it here and sends each change; the host also plays the bots. Everyone else
## checks the server for news a little more than once a second.
func _start_online(state: Dictionary) -> void:
	game_id += 1
	get_tree().paused = false
	busy = false
	online_game = true
	_dirty = false
	gs = GameState.new()
	_loading = true
	gs.load_dict(state)
	_loading = false
	_reset_table()
	stand_in = -1
	turn_age = 0
	_turn_age_at = Time.get_ticks_msec()
	player_count = gs.seats.size()
	human_seats = []
	bots.clear()
	for i in gs.seats.size():
		if gs.seats[i]["is_bot"]:
			if online.is_host:
				bots[i] = Bot.new()
		else:
			human_seats.append(i)
	me = online.my_seat
	gs.changed.connect(_on_state_changed)
	gs.game_over.connect(_on_game_over)
	map.state = gs
	map.viewer = me
	selected = ""
	source = ""
	fortify_to = ""
	amount = 1
	last_roll = ""
	for c in overlay.get_children():
		c.queue_free()
	map.fit_view(_home_point())
	_rebuild_legend()
	_refresh()
	_maybe_run_bot()


func _on_state_changed() -> void:
	if online_game and not _loading:
		_dirty = true


## True while this device is the one moving the game on.
func _writing() -> bool:
	if gs.winner_seat != -1 or gs.phase == GameState.PHASE_SETUP:
		return false
	return (gs.current == me or gs.current == stand_in
		or (online.is_host and bool(gs.seats[gs.current]["is_bot"])))


func _process(delta: float) -> void:
	if not online_game or gs == null:
		return
	if _dirty:
		_dirty = false
		online.push(gs.to_dict())
	if _writing() or online.is_pushing() or _polling or gs.winner_seat != -1:
		_poll_wait = 0.0
		return
	_poll_wait += delta
	if _poll_wait >= POLL_EVERY:
		_poll_wait = 0.0
		_poll()


func _poll() -> void:
	_polling = true
	var my_game := game_id
	var r := await online.get_room()
	_polling = false
	if my_game != game_id or not online_game:
		return
	if not r["ok"] or not (r["data"] is Dictionary):
		return
	var room: Dictionary = r["data"]
	turn_age = int(room.get("turn_age", 0))
	_turn_age_at = Time.get_ticks_msec()
	if _writing() or online.is_pushing():
		return
	if room["state"] != null and int(room["version"]) > online.version:
		online.version = int(room["version"])
		_loading = true
		gs.load_dict(room["state"])
		_loading = false
		if gs.current != me:
			source = ""
			selected = ""
			fortify_to = ""
			mark_for = ""
		if gs.phase != GameState.PHASE_SETUP or (me >= 0 and int(gs.setup_left[me]) == 0):
			draft = {}
			draft_sent = false
			map.extra = draft
		last_roll = ""
	if gs.winner_seat != -1:
		_refresh()
		_on_game_over(gs.winner_seat)
		return
	if gs.phase == GameState.PHASE_SETUP:
		_maybe_finish_setup()
	elif turn_age >= SHOT_CLOCK and gs.current != me and not gs.seats[gs.current]["is_bot"]:
		# A week gone: play the turn for them, as a bot would.
		stand_in = gs.current
		bots[stand_in] = Bot.new()
	_refresh()
	_maybe_run_bot()


## Once everyone has placed, the first player's device (the host for a bot)
## starts the war. After a week, anyone may place the stragglers' armies.
func _maybe_finish_setup() -> void:
	if not gs.setup_complete():
		if turn_age < SHOT_CLOCK or (me >= 0 and int(gs.setup_left[me]) > 0):
			return
		for seat in gs.seats.size():
			if int(gs.setup_left[seat]) > 0:
				gs._bot_place(seat)
	else:
		var first := gs.first_seat
		var mine := first == me or (online.is_host and bool(gs.seats[first]["is_bot"]))
		if not mine and turn_age < SHOT_CLOCK:
			return
	gs.finish_setup()
	_dirty = true
	map.fit_view(_home_point())


# --- refresh -----------------------------------------------------------------

func _human_turn() -> bool:
	return gs.current == me and gs.winner_seat == -1


func _refresh() -> void:
	if gs == null:
		return
	map.source = source
	map.selected = fortify_to if fortify_to != "" else selected
	map.extra = draft
	map.targets = _targets()
	map.queue_redraw()
	_refresh_legend()
	hand_view.queue_redraw()
	_fill_bar()


## Where the player may act to from the current source.
func _targets() -> Dictionary:
	var out := {}
	if source == "" or not _human_turn() or not gs.pending_occupy.is_empty():
		return out
	for n in World.neighbours(source):
		if gs.phase == GameState.PHASE_ATTACK and gs.owner[n] != gs.current:
			if int(gs.armies[source]) >= 2:
				out[n] = true
		elif gs.phase == GameState.PHASE_FORTIFY and gs.owner[n] == gs.current:
			if fortify_to == "":
				out[n] = true
	return out


## The bar: one line saying what to do, one with the last event, and the chips
## that fit this moment.
func _fill_bar() -> void:
	for c in chips.get_children():
		chips.remove_child(c)
		c.queue_free()
	detail.text = last_roll if last_roll != "" else gs.ticker
	if online_game and online.push_failed != "":
		detail.text = "Not sent: " + online.push_failed

	if gs.winner_seat != -1:
		status.text = "%s won the world." % _who(gs.winner_seat)
		_chip("New game", false, func(): _new_game_again())
		return

	if gs.phase == GameState.PHASE_SETUP:
		_bar_setup()
		return

	if not _human_turn():
		status.text = "%s's turn%s" % [gs.seat_name(gs.current), _clock_text()]
		for i in 4:
			_chip("-", false, Callable(), false)
		return

	match gs.phase:
		GameState.PHASE_DEPLOY:
			_bar_deploy()
		GameState.PHASE_ATTACK:
			_bar_attack()
		GameState.PHASE_FORTIFY:
			_bar_fortify()


## " · 6 days left" on another player's turn online, while they have a week.
func _clock_text() -> String:
	if not online_game or gs.seats[gs.current]["is_bot"] or gs.current == stand_in:
		return ""
	var gone := turn_age + (Time.get_ticks_msec() - _turn_age_at) / 1000
	var left: int = maxi(0, SHOT_CLOCK - gone)
	if left >= 86400:
		return " · %d days left" % (left / 86400) if left >= 2 * 86400 else " · 1 day left"
	return " · %dh left" % maxi(1, left / 3600)


## How many opening armies are still to go on the board here.
func _setup_left() -> int:
	if me < 0 or gs.phase != GameState.PHASE_SETUP:
		return 0
	var used := 0
	for id in draft:
		used += int(draft[id])
	return int(gs.setup_left[me]) - used


## Everyone places their opening armies at the same time, unseen by the others,
## and sends them all at once.
func _bar_setup() -> void:
	var placing := me >= 0 and int(gs.setup_left[me]) > 0 and not draft_sent
	if not placing:
		var waiting: Array = []
		for seat in gs.seats.size():
			if int(gs.setup_left[seat]) > 0 and seat != me:
				waiting.append(gs.seat_name(seat))
		status.text = (
			"Sending your armies…" if draft_sent and me >= 0 and int(gs.setup_left[me]) > 0
			else "Waiting for %s to place" % ", ".join(waiting) if not waiting.is_empty()
			else "Everyone has placed. Starting…"
		)
		for i in 4:
			_chip("-", false, Callable(), false)
		return
	var left := _setup_left()
	status.text = (
		"Place your opening armies: %d left" % left if left > 0
		else "All placed. Done?"
	)
	for n in AMOUNTS:
		var pick: int = n
		_chip("All" if n == 0 else str(n), amount == n, func(): amount = pick; _refresh(), left > 0)
	_chip("Undo", false, func(): draft = {}; _refresh(), not draft.is_empty())
	_chip("Done", left == 0, func(): _send_setup(), left == 0)


func _send_setup() -> void:
	if _setup_left() != 0 or draft_sent:
		return
	if not online_game:
		gs.apply_setup(me, draft)
		draft = {}
		if gs.setup_complete():
			gs.finish_setup()
		_refresh()
		_maybe_run_bot()
		return
	draft_sent = true
	_refresh()
	var my_game := game_id
	var r := await online.submit_setup(draft)
	if my_game != game_id:
		return
	if not r["ok"]:
		draft_sent = false
		last_roll = "Not sent: " + str(r["error"])
	_refresh()


func _bar_deploy() -> void:
	if gs.must_trade():
		status.text = "You hold %d cards: trade a set first" % gs.hand().size()
	else:
		status.text = "Your turn, place reinforcements: %d" % gs.pool
	_amount_chips()
	_cards_chip()


func _bar_attack() -> void:
	if not gs.pending_occupy.is_empty():
		var p: Dictionary = gs.pending_occupy
		var lo := int(p["min"])
		var hi := int(p["max"])
		status.text = "You took %s! Move in how many?" % World.terr_name(p["to"])
		var options: Array = [lo]
		var mid := (lo + hi + 1) / 2
		if mid > lo and mid < hi:
			options.append(mid)
		if hi > lo:
			options.append(hi)
		for n in options:
			var take: int = n
			_chip("All %d" % n if n == hi and hi > lo else str(n), false, func(): _occupy(take))
		return
	if gs.forced_trade:
		status.text = "Six cards or more: trade sets down to four"
		_cards_chip()
		return
	if gs.pool > 0:
		status.text = "Place your new armies: %d" % gs.pool
		_amount_chips()
		return

	if mark_for != "" and gs.captured_ids.has(mark_for) and gs.owner.get(mark_for, -1) == me:
		status.text = "Leave a mark on %s?" % World.terr_name(mark_for)
		for e in EMOJIS:
			var pick: String = e
			var b := _chip(e, false, func(): _set_mark(pick))
			b.add_theme_font_override("font", MapView.emoji_font())
			b.add_theme_font_size_override("font_size", 22)
		_chip("Skip", false, func(): mark_for = ""; _refresh())
		return

	# Tapping a target only picks it; nothing rolls until Attack or Blitz.
	var armed: bool = (
		source != "" and selected != "" and gs.owner.get(selected, -1) != gs.current
		and Rules.is_valid_attack(gs.owner, gs.armies, gs.current, source, selected)
	)
	if armed:
		status.text = "Attack %s? %d vs %d" % [World.terr_name(selected),
			int(gs.armies[source]) - 1, int(gs.armies[selected])]
	elif source == "":
		status.text = "Attack: tap one of your territories"
	elif _targets().is_empty():
		status.text = "%s can't attack from here" % World.terr_name(source)
	else:
		status.text = "Attack from %s: tap a yellow one" % World.terr_name(source)
	_chip("Attack", armed, func(): _strike(selected), armed)
	_chip("Blitz", false, func(): _blitz(selected), armed)
	if armed:
		_chip("Cancel", false, func(): selected = ""; last_roll = ""; _refresh())
	_chip("End attack", false, func(): _end_attack())


func _bar_fortify() -> void:
	if gs.has_fortified:
		status.text = "Moved. Ending your turn…"
		return
	if fortify_to != "":
		var most := int(gs.armies[source]) - 1
		status.text = "Move how many to %s?" % World.terr_name(fortify_to)
		var options: Array = []
		for n in [1, 3, (most + 1) / 2, most]:
			if n >= 1 and n <= most and not (n in options):
				options.append(n)
		for n in options:
			var take: int = n
			_chip("All %d" % n if n == most and most > 1 else str(n), false, func(): _fortify(take))
		_chip("Cancel", false, func(): fortify_to = ""; _refresh())
		return
	status.text = (
		"Fortify: move from %s to a yellow one" % World.terr_name(source) if source != ""
		else "Fortify: tap a territory to move from"
	)
	_chip("End turn", false, func(): _end_turn())


## How many armies each tap places: 1, 3, 10 or all of them.
func _amount_chips() -> void:
	for n in AMOUNTS:
		var pick: int = n
		var label := "All" if n == 0 else str(n)
		_chip(label, amount == n, func(): amount = pick; _refresh(), gs.pool > 0)


func _cards_chip() -> void:
	var held := gs.hand().size()
	if gs.can_trade():
		var b := _chip("Trade +%d" % gs.next_trade_value(), gs.must_trade(), func(): _trade())
		b.size_flags_stretch_ratio = 1.7
	else:
		var b := _chip("%d %s" % [held, "card" if held == 1 else "cards"], false, Callable(), false)
		b.size_flags_stretch_ratio = 1.4


func _chip(text: String, on: bool, action: Callable, enabled: bool = true) -> Button:
	var b := Kit.chip(text, on)
	b.disabled = not enabled or not action.is_valid()
	if action.is_valid():
		b.pressed.connect(action)
	chips.add_child(b)
	return b


func _who(seat: int) -> String:
	return "You" if seat == me else gs.seat_name(seat)


# --- legend ------------------------------------------------------------------

## One square per player: a marker above for whose turn it is, a dot below
## for you, faded once knocked out - Landrule's little legend.
func _rebuild_legend() -> void:
	for c in legend.get_children():
		c.queue_free()
	for seat in gs.seats.size():
		var cell := Control.new()
		cell.custom_minimum_size = Vector2(30, 42)
		cell.name = "seat%d" % seat
		var s: int = seat
		cell.draw.connect(func(): _draw_legend_cell(cell, s))
		legend.add_child(cell)


func _refresh_legend() -> void:
	for c in legend.get_children():
		c.queue_redraw()


func _draw_legend_cell(cell: Control, seat: int) -> void:
	var alive: bool = gs.seats[seat]["alive"]
	var box := Rect2(Vector2(2, 10), Vector2(26, 24))
	var col := Palette.seat_color(seat)
	if not alive:
		col = Palette.with_alpha(col, 0.3)
	# A small raised tile: shadow, colour, a lighter top edge, an ink outline.
	cell.draw_rect(Rect2(box.position + Vector2(0, 2), box.size), Palette.SHADOW)
	cell.draw_rect(box, col)
	cell.draw_rect(Rect2(box.position, Vector2(box.size.x, 3)), col.lightened(0.25))
	cell.draw_rect(box, Palette.BORDER_INK, false, 1.5)
	if seat == gs.current and gs.winner_seat == -1:
		cell.draw_colored_polygon(
			PackedVector2Array([Vector2(8, 0), Vector2(22, 0), Vector2(15, 8)]), Palette.BORDER_INK
		)
	if seat in human_seats:
		cell.draw_circle(Vector2(15, 39), 3.0, Palette.BORDER_INK)
	var cards: int = gs.hands[seat].size()
	if cards > 0 and alive:
		# Card counts are public at the table.
		var f := Kit.font("serif_black")
		var t := str(cards)
		var m := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
		cell.draw_string(f, box.get_center() + Vector2(-m.x * 0.5, 5.0), t,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.text_on(col))


## Your cards as small white cards, right-aligned and overlapping when there
## are many. The best set in hand is marked in blue.
func _draw_hand() -> void:
	if gs == null or me < 0:
		return
	var hand: Array = gs.hands[me]
	if hand.is_empty():
		return
	var marked: Array = Rules.best_set(hand)
	var n := hand.size()
	var step := CARD_SIZE.x + 4.0
	if n > 1:
		step = minf(step, (HAND_WIDTH - CARD_SIZE.x) / (n - 1))
	var x := HAND_WIDTH - CARD_SIZE.x - step * (n - 1)
	for i in n:
		var lift := 0.0 if i in marked else 2.0
		CardArt.draw_card(hand_view, Rect2(Vector2(x + step * i, lift), CARD_SIZE),
			int(hand[i]["type"]), i in marked)


# --- player actions ----------------------------------------------------------

func _on_territory_tapped(id: String) -> void:
	if gs == null or busy:
		return
	if gs.phase == GameState.PHASE_SETUP:
		_draft_place(id)
		return
	if not _human_turn():
		return
	mark_for = ""
	var mine: bool = gs.owner[id] == gs.current
	match gs.phase:
		GameState.PHASE_DEPLOY:
			_place(id)
		GameState.PHASE_ATTACK:
			if not gs.pending_occupy.is_empty() or gs.forced_trade:
				return
			if gs.pool > 0:
				_place(id)
			elif mine:
				source = id if source != id else ""
				selected = ""
			elif source != "" and _targets().has(id):
				selected = id if selected != id else ""
				last_roll = ""
		GameState.PHASE_FORTIFY:
			if gs.has_fortified or not mine:
				return
			if source != "" and _targets().has(id):
				fortify_to = id
			elif int(gs.armies[id]) >= 2:
				source = id if source != id else ""
				fortify_to = ""
	map.ping(World.centroid(id), Palette.seat_color(gs.owner[id]))
	_refresh()


func _on_background_tapped() -> void:
	if busy or gs == null:
		return
	if gs.pending_occupy.is_empty():
		source = ""
		selected = ""
		fortify_to = ""
	_refresh()


## Add opening armies to the draft on one of your own territories.
func _draft_place(id: String) -> void:
	var left := _setup_left()
	if draft_sent or left <= 0 or gs.owner[id] != me:
		return
	var n: int = left if amount == 0 else mini(amount, left)
	draft[id] = int(draft.get(id, 0)) + n
	map.ping(World.centroid(id), Palette.seat_color(me))
	_refresh()


func _set_mark(emoji: String) -> void:
	gs.set_mark(mark_for, emoji)
	mark_for = ""
	_refresh()


## Put the chosen number of armies on one of your territories. Once the last
## one is down, the attack starts by itself.
func _place(id: String) -> void:
	if gs.owner[id] != gs.current or gs.pool <= 0:
		return
	var n: int = gs.pool if amount == 0 else mini(amount, gs.pool)
	gs.deploy(id, n)
	map.ping(World.centroid(id), Palette.seat_color(gs.current))
	if gs.phase == GameState.PHASE_DEPLOY and gs.pool == 0 and not gs.must_trade():
		gs.set_phase(GameState.PHASE_ATTACK)
	_refresh()


func _trade() -> void:
	gs.trade()
	last_roll = ""
	_refresh()


## One roll against `to_id` from the current source.
func _strike(to_id: String) -> void:
	var info := gs.attack(source, to_id)
	if info.is_empty():
		return
	selected = to_id
	last_roll = _roll_text(info)
	map.ping(World.centroid(to_id), Palette.seat_color(gs.current))
	if info["captured"] and gs.pending_occupy.is_empty():
		_after_capture(to_id)
	_refresh()


## Keep rolling until the target falls or the attack runs out of armies.
func _blitz(to_id: String) -> void:
	var lost_a := 0
	var lost_d := 0
	var info := {}
	while Rules.is_valid_attack(gs.owner, gs.armies, gs.current, source, to_id):
		info = gs.attack(source, to_id)
		if info.is_empty():
			break
		lost_a += int(info["attacker_loss"])
		lost_d += int(info["defender_loss"])
		if info["captured"]:
			break
	if info.is_empty():
		return
	selected = to_id
	last_roll = "Blitz: you lost %d, they lost %d.%s" % [
		lost_a, lost_d, " %s is yours!" % World.terr_name(to_id) if info["captured"] else "",
	]
	map.ping(World.centroid(to_id), Palette.seat_color(gs.current))
	if info["captured"] and gs.pending_occupy.is_empty():
		_after_capture(to_id)
	_refresh()


## "6 5 3 vs 4 2: you lost 0, they lost 2", told from your side whether you
## were attacking (`attacking`) or defending.
func _roll_text(info: Dictionary, attacking: bool = true) -> String:
	var atk: Array = info["atk"]
	var def: Array = info["def"]
	var line := "%s vs %s: " % [
		" ".join(atk.map(func(v): return str(v))), " ".join(def.map(func(v): return str(v))),
	]
	if info["captured"]:
		return line + ("%s is yours!" if attacking else "%s is lost") % World.terr_name(info["to"])
	var mine := int(info["attacker_loss"] if attacking else info["defender_loss"])
	var theirs := int(info["defender_loss"] if attacking else info["attacker_loss"])
	return line + "you lost %d, they lost %d" % [mine, theirs]


## After the move-in: carry on from the new territory if it can still fight,
## else from where you were, else pick again.
func _after_capture(to_id: String) -> void:
	var from_id := source
	selected = ""
	mark_for = to_id
	if int(gs.armies[to_id]) >= 2:
		source = to_id
	elif int(gs.armies[from_id]) < 2:
		source = ""


func _occupy(n: int) -> void:
	var to_id: String = gs.pending_occupy["to"]
	gs.occupy(n)
	_after_capture(to_id)
	_refresh()


func _end_attack() -> void:
	gs.set_phase(GameState.PHASE_FORTIFY)
	source = ""
	selected = ""
	mark_for = ""
	last_roll = ""
	_refresh()


## The one fortify move, then the turn passes by itself.
func _fortify(n: int) -> void:
	if gs.fortify(source, fortify_to, n):
		map.ping(World.centroid(fortify_to), Palette.seat_color(gs.current))
		_end_turn()


func _end_turn() -> void:
	source = ""
	selected = ""
	fortify_to = ""
	last_roll = ""
	gs.end_turn()
	_refresh()
	_maybe_run_bot()


func _new_game_again() -> void:
	if online_game:
		_open_menu()
		return
	busy = false
	new_game(player_count, human_seats)


# --- bots --------------------------------------------------------------------

func _maybe_run_bot() -> void:
	if not _bot_on_move() or busy:
		return
	_run_bot_turn()


## A bot plays the seat on move: a real bot, or a player whose week ran out.
func _bot_on_move() -> bool:
	return (
		gs.winner_seat == -1 and not gs.in_setup() and bots.has(gs.current)
		and (bool(gs.seats[gs.current]["is_bot"]) or gs.current == stand_in)
	)


## The outer loop walks consecutive bot seats, the inner one plays a single turn.
## Both are loops rather than recursion: a stretch of bot turns can run to
## thousands of actions, and recursing would nest a coroutine for every one.
func _run_bot_turn() -> void:
	busy = true
	var my_game := game_id
	while _bot_on_move():
		_refresh()
		await get_tree().create_timer(Settings.turn_pause(), false).timeout
		if my_game != game_id:
			return
		if not is_inside_tree():
			return
		var seat: int = gs.current
		if not bots.has(seat):
			break
		var guard := 0
		# end_turn moves `current` on, which is what breaks this loop.
		while gs.current == seat and gs.winner_seat == -1 and guard < 400:
			guard += 1
			var action := (bots[seat] as Bot).next_action(gs)
			var info := Bot.apply(gs, action)
			var kind: String = action.get("kind", "")
			if kind == "attack":
				map.ping(World.centroid(action["to"]), Palette.seat_color(seat))
				# When a bot hits one of yours, say so in the bar.
				if not info.is_empty() and info["defender"] == me:
					last_roll = "%s attacks %s: %s" % [
						gs.seat_name(seat), World.terr_name(action["to"]), _roll_text(info, false),
					]
			elif kind == "deploy":
				map.ping(World.centroid(action["id"]), Palette.seat_color(seat))
			_refresh()
			if not is_inside_tree():
				return
			await get_tree().create_timer(Settings.bot_step(), false).timeout
			if my_game != game_id:
				return
		if seat == stand_in and gs.current != seat:
			bots.erase(seat)
			stand_in = -1
	if gs.winner_seat == -1:
		busy = false
	_refresh()


# --- victory -----------------------------------------------------------------

func _show_victory(seat: int) -> void:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(shade)

	var card := PanelContainer.new()
	var sb := Kit.flat(Palette.PANEL, 6)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	card.add_theme_stylebox_override("panel", sb)
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card.offset_left = -160
	card.offset_right = 160
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	shade.add_child(card)

	var col := Kit.vbox(10)
	var you: bool = seat == me
	var who := Kit.label("You won!" if you else "%s won" % gs.seat_name(seat), 26,
		Palette.TEXT, "serif_bold")
	who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(who)
	var sub := Kit.label("All 42 territories, after %d turns." % gs.turn_number, 15,
		Palette.TEXT_MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub)
	var again := Kit.chip("Play again", true)
	again.pressed.connect(func(): _new_game_again())
	col.add_child(again)
	var back := Kit.chip("Menu")
	back.pressed.connect(_open_menu)
	col.add_child(back)
	card.add_child(col)
