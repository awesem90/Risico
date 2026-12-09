## One match of Risico: who holds what, whose turn it is, and the moves.
##
## All mutation funnels through a handful of moves (claim, place, trade, deploy,
## attack, occupy, fortify, end_turn), each of which validates against Rules
## first. Keeping that funnel narrow is what lets build 2 re-implement the same
## entry points as Supabase RPCs without the UI noticing.
class_name GameState
extends RefCounted

signal changed
signal battle_resolved(info: Dictionary)
signal turn_started(seat: int)
signal seat_eliminated(seat: int)
signal game_over(seat: int)

## Setup: seats take turns claiming empty territories, then take turns placing
## the rest of their opening armies one at a time.
const PHASE_CLAIM := "claim"
const PHASE_PLACE := "place"
## A turn: get and place new armies, attack, then fortify.
const PHASE_DEPLOY := "deploy"
const PHASE_ATTACK := "attack"
const PHASE_FORTIFY := "fortify"
## Opening placement for the "everyone at once" start: each territory has one
## army, bots have placed the rest, and each player places theirs in secret.
const PHASE_SETUP := "setup"

const UNCLAIMED := -1

var owner: Dictionary = {}        ## territory id -> seat index, or UNCLAIMED
var armies: Dictionary = {}       ## territory id -> army count
var seats: Array = []             ## [{name, color, is_bot, alive}]
var current: int = 0              ## seat whose turn it is
var first_seat: int = 0           ## won the opening roll; takes the first turn
var phase: String = PHASE_DEPLOY
var pool: int = 0                 ## armies still to place this turn
var setup_left: Array = []        ## opening armies each seat has yet to place
var turn_number: int = 1          ## rounds elapsed, for display
var turn_id: int = 0              ## monotonic per-turn counter, never repeats
var ticker: String = ""
var winner_seat: int = -1
var took_territory: bool = false  ## captured anything this turn - earns a card
var card_drawn: bool = false      ## the one card a turn has been taken
var has_fortified: bool = false   ## fortify is one move per turn
var forced_trade: bool = false    ## won cards off a knocked-out seat: trade down
## A capture waiting for the attacker to say how many more armies walk in:
## {from, to, min, max}. The minimum has already moved.
var pending_occupy: Dictionary = {}
## Emoji left on a territory by whoever just took it: id -> {"e": text, "seat"}.
## They stay until the start of that player's next turn.
var marks: Dictionary = {}
var captured_ids: Array = []      ## territories taken this turn, for marks

var hands: Array = []             ## seat -> Array of card dictionaries
var deck: Array = []
var discard: Array = []
var sets_traded: int = 0          ## sets anyone has traded, which sets the price
var rng: GameRng


func _init(p_seed: int = 0) -> void:
	rng = GameRng.new(p_seed)


# --- setup -------------------------------------------------------------------

## Start a match. Everyone rolls a die and the highest roller places first. By
## default the board is then claimed and reinforced one army at a time in turn,
## as in the board game; `deal` instead deals the territories out and spreads
## the opening armies at random, for tests and screenshots. With `together` as
## well, the territories are dealt one army each, the bots place the rest of
## theirs, and every player places their own all at once (PHASE_SETUP).
func setup(player_count: int, human_seats: Array = [0], deal: bool = false,
		together: bool = false) -> void:
	seats.clear()
	hands.clear()
	for i in player_count:
		seats.append({
			"name": Palette.seat_name(i),
			"color": Palette.seat_color(i),
			"is_bot": not (i in human_seats),
			"alive": true,
		})
		hands.append([])
	deck = rng.shuffled(Rules.full_deck())
	discard.clear()
	sets_traded = 0
	winner_seat = -1
	turn_number = 1
	pending_occupy = {}
	forced_trade = false
	marks = {}
	captured_ids = []

	owner.clear()
	armies.clear()
	for id in World.ids():
		owner[id] = UNCLAIMED
		armies[id] = 0

	first_seat = _roll_for_first(player_count)
	var budget := Rules.starting_armies(player_count)
	setup_left.clear()
	for i in player_count:
		setup_left.append(budget)

	if deal and together:
		_deal_board(player_count, false)
		current = first_seat
		for seat in player_count:
			if seats[seat]["is_bot"]:
				_bot_place(seat)
		phase = PHASE_SETUP
		ticker = "Everyone places their opening armies."
		if setup_complete():
			finish_setup()
		else:
			changed.emit()
		return
	if deal:
		_deal_board(player_count)
		current = first_seat
		ticker = "%s rolled highest and opens. The board is dealt." % seats[first_seat]["name"]
		begin_turn()
		return

	current = first_seat
	phase = PHASE_CLAIM
	ticker = "%s rolled highest and claims first." % seats[first_seat]["name"]
	changed.emit()


