## The table: everything the player sees, and the loop that drives a turn.
##
## Layout follows the design top to bottom - header, standings, map, then the
## phase bar. The contextual sheet and the combat overlay float above it.
extends Control

const BOT_STEP := 0.30       ## seconds between one bot action and the next
const TURN_PAUSE := 0.80     ## beat at the start of a bot turn, so it reads
const SETUP_STEP := 0.07     ## bots claim and place quickly; there are a lot
const DICE_FRAMES := 7       ## tumbles before the roll settles, as in the design
const DICE_TICK := 0.09

const PHASE_TITLES := {
	GameState.PHASE_CLAIM: "Claim a territory",
	GameState.PHASE_PLACE: "Station your armies",
	GameState.PHASE_DEPLOY: "Place your armies",
	GameState.PHASE_ATTACK: "Pick a fight",
	GameState.PHASE_FORTIFY: "Tidy the borders",
}

var gs: GameState
var bots: Dictionary = {}
var player_count := 6
var human_seats: Array = [0]

var selected := ""
var source := ""
var attack_dice := 0         ## dice chosen for the next roll; 0 means the most
var show_cards := false      ## the hand is open in the sheet
var busy := false            ## an overlay owns the screen
var dragging := false
var drag_pos := Vector2.ZERO

# --- nodes -------------------------------------------------------------------
var map: MapView
var kicker: Label
var title: Label
var seat_pill: Label
var seat_note: Label
var chips: HBoxContainer
var phase_row: HBoxContainer
var hint: Label
var primary: Button
var pool_chip: PanelContainer
var pool_count: Label
var cards_btn: Button
var ticker: Label
var sheet_host: Control
var overlay: Control


func _ready() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0
	_build()
	var shot := _arg("--shot")
	if shot != "":
		_screenshot_mode(shot, _arg("--state", "board"))
	else:
		new_game(player_count, human_seats)


## Read a flag from the command line, accepting it either before or after the
## `--` separator so it works the same for the editor and the exported build.
func _arg(flag: String, fallback: String = "") -> String:
	var all := Array(OS.get_cmdline_args()) + Array(OS.get_cmdline_user_args())
	var i := all.find(flag)
	if i >= 0 and i + 1 < all.size():
		return str(all[i + 1])
	return fallback


## Boot straight into a named UI state and save a PNG. Used to eyeball the
## interface from a headless build, so a change can be checked without anyone
## sitting in front of the game.
func _screenshot_mode(path: String, state_name: String) -> void:
	# Hand every seat to a bot and let the real turn driver run, so the async
	# loop that plays a bot turn gets exercised and not just its logic.
	if state_name == "bots":
		new_game(6, [], 20260826, true)
		await get_tree().create_timer(12.0).timeout
		await _write_shot(path)
		return

	if state_name == "setup":
		# The claiming round, partway through, with the human to move.
		busy = true
		new_game(6, [0], 20260826)
		var bot := Bot.new()
		while gs.phase == GameState.PHASE_CLAIM and gs.owner.values().count(GameState.UNCLAIMED) > 20:
			gs.claim(bot.claim_choice(gs))
		while gs.current != 0:
			gs.claim(bot.claim_choice(gs))
		_refresh()
		await _write_shot(path)
		return

	busy = true          # keep the bot driver out of the way
	new_game(6, [0], 20260826, true)
	# The opening roll picks who starts; the shots below want the human on move.
	if gs.current != 0:
		gs.first_seat = 0
		gs.current = 0
		gs.begin_turn()
	match state_name:
		"cards":
			gs.hands[gs.current] = [
				gs.deck[0], gs.deck[1], gs.deck[2], {"terr": "", "design": Rules.WILD},
			]
			show_cards = true
		"select":
			selected = Rules.territories_of(gs.owner, 0)[0]
		"attack":
			gs.pool = 0
			gs.set_phase(GameState.PHASE_ATTACK)
			for id in Rules.territories_of(gs.owner, 0):
				if Rules.can_attack_from(gs.owner, gs.armies, 0, id):
					gs.armies[id] = maxi(int(gs.armies[id]), 6)
					source = id
					for n in World.neighbours(id):
						if gs.owner[n] != 0:
							selected = n
							break
					break
		"combat":
			gs.pool = 0
			gs.set_phase(GameState.PHASE_ATTACK)
			for id in Rules.territories_of(gs.owner, 0):
				var target := ""
				for n in World.neighbours(id):
					if gs.owner[n] != 0:
						target = n
						break
				if target == "":
					continue
				# Guarantee three attacking dice against two defending.
				gs.armies[id] = 8
				gs.armies[target] = maxi(int(gs.armies[target]), 2)
				source = id
				var info := gs.attack(id, target)
				if not info.is_empty():
					var built := _build_combat_panel(info)
					_fill_dice(built["atk"], info["atk"], true)
					_fill_dice(built["def"], info["def"], false)
					(built["result"] as Label).text = info["text"]
					(built["title"] as Label).text = (
						"Territory taken" if info["captured"] else "They held"
					)
					var cta := built["cta"] as Button
					cta.text = "Carry on"
					cta.disabled = false
					if not gs.pending_occupy.is_empty():
						_offer_move_in(built)
				break
		"fortify":
			gs.pool = 0
			gs.set_phase(GameState.PHASE_FORTIFY)
			for id in Rules.territories_of(gs.owner, 0):
				if Rules.can_fortify_from(gs.owner, gs.armies, 0, id):
					gs.armies[id] = maxi(int(gs.armies[id]), 5)
					source = id
					for n in World.neighbours(id):
						if gs.owner[n] == 0:
							selected = n
							break
					break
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
	print("wrote %s (turn %d, %s to move)" % [path, gs.turn_number, gs.seat_name(gs.current)])
	get_tree().quit(0 if err == OK else 1)


