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


## The next thing this bot wants to do. Kinds: claim, place, trade, deploy,
## attack, occupy, fortify, phase, end_turn.
func next_action(gs: GameState) -> Dictionary:
	_note_turn(gs)
	match gs.phase:
		GameState.PHASE_CLAIM:
			return {"kind": "claim", "id": claim_choice(gs)}
		GameState.PHASE_PLACE:
			return {"kind": "place", "id": _front_choice(gs)}
		GameState.PHASE_DEPLOY:
			return _deploy_action(gs)
		GameState.PHASE_ATTACK:
			return _attack_action(gs)
		GameState.PHASE_FORTIFY:
			return _fortify_action(gs)
	return {"kind": "end_turn"}


# --- setup -------------------------------------------------------------------

## Build towards a continent: favour ones we already have a foothold in and
## rivals do not, small ones over big ones, and squares touching our own.
func claim_choice(gs: GameState) -> String:
	var best := ""
	var best_score := -INF
	for id in World.ids():
		if gs.owner[id] != GameState.UNCLAIMED:
			continue
		var code := World.continent_of(id)
		var members := World.in_continent(code)
		var mine := 0
		var theirs := 0
		for m in members:
			if gs.owner[m] == gs.current:
				mine += 1
			elif gs.owner[m] != GameState.UNCLAIMED:
				theirs += 1
		var score := float(mine) * 2.0 - float(theirs) * 1.5
		score += float(World.CONTINENTS[code]["bonus"]) / float(members.size()) * 3.0
		for n in World.neighbours(id):
			if gs.owner[n] == gs.current:
				score += 0.8
		# A whisker of noise so six bots do not all chase the same square.
		score += gs.rng.die() * 0.05
		if score > best_score:
			best_score = score
			best = id
	return best


## The territory that most needs another army: the one under the heaviest
## enemy pressure relative to its garrison.
func _front_choice(gs: GameState) -> String:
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
	if best == "" and not mine.is_empty():
		best = mine[0]
	return best


# --- deploy ------------------------------------------------------------------

## Cash in every set on hand, then reinforce the front, worst-threatened first.
## Recomputed every call, so the armies spread out as each garrison fills up.
func _deploy_action(gs: GameState) -> Dictionary:
	if gs.can_trade():
		return {"kind": "trade"}
	if gs.pool <= 0:
		return {"kind": "phase", "to": GameState.PHASE_ATTACK}
	# Place in thirds so the spread gets a chance to rebalance between drops.
	var chunk: int = maxi(1, gs.pool / 3)
	return {"kind": "deploy", "id": _front_choice(gs), "n": mini(chunk, gs.pool)}


# --- attack ------------------------------------------------------------------

func _attack_action(gs: GameState) -> Dictionary:
	# Loose ends from the last battle come first.
	if not gs.pending_occupy.is_empty():
		return {"kind": "occupy", "n": _occupy_choice(gs)}
	if gs.forced_trade and gs.can_trade():
		return {"kind": "trade"}
	if gs.pool > 0:
		return {"kind": "deploy", "id": _front_choice(gs), "n": gs.pool}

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
			# Knocking a seat out wins their cards.
			if Rules.territories_of(gs.owner, gs.owner[n]).size() == 1:
				margin += 2.0
			if margin > best_margin:
				best_margin = margin
				best_from = id
				best_to = n

	if best_from == "":
		return {"kind": "phase", "to": GameState.PHASE_FORTIFY}
	_attacks_this_turn += 1
	# Always roll the most dice allowed - it is the better odds every time.
	return {"kind": "attack", "from": best_from, "to": best_to}


## How many armies follow a capture in. Push everything forward when the
## square left behind is safe; otherwise split the stack between the two.
func _occupy_choice(gs: GameState) -> int:
	var p: Dictionary = gs.pending_occupy
	var from_id: String = p["from"]
	if not Rules.is_border(gs.owner, gs.current, from_id):
		return int(p["max"])
	var total: int = int(gs.armies[from_id]) + int(p["min"])
	return clampi(total / 2, int(p["min"]), int(p["max"]))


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
		"claim":
			gs.claim(action["id"])
		"place":
			gs.place(action["id"])
		"trade":
			gs.trade()
		"deploy":
			gs.deploy(action["id"], int(action["n"]))
		"attack":
			return gs.attack(action["from"], action["to"], int(action.get("dice", 0)))
		"occupy":
			gs.occupy(int(action["n"]))
		"fortify":
			gs.fortify(action["from"], action["to"], int(action["n"]))
		"phase":
			gs.set_phase(action["to"])
		"end_turn":
			gs.end_turn()
	return {}