## Everyone rolls one die; ties roll again among themselves.
func _roll_for_first(player_count: int) -> int:
	var contenders: Array = range(player_count)
	while contenders.size() > 1:
		var best := 0
		var top: Array = []
		for seat in contenders:
			var r := rng.die()
			if r > best:
				best = r
				top = [seat]
			elif r == best:
				top.append(seat)
		contenders = top
	return contenders[0]


func _deal_board(player_count: int, spread: bool = true) -> void:
	var ids := rng.shuffled(Array(World.ids()))
	for i in ids.size():
		var id: String = ids[i]
		# Deal from the first player round the table, as the cards would go.
		var seat := (first_seat + i) % player_count
		owner[id] = seat
		armies[id] = 1
		setup_left[seat] -= 1
	if not spread:
		return
	for seat in player_count:
		var mine := Rules.territories_of(owner, seat)
		while setup_left[seat] > 0:
			armies[rng.pick(mine)] += 1
			setup_left[seat] -= 1


func in_setup() -> bool:
	return phase == PHASE_CLAIM or phase == PHASE_PLACE or phase == PHASE_SETUP


## A bot's opening armies, one at a time onto whichever front needs it most.
func _bot_place(seat: int) -> void:
	var keep := current
	current = seat
	var brain := Bot.new()
	while setup_left[seat] > 0:
		var id := brain._front_choice(self)
		if id == "":
			break
		armies[id] += 1
		setup_left[seat] -= 1
	current = keep


## Place all of one player's opening armies at once: `placement` maps each of
## their territories to how many go on it, and must use up exactly what they
## have left.
func apply_setup(seat: int, placement: Dictionary) -> bool:
	if phase != PHASE_SETUP or seat < 0 or seat >= seats.size():
		return false
	var total := 0
	for id in placement:
		var n := int(placement[id])
		if owner.get(id, -1) != seat or n < 0:
			return false
		total += n
	if total != int(setup_left[seat]):
		return false
	for id in placement:
		armies[id] += int(placement[id])
	setup_left[seat] = 0
	changed.emit()
	return true


func setup_complete() -> bool:
	for n in setup_left:
		if int(n) > 0:
			return false
	return true


## Everyone has placed: the first player starts the war.
func finish_setup() -> void:
	if phase != PHASE_SETUP or not setup_complete():
		return
	current = first_seat
	ticker = "The board is set. %s opens the war." % seats[first_seat]["name"]
	begin_turn()


## Leave an emoji on a territory taken this turn. It lasts until the start of
## this player's next turn, or until someone takes the territory off them.
func set_mark(id: String, emoji: String) -> bool:
	if not (id in captured_ids) or owner.get(id, -1) != current:
		return false
	emoji = emoji.strip_edges().left(8)
	if emoji == "":
		marks.erase(id)
	else:
		marks[id] = {"e": emoji, "seat": current}
	changed.emit()
	return true


## Put one opening army on an empty territory.
func claim(id: String) -> bool:
	if phase != PHASE_CLAIM or owner.get(id, -2) != UNCLAIMED:
		return false
	owner[id] = current
	armies[id] = 1
	setup_left[current] -= 1
	ticker = "%s claims %s." % [seats[current]["name"], World.terr_name(id)]
	if not owner.values().has(UNCLAIMED):
		phase = PHASE_PLACE
	_next_setup_seat()
	return true


## Put one more opening army on a territory you already hold.
func place(id: String) -> bool:
	if phase != PHASE_PLACE or owner.get(id, -1) != current or setup_left[current] <= 0:
		return false
	armies[id] += 1
	setup_left[current] -= 1
	ticker = "%s reinforces %s." % [seats[current]["name"], World.terr_name(id)]
	_next_setup_seat()
	return true


## Pass to the left, skipping anyone with nothing left to place. When the whole
## table is out of opening armies, the first player takes the first turn.
func _next_setup_seat() -> void:
	for step in seats.size():
		var seat := (current + 1 + step) % seats.size()
		if setup_left[seat] > 0:
			current = seat
			changed.emit()
			return
	current = first_seat
	ticker = "The board is set. %s opens the war." % seats[first_seat]["name"]
	begin_turn()