# --- construction ------------------------------------------------------------

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Palette.BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var root := Kit.vbox(0)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	root.add_child(Kit.spacer(18.0))
	root.add_child(_build_header())
	root.add_child(_build_chips())
	root.add_child(_build_map())
	root.add_child(_build_bottom())

	# A bottom-aligned column, so the sheet sizes to its own content instead of
	# being pinned to a guessed height.
	sheet_host = VBoxContainer.new()
	sheet_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sheet_host.offset_left = 10
	sheet_host.offset_right = -10
	sheet_host.offset_bottom = -132
	sheet_host.alignment = BoxContainer.ALIGNMENT_END
	sheet_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sheet_host)

	overlay = Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)


func _build_header() -> Control:
	var wrap := MarginContainer.new()
	wrap.add_theme_constant_override("margin_left", 16)
	wrap.add_theme_constant_override("margin_right", 16)
	wrap.add_theme_constant_override("margin_top", 2)
	wrap.add_theme_constant_override("margin_bottom", 8)

	var row := Kit.hbox(10)
	var left := Kit.vbox(3)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kicker = Kit.kicker("Turn 1")
	title = Kit.label("Place your armies", 20, Palette.TEXT, "medium")
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	left.add_child(kicker)
	left.add_child(title)

	var right := Kit.vbox(4)
	right.alignment = BoxContainer.ALIGNMENT_BEGIN
	var pill := Kit.panel(Color(0, 0, 0, 0), Palette.BORDER_MID, 999, 8)
	pill.size_flags_horizontal = Control.SIZE_SHRINK_END
	seat_pill = Kit.label("Rook", 11, Palette.TEXT_BRIGHT)
	pill.add_child(seat_pill)
	seat_note = Kit.label("your move", 10, Palette.TEXT_DIM)
	seat_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(pill)
	right.add_child(seat_note)

	row.add_child(left)
	row.add_child(right)
	wrap.add_child(row)
	return wrap


func _build_chips() -> Control:
	var wrap := MarginContainer.new()
	wrap.add_theme_constant_override("margin_left", 16)
	wrap.add_theme_constant_override("margin_right", 16)
	wrap.add_theme_constant_override("margin_bottom", 8)
	chips = Kit.hbox(5)
	wrap.add_child(chips)
	return wrap


func _build_map() -> Control:
	map = MapView.new()
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map.territory_tapped.connect(_on_territory_tapped)
	map.background_tapped.connect(_on_background_tapped)

	# Zoom controls, top right of the map.
	var tools := Kit.vbox(6)
	tools.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	tools.offset_left = -44
	tools.offset_top = 10
	tools.offset_right = -10
	# Three 34px buttons with two 6px gaps - without an explicit bottom the
	# container collapses and stacks them on top of each other.
	tools.offset_bottom = 10 + 34 * 3 + 6 * 2
	for spec in [["+", func(): map.zoom_by(1.25)], ["−", func(): map.zoom_by(0.8)],
			["FIT", func(): map.fit_view()]]:
		var b := Button.new()
		b.text = spec[0]
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(34, 34)
		b.add_theme_font_override("font", Kit.font("medium"))
		b.add_theme_font_size_override("font_size", 15 if spec[0] != "FIT" else 9)
		var ink: Color = Palette.ACCENT if spec[0] == "FIT" else Palette.TEXT_BRIGHT
		b.add_theme_color_override("font_color", ink)
		b.add_theme_color_override("font_hover_color", Palette.ACCENT_300)
		b.add_theme_color_override("font_pressed_color", Palette.ACCENT_300)
		var box := Kit.flat(Palette.with_alpha(Palette.BG, 0.82), Palette.BORDER_MID)
		box.content_margin_left = 0
		box.content_margin_right = 0
		b.add_theme_stylebox_override("normal", box)
		b.add_theme_stylebox_override("hover", Kit.flat(Palette.PANEL, Palette.BORDER_HI))
		b.add_theme_stylebox_override("pressed", Kit.flat(Palette.PANEL, Palette.ACCENT))
		b.pressed.connect(spec[1])
		tools.add_child(b)
	map.add_child(tools)

	# Running commentary, bottom left.
	var tick_panel := Kit.panel(Palette.with_alpha(Palette.PANEL, 0.86), Palette.BORDER, 8, 8)
	tick_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	tick_panel.offset_left = 10
	tick_panel.offset_top = -58
	tick_panel.offset_bottom = -10
	tick_panel.offset_right = 248
	tick_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ticker = Kit.label("", 11, Palette.TEXT_MUTED)
	ticker.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ticker.custom_minimum_size = Vector2(220, 0)
	ticker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tick_panel.add_child(ticker)
	map.add_child(tick_panel)
	return map


