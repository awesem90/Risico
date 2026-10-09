## A heuristic opponent.
##
## The bot hands back one action at a time rather than playing its whole turn in
## a burst, so the table can animate it at a watchable pace and bot battles get
## the same dice overlay a human battle does.
class_name Bot
extends RefCounted

## Stop a runaway bot from grinding through fifty battles on one turn.
const MAX_ATTACKS_PER_TURN := 14

## Attack while the attacker would still outnumber the defender by this much
## after committing. Below it, the odds stop being worth the armies.
const ATTACK_MARGIN := 1

var _attacks_this_turn := 0
var _turn_marker := -1


## Reset the per-turn attack budget. This keys off the monotonic turn_id rather
## than the displayed round number, which stops advancing once seat 0 is out.
func _note_turn(gs: GameState) -> void:
	if gs.turn_id != _turn_marker:
		_turn_marker = gs.turn_id
		_attacks_this_turn = 0


## The next thing this bot wants to do. Kinds: deploy, attack, phase, end_turn.
func next_action(gs: GameState) -> Dictionary:
	_note_turn(gs)
	match gs.phase:
		GameState.PHASE_DEPLOY:
			return _deploy_action(gs)
		GameState.PHASE_ATTACK:
			return _attack_action(gs)
		GameState.PHASE_FORTIFY:
			return _fortify_action(gs)
	return {"kind": "end_turn"}


# --- deploy ------------------------------------------------------------------

## Reinforce the front, worst-threatened first. Recomputed every call, so the
## armies spread out naturally as each garrison fills up.
func _deploy_action(gs: GameState) -> Dictionary:
	if gs.pool <= 0:
		return {"kind": "phase", "to": GameState.PHASE_ATTACK}

	var mine := Rules.territories_of(gs.owner, gs.current)
	var best := ""
	var best_score := -INF
	for id in mine:
		if not Rules.is_border(gs.owner, gs.current, id):
			continue
		var score := float(
			Rules.enemy_pressure(gs.owner, gs.armies, gs.current, id) - int(gs.armies[id])
		)
		# A border with a weaker neighbour is a springboard, not just a wall.
		for n in World.neighbours(id):
			if gs.owner[n] != gs.current and int(gs.armies[n]) < int(gs.armies[id]):
				score += 2.0
				break
		if score > best_score:
			best_score = score
			best = id

	# Landlocked everywhere (rare, but possible late) - just pile it somewhere.
	if best == "":
		best = mine[0]

	# Place in thirds so the spread gets a chance to rebalance between drops.
	var chunk: int = maxi(1, gs.pool / 3)
	return {"kind": "deploy", "id": best, "n": mini(chunk, gs.pool)}


# --- attack ------------------------------------------------------------------

func _attack_action(gs: GameState) -> Dictionary:
	if _attacks_this_turn >= MAX_ATTACKS_PER_TURN:
		return {"kind": "phase", "to": GameState.PHASE_FORTIFY}

	var best_from := ""
	var best_to := ""
	var best_margin := -INF
	for id in Rules.territories_of(gs.owner, gs.current):
		if int(gs.armies[id]) < 2:
			continue
		for n in World.neighbours(id):
			if gs.owner[n] == gs.current:
				continue
			var margin := float(int(gs.armies[id]) - 1 - int(gs.armies[n]))
			if margin < ATTACK_MARGIN:
				continue
			# Prefer the fight that finishes a continent.
			if _would_complete_continent(gs, n):
				margin += 3.0
			if margin > best_margin:
				best_margin = margin
				best_from = id
				best_to = n

	if best_from == "":
		return {"kind": "phase", "to": GameState.PHASE_FORTIFY}
	_attacks_this_turn += 1
	return {"kind": "attack", "from": best_from, "to": best_to}


## Would taking this territory hand us the whole continent?
func _would_complete_continent(gs: GameState, id: String) -> bool:
	var code := World.continent_of(id)
	for other in World.in_continent(code):
		if other != id and gs.owner[other] != gs.current:
			return false
	return true


# --- fortify -----------------------------------------------------------------

## Walk armies off a quiet territory and onto the front line beside it.
func _fortify_action(gs: GameState) -> Dictionary:
	if gs.has_fortified:
		return {"kind": "end_turn"}

	var best_from := ""
	var best_to := ""
	var best_gain := -INF
	for id in Rules.territories_of(gs.owner, gs.current):
		if int(gs.armies[id]) < 2:
			continue
		# Only drain a territory that is not itself under threat.
		if Rules.is_border(gs.owner, gs.current, id):
			continue
		for n in World.neighbours(id):
			if gs.owner[n] != gs.current:
				continue
			if not Rules.is_border(gs.owner, gs.current, n):
				continue
			var gain := float(
				Rules.enemy_pressure(gs.owner, gs.armies, gs.current, n) - int(gs.armies[n])
			)
			if gain > best_gain:
				best_gain = gain
				best_from = id
				best_to = n

	if best_from == "":
		return {"kind": "end_turn"}
	return {"kind": "fortify", "from": best_from, "to": best_to, "n": int(gs.armies[best_from]) - 1}


## Apply an action to the state. Returns the battle detail when one was fought.
static func apply(gs: GameState, action: Dictionary) -> Dictionary:
	match action.get("kind", ""):
		"deploy":
			gs.deploy(action["id"], int(action["n"]))
		"attack":
			return gs.attack(action["from"], action["to"])
		"fortify":
			gs.fortify(action["from"], action["to"], int(action["n"]))
		"phase":
			gs.set_phase(action["to"])
		"end_turn":
			gs.end_turn()
	return {}