# --- turn flow ---------------------------------------------------------------

func begin_turn() -> void:
	turn_id += 1
	phase = PHASE_DEPLOY
	pool = Rules.reinforcements(owner, current)
	took_territory = false
	card_drawn = false
	has_fortified = false
	forced_trade = false
	pending_occupy = {}
	captured_ids = []
	for id in marks.keys():
		if int(marks[id]["seat"]) == current:
			marks.erase(id)
	turn_started.emit(current)
	changed.emit()


func hand() -> Array:
	return hands[current]


## Holding five or more at the start of a turn, or still trading down after
## knocking someone out.
func must_trade() -> bool:
	if forced_trade:
		return hand().size() > Rules.ELIMINATION_TRADE_TO
	return phase == PHASE_DEPLOY and hand().size() >= Rules.MUST_TRADE_AT


## Whether a set may be handed in right now: at the start of your turn, or
## mid-attack while trading down a captured hand.
func can_trade() -> bool:
	if winner_seat != -1 or Rules.sets_in(hand()).is_empty():
		return false
	if forced_trade:
		return must_trade()
	return phase == PHASE_DEPLOY


## What the best set in hand is worth, 0 when there is none.
func next_trade_value() -> int:
	var h := hand()
	return Rules.picks_value(h, Rules.best_set(h)) if not Rules.sets_in(h).is_empty() else 0


func set_phase(p: String) -> void:
	if in_setup() or not pending_occupy.is_empty():
		return
	# Armies have to be on the board, and a forced trade made, before moving on.
	if p != PHASE_DEPLOY and (pool > 0 or must_trade()):
		return
	# There is no going back to the start of the turn once you have left it.
	if p == PHASE_DEPLOY and phase != PHASE_DEPLOY:
		return
	if phase == PHASE_ATTACK and p != PHASE_ATTACK:
		_draw_card()
	phase = p
	changed.emit()


func end_turn() -> void:
	if winner_seat != -1 or in_setup():
		return
	if pool > 0 or must_trade() or not pending_occupy.is_empty():
		return
	_draw_card()
	var previous := current
	var guard := 0
	while guard < seats.size() + 1:
		current = (current + 1) % seats.size()
		guard += 1
		if seats[current]["alive"]:
			break
	# A new round starts whenever the rotation passes the first player again.
	# Counting by seat index would miss it whenever the opener is not seat 0.
	if _seat_order(current) <= _seat_order(previous):
		turn_number += 1
	begin_turn()


## Position at the table counted from the first player.
func _seat_order(seat: int) -> int:
	return (seat - first_seat + seats.size()) % seats.size()


## One card at the end of a turn that took at least one territory.
func _draw_card() -> void:
	if not took_territory or card_drawn:
		return
	card_drawn = true
	if deck.is_empty():
		# The rulebook never runs the pile dry; when it does, the traded-in sets
		# are shuffled back in, as most tables play it.
		deck = rng.shuffled(discard)
		discard.clear()
	if deck.is_empty():
		return
	hands[current].append(deck.pop_back())
	ticker = "%s earns a card." % seats[current]["name"]


# --- moves -------------------------------------------------------------------

## Hand in three cards for armies. `picks` are indices into the current hand;
## leave it empty to let the engine choose the best set.
func trade(picks: Array = []) -> bool:
	if not can_trade():
		return false
	var h: Array = hands[current]
	if picks.is_empty():
		picks = Rules.best_set(h)
	if picks.size() != 3:
		return false
	var cards: Array = []
	for i in picks:
		if int(i) < 0 or int(i) >= h.size():
			return false
		cards.append(h[int(i)])
	if not Rules.is_set(cards):
		return false

	var value := Rules.set_value(cards)
	sets_traded += 1
	pool += value
	var sorted: Array = picks.duplicate()
	sorted.sort()
	sorted.reverse()
	for i in sorted:
		h.remove_at(int(i))
	discard.append_array(cards)
	ticker = "%s trades in a set for %d armies." % [seats[current]["name"], value]

	if forced_trade and hand().size() <= Rules.ELIMINATION_TRADE_TO:
		forced_trade = false
	changed.emit()
	return true