func _build_bottom() -> Control:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Palette.PANEL
	sb.border_color = Palette.BORDER
	sb.border_width_top = 1
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", sb)

	var col := Kit.vbox(11)

	# Phase selector - a pill track with three segments.
	var track := PanelContainer.new()
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Palette.DEEP
	tsb.border_color = Palette.BORDER
	tsb.set_border_width_all(1)
	tsb.set_corner_radius_all(999)
	tsb.content_margin_left = 3
	tsb.content_margin_right = 3
	tsb.content_margin_top = 3
	tsb.content_margin_bottom = 3
	track.add_theme_stylebox_override("panel", tsb)
	phase_row = Kit.hbox(4)
	track.add_child(phase_row)
	col.add_child(track)

	var row := Kit.hbox(10)
	row.custom_minimum_size = Vector2(0, 44)
	row.alignment = BoxContainer.ALIGNMENT_CENTER

	pool_chip = Kit.panel(Palette.with_alpha(Palette.ACCENT, 0.14), Palette.ACCENT_600, 10, 6)
	pool_chip.custom_minimum_size = Vector2(46, 44)
	pool_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	pool_chip.gui_input.connect(_on_pool_input)
	var pc := Kit.vbox(0)
	pool_count = Kit.label("0", 16, Palette.ACCENT_300, "semibold")
	pool_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var drag_hint := Kit.label("DRAG", 8, Palette.ACCENT, "regular", 0.8)
	drag_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pc.add_child(pool_count)
	pc.add_child(drag_hint)
	pool_chip.add_child(pc)
	row.add_child(pool_chip)

	# Your Risk cards: how many, and a tap opens the hand to trade.
	cards_btn = Kit.button("0 cards", "secondary")
	cards_btn.custom_minimum_size = Vector2(0, 44)
	cards_btn.pressed.connect(func():
		show_cards = not show_cards
		selected = ""
		_refresh()
	)
	row.add_child(cards_btn)

	hint = Kit.label("", 12, Palette.TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(hint)

	primary = Kit.button("To attack", "primary")
	primary.pressed.connect(_on_primary)
	row.add_child(primary)

	col.add_child(row)
	panel.add_child(col)
	return panel


# --- game lifecycle ----------------------------------------------------------

func new_game(count: int, humans: Array, seed_value: int = 0, deal: bool = false) -> void:
	player_count = count
	human_seats = humans
	gs = GameState.new(seed_value)
	gs.setup(count, humans, deal)
	bots.clear()
	for i in count:
		if not (i in humans):
			bots[i] = Bot.new()
	gs.game_over.connect(_on_game_over)
	map.state = gs
	selected = ""
	source = ""
	show_cards = false
	_rebuild_chips()
	_rebuild_phases()
	_refresh()
	# Screenshot mode sets busy first so the bots stay still for the picture.
	if not busy:
		_maybe_run_bot()


func _on_game_over(seat: int) -> void:
	busy = true
	_show_victory(seat)


# --- refresh -----------------------------------------------------------------

func _rebuild_chips() -> void:
	for c in chips.get_children():
		c.queue_free()
	for seat in gs.seats.size():
		var chip := PanelContainer.new()
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.name = "chip%d" % seat
		var col := Kit.vbox(3)
		var top := Kit.hbox(4)
		var dot := ColorRect.new()
		dot.custom_minimum_size = Vector2(7, 7)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.color = Palette.seat_color(seat)
		top.add_child(dot)
		var nm := Kit.label(gs.seat_name(seat), 9, Palette.TEXT_BRIGHT, "medium")
		nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(nm)
		col.add_child(top)
		var stat := Kit.label("0 · 0a", 10, Palette.TEXT_MUTED)
		# Six chips share a phone's width; never let the numbers widen the row.
		stat.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		stat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(stat)
		chip.add_child(col)
		chips.add_child(chip)


func _refresh_chips() -> void:
	for seat in gs.seats.size():
		var chip := chips.get_node_or_null("chip%d" % seat) as PanelContainer
		if chip == null:
			continue
		var held := Rules.territories_of(gs.owner, seat).size()
		var army := Rules.army_total(gs.owner, gs.armies, seat)
		var alive: bool = gs.seats[seat]["alive"]
		var is_turn: bool = seat == gs.current and gs.winner_seat == -1

		var col := chip.get_child(0)
		# Card counts are public at the table; what is on them is not.
		var cards: int = gs.hands[seat].size()
		(col.get_child(1) as Label).text = (
			"%d·%da·%dc" % [held, army, cards] if cards > 0 else "%d · %da" % [held, army]
		)
		var nm := col.get_child(0).get_child(1) as Label
		nm.add_theme_color_override(
			"font_color", Palette.TEXT_BRIGHT if alive else Palette.TEXT_FAINT
		)

		var sb := StyleBoxFlat.new()
		sb.bg_color = (
			Palette.with_alpha(Palette.seat_color(seat), 0.12) if is_turn else Palette.PANEL
		)
		sb.border_color = Palette.seat_color(seat) if is_turn else Palette.BORDER
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(8)
		sb.content_margin_left = 7
		sb.content_margin_right = 7
		sb.content_margin_top = 6
		sb.content_margin_bottom = 7
		chip.add_theme_stylebox_override("panel", sb)
		chip.modulate = Color(1, 1, 1, 1.0 if alive else 0.42)


func _rebuild_phases() -> void:
	for c in phase_row.get_children():
		c.queue_free()
	for spec in [
		[GameState.PHASE_DEPLOY, "Deploy"],
		[GameState.PHASE_ATTACK, "Attack"],
		[GameState.PHASE_FORTIFY, "Fortify"],
	]:
		var b := Button.new()
		b.text = spec[1]
		b.name = "phase_%s" % spec[0]
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_override("font", Kit.font("medium"))
		b.add_theme_font_size_override("font_size", 12)
		var key: String = spec[0]
		b.pressed.connect(func(): _on_phase_pressed(key))
		phase_row.add_child(b)


func _refresh_phases() -> void:
	for spec in [GameState.PHASE_DEPLOY, GameState.PHASE_ATTACK, GameState.PHASE_FORTIFY]:
		var b := phase_row.get_node_or_null("phase_%s" % spec) as Button
		if b == null:
			continue
		var on: bool = gs.phase == spec
		var ink: Color = Palette.ACCENT_300 if on else Palette.TEXT_DIM
		b.add_theme_color_override("font_color", ink)
		b.add_theme_color_override("font_hover_color", Palette.ACCENT_300)
		b.add_theme_color_override("font_pressed_color", Palette.ACCENT_300)
		var box := Kit.flat(
			Palette.with_alpha(Palette.ACCENT, 0.16) if on else Color(0, 0, 0, 0),
			Palette.ACCENT_600 if on else Color(0, 0, 0, 0),
			999
		)
		box.content_margin_top = 7
		box.content_margin_bottom = 7
		b.add_theme_stylebox_override("normal", box)
		b.add_theme_stylebox_override("hover", box)
		b.add_theme_stylebox_override("pressed", box)


func _refresh() -> void:
	if gs == null:
		return
	var mine: bool = gs.current in human_seats
	var setup := gs.in_setup()
	kicker.text = "SETUP" if setup else ("TURN %d" % gs.turn_number).to_upper()
	title.text = PHASE_TITLES.get(gs.phase, "")
	seat_pill.text = gs.seat_name(gs.current)
	seat_pill.add_theme_color_override("font_color", gs.seat_color(gs.current))
	seat_note.text = "your move" if mine else "thinking…"
	ticker.text = gs.ticker

	# The stack to drag: opening armies during setup, new armies in a turn.
	var stack: int = int(gs.setup_left[gs.current]) if setup else gs.pool
	pool_chip.visible = mine and stack > 0 and gs.phase != GameState.PHASE_FORTIFY
	pool_count.text = str(stack)
	phase_row.get_parent().visible = not setup

	# Whose hand the Cards button shows: the seat on the move if it is human,
	# otherwise the first human at the table.
	var viewer := _hand_viewer()
	cards_btn.visible = not setup and viewer >= 0
	if viewer >= 0:
		var held: int = gs.hands[viewer].size()
		cards_btn.text = "%d %s" % [held, "card" if held == 1 else "cards"]

	if not mine:
		hint.text = "%s is taking their turn." % gs.seat_name(gs.current)
	else:
		match gs.phase:
			GameState.PHASE_CLAIM:
				hint.text = "Tap an empty territory to claim it with one army."
			GameState.PHASE_PLACE:
				hint.text = "Add one army to a territory you hold. %d left." % stack
			GameState.PHASE_DEPLOY:
				if gs.must_trade():
					hint.text = "Five cards in hand: trade in a set before you go on."
				elif gs.pool > 0:
					hint.text = "Drag the stack onto a territory you hold, or tap one and place."
				else:
					hint.text = "All placed. On to the fun part."
			GameState.PHASE_ATTACK:
				if gs.forced_trade:
					hint.text = "Six cards or more: trade sets until you hold four or fewer."
				elif gs.pool > 0:
					hint.text = "Place your new armies before the next attack."
				else:
					hint.text = (
						"Tap a glowing neighbour to roll against it." if source != ""
						else "Tap one of yours with 2+ armies to muster."
					)
			GameState.PHASE_FORTIFY:
				hint.text = (
					"Tap an adjacent territory of yours to send armies." if source != ""
					else "One move, then the turn passes. Choose well."
				)

	match gs.phase:
		GameState.PHASE_CLAIM, GameState.PHASE_PLACE:
			primary.text = "Auto-place"
			primary.disabled = not mine
		GameState.PHASE_DEPLOY:
			if gs.must_trade():
				primary.text = "Trade first"
			else:
				primary.text = "Deploy first" if gs.pool > 0 else "To attack"
			primary.disabled = gs.pool > 0 or gs.must_trade() or not mine
		GameState.PHASE_ATTACK:
			primary.text = "To fortify"
			primary.disabled = not mine or gs.pool > 0 or gs.forced_trade
		_:
			primary.text = "End turn"
			primary.disabled = not mine

	# A forced trade opens the hand by itself.
	if mine and gs.must_trade() and not busy:
		show_cards = true

	map.selected = selected
	map.source = source
	# The sheet covers the commentary, so get it out of the way.
	ticker.get_parent().visible = (selected == "" and not show_cards) or gs.winner_seat != -1
	map.queue_redraw()
	_refresh_chips()
	_refresh_phases()
	_rebuild_sheet()


# --- the contextual sheet ----------------------------------------------------

func _hand_viewer() -> int:
	if gs.current in human_seats:
		return gs.current
	return human_seats[0] if not human_seats.is_empty() else -1


func _rebuild_sheet() -> void:
	for c in sheet_host.get_children():
		c.queue_free()
	if gs.winner_seat != -1:
		return
	if show_cards and _hand_viewer() >= 0:
		_build_cards_sheet()
		return
	if selected == "":
		return

	var seat: int = gs.current
	var owner_seat: int = gs.owner[selected]
	var mine: bool = owner_seat == seat
	var human_turn: bool = seat in human_seats
	var is_target: bool = source != "" and World.are_adjacent(source, selected)

	var card := Kit.panel(Palette.with_alpha(Palette.PANEL, 0.97), Palette.BORDER_MID, 14, 13)
	card.mouse_filter = Control.MOUSE_FILTER_STOP

	var col := Kit.vbox(10)

	# Header row: name, continent line, garrison, dismiss.
	var head := Kit.hbox(8)
	var name_col := Kit.vbox(4)
	name_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_row := Kit.hbox(7)
	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(8, 8)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.color = Palette.seat_color(owner_seat)
	name_row.add_child(dot)
	var nm := Kit.label(World.terr_name(selected), 16, Palette.TEXT, "medium")
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# Ellipsis trimming makes a Label report no minimum width, so without this
	# the name collapses to nothing inside the row.
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(nm)
	name_col.add_child(name_row)
	var code := World.continent_of(selected)
	var held_by := "unclaimed"
	if mine:
		held_by = "yours"
	elif owner_seat != GameState.UNCLAIMED:
		held_by = gs.seat_name(owner_seat)
	name_col.add_child(Kit.label(
		"%s · +%d for the full set · %s" % [
			World.CONTINENTS[code]["name"], World.CONTINENTS[code]["bonus"], held_by,
		], 11, Palette.TEXT_MUTED
	))
	head.add_child(name_col)

	var count_col := Kit.vbox(0)
	var big := Kit.label(str(int(gs.armies[selected])), 19, Palette.seat_color(owner_seat), "semibold")
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count_col.add_child(big)
	var cap := Kit.kicker("armies", Palette.TEXT_DIM)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count_col.add_child(cap)
	head.add_child(count_col)

	var close := Kit.button("✕", "secondary")
	close.custom_minimum_size = Vector2(26, 26)
	close.pressed.connect(func(): selected = ""; _refresh())
	head.add_child(close)
	col.add_child(head)

	if human_turn:
		_add_sheet_actions(col, mine, is_target)

	card.add_child(col)
	sheet_host.add_child(card)


func _add_sheet_actions(col: VBoxContainer, mine: bool, is_target: bool) -> void:
	var seat: int = gs.current

	# Setup: claim an empty square, or add one opening army to your own.
	if gs.phase == GameState.PHASE_CLAIM:
		if gs.owner[selected] == GameState.UNCLAIMED:
			var take := Kit.button("Claim %s" % World.terr_name(selected), "primary")
			take.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			take.pressed.connect(func(): _setup_move(selected))
			col.add_child(take)
		else:
			col.add_child(_note("Already claimed. Pick an empty territory."))
		return
	if gs.phase == GameState.PHASE_PLACE:
		if mine:
			var add := Kit.button("Add 1 army", "primary")
			add.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			add.pressed.connect(func(): _setup_move(selected))
			col.add_child(add)
		else:
			col.add_child(_note("Opening armies go on your own territories."))
		return

	# Deploy: place one, or dump the lot. Mid-attack too, after a forced trade.
	var placing: bool = (
		gs.phase == GameState.PHASE_DEPLOY
		or (gs.phase == GameState.PHASE_ATTACK and not gs.forced_trade)
	)
	if placing and mine and gs.pool > 0:
		var row := Kit.hbox(7)
		var one := Kit.button("Place 1", "secondary")
		one.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		one.pressed.connect(func(): gs.deploy(selected, 1); _refresh())
		var all := Kit.button("Place all %d" % gs.pool, "primary")
		all.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		all.pressed.connect(func(): gs.deploy(selected, gs.pool); _refresh())
		row.add_child(one)
		row.add_child(all)
		col.add_child(row)
		return

	# Muster: choose where an attack or a fortify starts from.
	var can_pick: bool = (
		Rules.can_attack_from(gs.owner, gs.armies, seat, selected)
		if gs.phase == GameState.PHASE_ATTACK
		else Rules.can_fortify_from(gs.owner, gs.armies, seat, selected)
	)
	if mine and can_pick and source != selected and gs.phase != GameState.PHASE_DEPLOY:
		if not (gs.phase == GameState.PHASE_FORTIFY and gs.has_fortified):
			var pick := Kit.button("Muster here", "primary")
			pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pick.pressed.connect(func():
				source = selected
				attack_dice = 0
				gs.ticker = "Mustered in %s. Pick a neighbour." % World.terr_name(selected)
				_refresh()
			)
			col.add_child(pick)

	# Strike: choose the dice, see the odds, then roll.
	if gs.can_attack_now() and not mine and is_target and source != "":
		var most := Rules.attack_dice(int(gs.armies[source]))
		var a_dice := most if attack_dice <= 0 or attack_dice > most else attack_dice
		var d_dice := Rules.defend_dice(int(gs.armies[selected]))
		var box := Kit.panel(Palette.with_alpha(Palette.ACCENT, 0.10), Palette.ACCENT_800, 9, 10)
		var bcol := Kit.vbox(9)
		var odds := Kit.label(
			"%d %s from %s against %d. %s" % [
				a_dice, "die" if a_dice == 1 else "dice", World.terr_name(source), d_dice,
				"The maths likes you." if int(gs.armies[source]) - 1 > int(gs.armies[selected])
				else "The maths is being polite about it.",
			], 11, Palette.TEXT_BRIGHT
		)
		odds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bcol.add_child(odds)
		# More dice, better odds - but more to lose, and more must move in.
		if most > 1:
			var drow := Kit.hbox(6)
			drow.add_child(Kit.label("Dice", 11, Palette.TEXT_DIM))
			for n in range(1, most + 1):
				var b := Kit.button(str(n), "primary" if n == a_dice else "secondary")
				b.custom_minimum_size = Vector2(36, 30)
				var pick := n
				b.pressed.connect(func(): attack_dice = pick; _refresh())
				drow.add_child(b)
			bcol.add_child(drow)
		var brow := Kit.hbox(7)
		var back := Kit.button("Back off", "ghost")
		back.pressed.connect(func(): source = ""; _refresh())
		var go := Kit.button("Roll the bones", "primary")
		go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		go.pressed.connect(func(): _strike(source, selected, a_dice))
		brow.add_child(back)
		brow.add_child(go)
		bcol.add_child(brow)
		box.add_child(bcol)
		col.add_child(box)

	# Fortify: shuffle armies along.
	if (
		gs.phase == GameState.PHASE_FORTIFY and mine and is_target
		and source != "" and source != selected and int(gs.armies[source]) > 1
		and not gs.has_fortified
	):
		var most := int(gs.armies[source]) - 1
		var row := Kit.hbox(7)
		var one := Kit.button("Send 1", "secondary")
		one.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		one.pressed.connect(func(): _fortify(source, selected, 1))
		var lots := Kit.button("Send %d" % most, "primary")
		lots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lots.pressed.connect(func(): _fortify(source, selected, most))
		row.add_child(one)
		row.add_child(lots)
		col.add_child(row)

	# Why nothing is on offer.
	var note := ""
	if gs.phase == GameState.PHASE_ATTACK and not mine and not is_target:
		note = "Not adjacent to your muster. Pick one of your own territories first."
	elif gs.phase == GameState.PHASE_DEPLOY and not mine:
		note = "Enemy ground. Come back in the attack phase."
	elif gs.phase == GameState.PHASE_FORTIFY and gs.has_fortified:
		note = "You have already moved this turn."
	if note != "":
		col.add_child(_note(note))


func _note(text: String) -> Label:
	var n := Kit.label(text, 11, Palette.TEXT_DIM)
	n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return n


## The hand: every card, and a button to cash in the best set it holds.
func _build_cards_sheet() -> void:
	var seat := _hand_viewer()
	var hand: Array = gs.hands[seat]
	var card := Kit.panel(Palette.with_alpha(Palette.PANEL, 0.97), Palette.BORDER_MID, 14, 13)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var col := Kit.vbox(9)

	var head := Kit.hbox(8)
	var ttl := Kit.label("Risk cards", 16, Palette.TEXT, "medium")
	ttl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(ttl)
	head.add_child(Kit.label("next set +%d" % gs.next_trade_value(), 11, Palette.ACCENT_300))
	var close := Kit.button("✕", "secondary")
	close.custom_minimum_size = Vector2(26, 26)
	close.pressed.connect(func(): show_cards = false; _refresh())
	head.add_child(close)
	col.add_child(head)

	if hand.is_empty():
		col.add_child(_note("No cards yet. Take a territory in a turn to earn one."))
	else:
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 6)
		for c in hand:
			var chip := Kit.panel(Palette.DEEP, Palette.BORDER, 8, 7)
			chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var ccol := Kit.vbox(1)
			var design := int(c["design"])
			ccol.add_child(Kit.kicker(Rules.DESIGN_NAMES[design], Palette.ACCENT_300))
			var where := "any set" if design == Rules.WILD else World.terr_name(c["terr"])
			var ink: Color = Palette.TEXT_BRIGHT
			if design != Rules.WILD and gs.owner.get(c["terr"], -1) == seat:
				ink = Palette.seat_color(seat)
				where += " ✓"
			var l := Kit.label(where, 12, ink)
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			ccol.add_child(l)
			chip.add_child(ccol)
			grid.add_child(chip)
		col.add_child(grid)

	var my_turn: bool = seat == gs.current
	if my_turn and gs.can_trade():
		var trade := Kit.button("Trade a set for %d armies" % gs.next_trade_value(), "primary")
		trade.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		trade.pressed.connect(func():
			gs.trade()
			if not gs.can_trade():
				show_cards = false
			_refresh()
		)
		col.add_child(trade)
	elif not Rules.sets_in(hand).is_empty():
		col.add_child(_note("Sets can be traded at the start of your turn."))
	else:
		col.add_child(_note(
			"Sets: three alike, one of each, or any two with a wild. ✓ marks ground you hold: +2 there."
		))

	card.add_child(col)
	sheet_host.add_child(card)


