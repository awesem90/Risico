## One match of Risico: who holds what, whose turn it is, and the moves.
##
## All mutation funnels through deploy/attack/fortify/end_turn, each of which
## validates against Rules first. Keeping that funnel narrow is what lets build 2
## re-implement the same four entry points as Supabase RPCs without the UI
## noticing.
class_name GameState
extends RefCounted

signal changed
signal battle_resolved(info: Dictionary)
signal turn_started(seat: int)
signal seat_eliminated(seat: int)
signal game_over(seat: int)

const PHASE_DEPLOY := "deploy"
const PHASE_ATTACK := "attack"
const PHASE_FORTIFY := "fortify"

var owner: Dictionary = {}        ## territory id -> seat index
var armies: Dictionary = {}       ## territory id -> army count
var seats: Array = []             ## [{name, color, is_bot, alive}]
var current: int = 0              ## seat whose turn it is
var phase: String = PHASE_DEPLOY
var pool: int = 0                 ## armies still to place this turn
var turn_number: int = 1          ## rounds elapsed, for display
var turn_id: int = 0              ## monotonic per-turn counter, never repeats
var ticker: String = ""
var winner_seat: int = -1
var took_territory: bool = false  ## captured anything this turn
var has_fortified: bool = false   ## fortify is one move per turn
var rng: GameRng


func _init(p_seed: int = 0) -> void:
	rng = GameRng.new(p_seed)


# --- setup -------------------------------------------------------------------

## Deal the board. Territories are split as evenly as they go, then each seat
## spreads its opening armies over what it drew. We skip the manual placement
## round of the board game and drop straight into turn one.
func setup(player_count: int, human_seats: Array = [0]) -> void:
	seats.clear()
	for i in player_count:
		seats.append({
			"name": Palette.seat_name(i),
			"color": Palette.seat_color(i),
			"is_bot": not (i in human_seats),
			"alive": true,
		})

	var ids := rng.shuffled(Array(World.ids()))
	owner.clear()
	armies.clear()
	for i in ids.size():
		var id: String = ids[i]
		owner[id] = i % player_count
		armies[id] = 1

	var budget := Rules.starting_armies(player_count)
	for seat in player_count:
		var mine := Rules.territories_of(owner, seat)
		var left := budget - mine.size()
		while left > 0:
			armies[rng.pick(mine)] += 1
			left -= 1

	current = 0
	turn_number = 1
	winner_seat = -1
	ticker = "%s opens. The board is dealt." % seats[0]["name"]
	begin_turn()


# --- turn flow ---------------------------------------------------------------

func begin_turn() -> void:
	turn_id += 1
	phase = PHASE_DEPLOY
	pool = Rules.reinforcements(owner, current)
	took_territory = false
	has_fortified = false
	turn_started.emit(current)
	changed.emit()


func set_phase(p: String) -> void:
	# Deploying is not optional - you cannot skip past unplaced armies.
	if p != PHASE_DEPLOY and pool > 0:
		return
	phase = p
	changed.emit()


func end_turn() -> void:
	if winner_seat != -1:
		return
	var previous := current
	var guard := 0
	while guard < seats.size() + 1:
		current = (current + 1) % seats.size()
		guard += 1
		if seats[current]["alive"]:
			break
	# A new round starts whenever the rotation wraps. Testing for "landed on
	# seat 0" would freeze the count the moment seat 0 is knocked out.
	if current <= previous:
		turn_number += 1
	begin_turn()


# --- moves -------------------------------------------------------------------

func deploy(id: String, count: int) -> bool:
	if phase != PHASE_DEPLOY or owner.get(id, -1) != current or pool < 1:
		return false
	var n: int = mini(count, pool)
	armies[id] += n
	pool -= n
	ticker = "%d %s into %s." % [n, "army marches" if n == 1 else "armies march", World.terr_name(id)]
	changed.emit()
	return true


## Roll one round of combat. Returns the detail the combat overlay needs, or an
## empty dictionary if the move was not legal.
func attack(from_id: String, to_id: String) -> Dictionary:
	if phase != PHASE_ATTACK:
		return {}
	if not Rules.is_valid_attack(owner, armies, current, from_id, to_id):
		return {}

	var a_n := Rules.attack_dice(int(armies[from_id]))
	var d_n := Rules.defend_dice(int(armies[to_id]))
	var atk := rng.dice(a_n)
	var def := rng.dice(d_n)
	var loss := Rules.battle_losses(atk, def)

	armies[from_id] -= int(loss["attacker"])
	armies[to_id] -= int(loss["defender"])

	var defender_seat: int = owner[to_id]
	var captured: bool = int(armies[to_id]) <= 0
	var moved := 0
	if captured:
		moved = Rules.occupy_count(int(armies[from_id]))
		armies[from_id] -= moved
		armies[to_id] = moved
		owner[to_id] = current
		took_territory = true
		ticker = "%s falls. %d stay behind to look smug." % [World.terr_name(to_id), moved]
	else:
		ticker = "%s lost %d, %s lost %d. %s holds with %d." % [
			seats[current]["name"], int(loss["attacker"]),
			seats[defender_seat]["name"], int(loss["defender"]),
			World.terr_name(to_id), int(armies[to_id]),
		]

	var info := {
		"from": from_id, "to": to_id,
		"atk": atk, "def": def,
		"attacker_loss": int(loss["attacker"]),
		"defender_loss": int(loss["defender"]),
		"captured": captured, "moved": moved,
		"text": ticker,
	}
	battle_resolved.emit(info)

	if captured:
		_check_elimination(defender_seat)
	changed.emit()
	return info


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
		ticker = "%s is out." % seats[seat]["name"]
		seat_eliminated.emit(seat)
	var w := Rules.winner(owner)
	if w != -1:
		winner_seat = w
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
	return winner_seat == -1 and seats[current]["is_bot"]