## Place new armies. At the start of a turn, or mid-attack after a forced
## trade, when the rulebook has them placed straight away.
func deploy(id: String, count: int) -> bool:
	if phase != PHASE_DEPLOY and phase != PHASE_ATTACK:
		return false
	if owner.get(id, -1) != current or pool < 1:
		return false
	var n: int = mini(count, pool)
	armies[id] += n
	pool -= n
	ticker = "%d %s into %s." % [n, "army marches" if n == 1 else "armies march", World.terr_name(id)]
	changed.emit()
	return true


## Whether the attacker is free to roll: no armies waiting to be placed, no
## cards waiting to be traded, no capture waiting to be occupied.
func can_attack_now() -> bool:
	return (
		phase == PHASE_ATTACK and winner_seat == -1 and pool == 0
		and not forced_trade and pending_occupy.is_empty()
	)


## Roll one round of combat with `dice` attacking dice (0 for the most allowed).
## Returns the detail the combat overlay needs, or an empty dictionary if the
## move was not legal.
func attack(from_id: String, to_id: String, dice: int = 0) -> Dictionary:
	if not can_attack_now():
		return {}
	if not Rules.is_valid_attack(owner, armies, current, from_id, to_id):
		return {}

	var most := Rules.attack_dice(int(armies[from_id]))
	var a_n := most if dice <= 0 else dice
	if a_n < 1 or a_n > most:
		return {}
	var d_n := Rules.defend_dice(int(armies[to_id]))
	var atk := rng.dice(a_n)
	var def := rng.dice(d_n)
	var loss := Rules.battle_losses(atk, def)

	armies[from_id] -= int(loss["attacker"])
	armies[to_id] -= int(loss["defender"])

	var defender_seat: int = owner[to_id]
	var captured: bool = int(armies[to_id]) <= 0
	var moved := 0
	var most_in := 0
	if captured:
		# The minimum walks in at once; the attacker then says how many more.
		moved = Rules.occupy_min(a_n, int(armies[from_id]))
		most_in = Rules.occupy_max(int(armies[from_id]))
		armies[from_id] -= moved
		armies[to_id] = moved
		owner[to_id] = current
		took_territory = true
		captured_ids.append(to_id)
		marks.erase(to_id)
		if most_in > moved:
			pending_occupy = {"from": from_id, "to": to_id, "min": moved, "max": most_in}
		ticker = "%s falls." % World.terr_name(to_id)
	else:
		ticker = "%s lost %d, %s lost %d. %s holds with %d." % [
			seats[current]["name"], int(loss["attacker"]),
			seats[defender_seat]["name"], int(loss["defender"]),
			World.terr_name(to_id), int(armies[to_id]),
		]

	var info := {
		"from": from_id, "to": to_id,
		"attacker": current, "defender": defender_seat,
		"atk": atk, "def": def,
		"attacker_loss": int(loss["attacker"]),
		"defender_loss": int(loss["defender"]),
		"captured": captured, "moved": moved, "max_in": most_in,
		"text": ticker,
	}

	if captured:
		_check_elimination(defender_seat)
		info["text"] = ticker
	battle_resolved.emit(info)
	changed.emit()
	return info


## Finish a capture: `total` armies end up in the new territory, between the
## minimum that already walked in and everything but one.
func occupy(total: int) -> bool:
	if pending_occupy.is_empty():
		return false
	var from_id: String = pending_occupy["from"]
	var to_id: String = pending_occupy["to"]
	var n: int = clampi(total, int(pending_occupy["min"]), int(pending_occupy["max"]))
	var extra: int = n - int(pending_occupy["min"])
	armies[from_id] -= extra
	armies[to_id] += extra
	pending_occupy = {}
	ticker = "%d %s into %s." % [n, "army moves" if n == 1 else "armies move", World.terr_name(to_id)]
	changed.emit()
	return true


func fortify(from_id: String, to_id: String, count: int) -> bool:
	if phase != PHASE_FORTIFY or has_fortified:
		return false
	if not Rules.is_valid_fortify(owner, armies, current, from_id, to_id):
		return false
	var n: int = clampi(count, 1, int(armies[from_id]) - 1)
	armies[from_id] -= n
	armies[to_id] += n
	has_fortified = true
	ticker = "%d %s over to %s." % [n, "army shuffles" if n == 1 else "armies shuffle", World.terr_name(to_id)]
	changed.emit()
	return true


# --- outcome -----------------------------------------------------------------