# --- player actions ----------------------------------------------------------

func _on_territory_tapped(id: String) -> void:
	if busy or gs.winner_seat != -1:
		return
	map.ping(World.centroid(id), Palette.seat_color(gs.owner[id]))
	selected = id
	_refresh()


func _on_background_tapped() -> void:
	if busy:
		return
	selected = ""
	_refresh()


func _on_phase_pressed(p: String) -> void:
	if busy or not (gs.current in human_seats):
		return
	gs.set_phase(p)
	source = ""
	selected = ""
	_refresh()


func _on_primary() -> void:
	if busy or not (gs.current in human_seats):
		return
	match gs.phase:
		GameState.PHASE_CLAIM, GameState.PHASE_PLACE:
			_auto_place()
			return
		GameState.PHASE_DEPLOY:
			gs.set_phase(GameState.PHASE_ATTACK)
		GameState.PHASE_ATTACK:
			gs.set_phase(GameState.PHASE_FORTIFY)
		_:
			gs.end_turn()
	source = ""
	selected = ""
	_refresh()
	_maybe_run_bot()


func _fortify(from_id: String, to_id: String, n: int) -> void:
	gs.fortify(from_id, to_id, n)
	source = ""
	_refresh()


## One claim or one opening army, then the bots take their goes until it comes
## back round.
func _setup_move(id: String) -> void:
	var ok: bool = gs.claim(id) if gs.phase == GameState.PHASE_CLAIM else gs.place(id)
	if not ok:
		return
	map.ping(World.centroid(id), Palette.seat_color(gs.owner[id]))
	selected = ""
	_refresh()
	_maybe_run_bot()