func _check_elimination(seat: int) -> void:
	if not seats[seat]["alive"]:
		return
	if Rules.is_eliminated(owner, seat):
		seats[seat]["alive"] = false
		# The victor wins the loser's cards, and must trade down at once if that
		# leaves six or more in hand.
		var won: Array = hands[seat]
		hands[current].append_array(won)
		hands[seat] = []
		ticker = "%s is out. %s takes %d %s." % [
			seats[seat]["name"], seats[current]["name"], won.size(),
			"card" if won.size() == 1 else "cards",
		]
		if hands[current].size() >= Rules.ELIMINATION_TRADE_AT:
			forced_trade = true
		seat_eliminated.emit(seat)
	var w := Rules.winner(owner)
	if w != -1:
		winner_seat = w
		forced_trade = false
		pending_occupy = {}
		ticker = "%s holds the whole board." % seats[w]["name"]
		game_over.emit(w)


func living_seats() -> Array:
	var out: Array = []
	for i in seats.size():
		if seats[i]["alive"]:
			out.append(i)
	return out


func seat_name(seat: int) -> String:
	return seats[seat]["name"]


func seat_color(seat: int) -> Color:
	return seats[seat]["color"]


func is_bot_turn() -> bool:
	return winner_seat == -1 and phase != PHASE_SETUP and seats[current]["is_bot"]


# --- online ------------------------------------------------------------------

## The whole match as plain JSON-safe data, for sending to the other players.
func to_dict() -> Dictionary:
	var seat_out: Array = []
	for s in seats:
		seat_out.append({"name": s["name"], "is_bot": s["is_bot"], "alive": s["alive"]})
	return {
		"owner": owner.duplicate(), "armies": armies.duplicate(), "seats": seat_out,
		"current": current, "first_seat": first_seat, "phase": phase, "pool": pool,
		"setup_left": setup_left.duplicate(), "turn_number": turn_number, "turn_id": turn_id,
		"ticker": ticker, "winner_seat": winner_seat, "took_territory": took_territory,
		"card_drawn": card_drawn, "has_fortified": has_fortified, "forced_trade": forced_trade,
		"pending_occupy": pending_occupy.duplicate(), "hands": hands.duplicate(true),
		"deck": deck.duplicate(true), "discard": discard.duplicate(true),
		"sets_traded": sets_traded, "marks": marks.duplicate(true),
		"captured_ids": captured_ids.duplicate(),
	}


## Take over a match sent by another player. JSON turns every number into a
## float, so each one is turned back into an int here.
func load_dict(d: Dictionary) -> void:
	owner.clear()
	armies.clear()
	for id in d["owner"]:
		owner[id] = int(d["owner"][id])
		armies[id] = int(d["armies"][id])
	seats.clear()
	for i in (d["seats"] as Array).size():
		var s: Dictionary = d["seats"][i]
		seats.append({"name": str(s["name"]), "color": Palette.seat_color(i),
			"is_bot": bool(s["is_bot"]), "alive": bool(s["alive"])})
	current = int(d["current"])
	first_seat = int(d["first_seat"])
	phase = str(d["phase"])
	pool = int(d["pool"])
	setup_left = (d["setup_left"] as Array).map(func(v): return int(v))
	turn_number = int(d["turn_number"])
	turn_id = int(d["turn_id"])
	ticker = str(d["ticker"])
	winner_seat = int(d["winner_seat"])
	took_territory = bool(d["took_territory"])
	card_drawn = bool(d["card_drawn"])
	has_fortified = bool(d["has_fortified"])
	forced_trade = bool(d["forced_trade"])
	pending_occupy = {}
	var p: Dictionary = d["pending_occupy"]
	if not p.is_empty():
		pending_occupy = {"from": str(p["from"]), "to": str(p["to"]),
			"min": int(p["min"]), "max": int(p["max"])}
	hands.clear()
	for h in d["hands"]:
		hands.append(_cards_from(h))
	deck = _cards_from(d["deck"])
	discard = _cards_from(d["discard"])
	sets_traded = int(d["sets_traded"])
	marks = {}
	var m: Dictionary = d.get("marks", {})
	for id in m:
		marks[str(id)] = {"e": str(m[id]["e"]), "seat": int(m[id]["seat"])}
	captured_ids = (d.get("captured_ids", []) as Array).map(func(v): return str(v))
	changed.emit()


static func _cards_from(arr: Array) -> Array:
	var out: Array = []
	for c in arr:
		out.append({"type": int(c["type"])})
	return out