## Hand the human's remaining setup to the bot logic: every claim and opening
## army they still have to make, chosen as a bot would.
func _auto_place() -> void:
	var me: int = gs.current
	var helper := Bot.new()
	bots[me] = helper
	gs.seats[me]["is_bot"] = true
	selected = ""
	_refresh()
	await _run_bot_turn(true)
	# Back in charge once the war itself starts.
	gs.seats[me]["is_bot"] = false
	bots.erase(me)
	_refresh()
	_maybe_run_bot()


# --- drag a stack onto the map -----------------------------------------------

func _on_pool_input(event: InputEvent) -> void:
	if busy or not (gs.current in human_seats) or not pool_chip.visible:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		if (event as InputEventMouseButton).pressed:
			dragging = true
			drag_pos = get_global_mouse_position()
			queue_redraw()
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		dragging = true
		drag_pos = (event as InputEventScreenTouch).position
		queue_redraw()


func _input(event: InputEvent) -> void:
	if not dragging:
		return
	if event is InputEventMouseMotion:
		drag_pos = get_global_mouse_position()
		queue_redraw()
	elif event is InputEventScreenDrag:
		drag_pos = (event as InputEventScreenDrag).position
		queue_redraw()
	elif (
		(event is InputEventMouseButton
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
			and not (event as InputEventMouseButton).pressed)
		or (event is InputEventScreenTouch and not (event as InputEventScreenTouch).pressed)
	):
		dragging = false
		_drop_stack(drag_pos)
		queue_redraw()


func _drop_stack(at: Vector2) -> void:
	var local := at - map.global_position
	if local.x < 0.0 or local.y < 0.0 or local.x > map.size.x or local.y > map.size.y:
		return
	var id := map.territory_at(local)
	if id == "":
		return
	if gs.in_setup():
		_setup_move(id)
		return
	if gs.owner[id] != gs.current:
		gs.ticker = "That one is not yours. Try elsewhere."
		_refresh()
		return
	map.ping(World.centroid(id), Palette.ACCENT_300)
	gs.deploy(id, 1)
	selected = id
	_refresh()


func _draw() -> void:
	if not dragging:
		return
	var p := drag_pos - global_position
	draw_circle(p, 20.0, Palette.with_alpha(Palette.ACCENT, 0.9))
	draw_arc(p, 20.0, 0.0, TAU, 28, Palette.ACCENT_300, 1.0, true)
	var f := Kit.font("semibold")
	var m := f.get_string_size("1", HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
	draw_string(f, p + Vector2(-m.x * 0.5, m.y * 0.34), "1",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.DEEP)


# --- combat ------------------------------------------------------------------

func _strike(from_id: String, to_id: String, dice: int = 0) -> void:
	if busy:
		return
	var info := gs.attack(from_id, to_id, dice)
	if info.is_empty():
		return
	_run_combat(info)


## The roll is already decided; the tumble is theatre, exactly as in the design.
func _run_combat(info: Dictionary) -> void:
	busy = true
	var built := _build_combat_panel(info)
	var card: Control = built["card"]
	var atk_row: HBoxContainer = built["atk"]
	var def_row: HBoxContainer = built["def"]
	var result: Label = built["result"]
	var cta: Button = built["cta"]

	var shuffle := GameRng.new()
	for i in DICE_FRAMES:
		_fill_dice(atk_row, shuffle.dice((info["atk"] as Array).size()), true)
		_fill_dice(def_row, shuffle.dice((info["def"] as Array).size()), false)
		await get_tree().create_timer(DICE_TICK).timeout
		if not is_instance_valid(card):
			return

	_fill_dice(atk_row, info["atk"], true)
	_fill_dice(def_row, info["def"], false)
	result.text = info["text"]
	cta.disabled = false
	(built["title"] as Label).text = "Territory taken" if info["captured"] else "They held"
	if not gs.pending_occupy.is_empty():
		_offer_move_in(built)
	else:
		cta.text = "Carry on"
	_refresh()


## After a capture: at least the dice rolled must walk in, and up to all but
## one may. Starts at the most, which is usually the right call.
func _offer_move_in(built: Dictionary) -> void:
	var p: Dictionary = gs.pending_occupy
	var move: Dictionary = built["move"]
	move["n"] = int(p["max"])
	var row: HBoxContainer = built["move_row"]
	var count: Label = built["move_count"]
	var cta: Button = built["cta"]
	var show := func():
		count.text = str(int(move["n"]))
		cta.text = "Move %d into %s" % [int(move["n"]), World.terr_name(p["to"])]
	var less := Kit.button("−", "secondary")
	less.custom_minimum_size = Vector2(40, 34)
	less.pressed.connect(func():
		move["n"] = maxi(int(p["min"]), int(move["n"]) - 1)
		show.call()
	)
	var more := Kit.button("+", "secondary")
	more.custom_minimum_size = Vector2(40, 34)
	more.pressed.connect(func():
		move["n"] = mini(int(p["max"]), int(move["n"]) + 1)
		show.call()
	)
	row.add_child(Kit.label("Armies moving in (%d–%d)" % [int(p["min"]), int(p["max"])],
		11, Palette.TEXT_MUTED))
	row.add_child(less)
	row.add_child(count)
	row.add_child(more)
	row.visible = true
	show.call()


func _build_combat_panel(info: Dictionary) -> Dictionary:
	var shade := ColorRect.new()
	shade.color = Palette.with_alpha(Color("#0e0f18"), 0.82)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(shade)

	var card := Kit.panel(Palette.PANEL, Palette.BORDER_HI, 14, 16)
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card.offset_left = -170
	card.offset_right = 170
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	shade.add_child(card)

	var col := Kit.vbox(5)
	var kick := Kit.kicker(
		"%s → %s" % [World.terr_name(info["from"]), World.terr_name(info["to"])]
	)
	kick.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(kick)
	var ttl := Kit.label("Dice in the air", 17, Palette.TEXT, "medium")
	ttl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(ttl)

	col.add_child(Kit.spacer(11.0))
	var dice_row := Kit.hbox(12)
	dice_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var atk_row := Kit.hbox(6)
	var vs := Kit.label("VS", 11, Palette.TEXT_FAINT, "regular", 1.2)
	var def_row := Kit.hbox(6)
	dice_row.add_child(atk_row)
	dice_row.add_child(vs)
	dice_row.add_child(def_row)
	col.add_child(dice_row)

	col.add_child(Kit.spacer(10.0))
	var result := Kit.label("Rolling…", 12, Palette.TEXT_BRIGHT)
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result.custom_minimum_size = Vector2(0, 40)
	col.add_child(result)

	# How many walk into a captured territory; filled in only after a capture.
	var move := {"n": 0}
	var move_row := Kit.hbox(8)
	move_row.alignment = BoxContainer.ALIGNMENT_CENTER
	move_row.visible = false
	var move_count := Kit.label("0", 18, Palette.ACCENT_300, "semibold")
	move_count.custom_minimum_size = Vector2(30, 0)
	move_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(move_row)

	var cta := Kit.button("Rolling…", "primary")
	cta.disabled = true
	cta.pressed.connect(func():
		if not gs.pending_occupy.is_empty():
			gs.occupy(int(move["n"]))
		shade.queue_free()
		busy = false
		# Stay mustered if the attacker can still swing.
		if int(gs.armies[info["from"]]) < 2:
			source = ""
		selected = info["to"]
		_refresh()
	)
	col.add_child(cta)
	card.add_child(col)

	return {"card": card, "atk": atk_row, "def": def_row, "result": result,
		"cta": cta, "title": ttl, "move": move, "move_row": move_row, "move_count": move_count}


func _fill_dice(row: HBoxContainer, values: Array, attacking: bool) -> void:
	for c in row.get_children():
		c.queue_free()
	for v in values:
		var box := Kit.panel(
			Palette.with_alpha(Palette.ACCENT if attacking else Palette.TEXT_BRIGHT, 0.14),
			Palette.ACCENT_600 if attacking else Palette.BORDER_HI, 9, 0
		)
		box.custom_minimum_size = Vector2(40, 40)
		var l := Kit.label(
			str(v), 18, Palette.ACCENT_300 if attacking else Palette.TEXT_BRIGHT, "semibold"
		)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		box.add_child(l)
		row.add_child(box)


# --- bots --------------------------------------------------------------------

func _maybe_run_bot() -> void:
	if gs.winner_seat != -1 or not gs.is_bot_turn() or busy:
		return
	_run_bot_turn()


## The outer loop walks consecutive bot seats, the inner one plays a single turn.
## Both are loops rather than recursion: a stretch of bot turns can run to
## thousands of actions, and recursing would nest a coroutine for every one of
## them and leak the lot.
##
## `setup_only` stops the moment setup is over, for a human who handed their
## own claims and placements to the bot logic but wants to play the war.
func _run_bot_turn(setup_only: bool = false) -> void:
	busy = true
	while gs.is_bot_turn() and gs.winner_seat == -1 and (not setup_only or gs.in_setup()):
		selected = ""
		source = ""
		_refresh()
		# Setup is one army a go, so a long pause before each would drag.
		await get_tree().create_timer(SETUP_STEP if gs.in_setup() else TURN_PAUSE).timeout
		if not is_inside_tree():
			return

		var seat: int = gs.current
		if not bots.has(seat):
			break
		var was_setup := gs.in_setup()
		var guard := 0
		# end_turn (or a claim or placement) moves `current` on, which is what
		# breaks this loop.
		while gs.current == seat and gs.winner_seat == -1 and guard < 400:
			guard += 1
			var action := (bots[seat] as Bot).next_action(gs)
			Bot.apply(gs, action)
			var kind: String = action.get("kind", "")
			# Show where a bot is striking or settling, without the dice ceremony.
			if kind == "attack" or kind == "claim" or kind == "place":
				var at: String = action["to"] if kind == "attack" else action["id"]
				map.ping(World.centroid(at), Palette.seat_color(seat))
			_refresh()
			if not is_inside_tree():
				return
			if was_setup:
				break
			await get_tree().create_timer(BOT_STEP).timeout

	busy = false
	_refresh()


# --- victory -----------------------------------------------------------------

func _show_victory(seat: int) -> void:
	var shade := ColorRect.new()
	shade.color = Palette.with_alpha(Color("#0e0f18"), 0.88)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(shade)

	var card := Kit.panel(Palette.PANEL, Palette.BORDER_HI, 14, 18)
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card.offset_left = -150
	card.offset_right = 150
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	shade.add_child(card)

	var col := Kit.vbox(8)
	var k := Kit.kicker("the board is settled")
	k.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(k)
	var who := Kit.label("%s takes it" % gs.seat_name(seat), 22, gs.seat_color(seat), "medium")
	who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(who)
	var sub := Kit.label(
		"All 42 territories, after %d turns." % gs.turn_number, 12, Palette.TEXT_MUTED
	)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub)
	col.add_child(Kit.spacer(6.0))
	var again := Kit.button("Play again", "primary")
	again.pressed.connect(func():
		shade.queue_free()
		busy = false
		new_game(player_count, human_seats)
	)
	col.add_child(again)
	card.add_child(col)
