## The rules of Risico, as pure functions over plain data.
##
## Nothing here touches the UI or holds state, so the same code can run on a
## Supabase RPC in build 2 to make moves server-authoritative. Every formula
## matches the design source (Dominion.dc.html) exactly.
class_name Rules
extends RefCounted

## Classic Risk opening armies by player count.
const STARTING_ARMIES := {2: 40, 3: 35, 4: 30, 5: 25, 6: 20}

const MAX_ATTACK_DICE := 3
const MAX_DEFEND_DICE := 2


static func starting_armies(player_count: int) -> int:
	return STARTING_ARMIES.get(player_count, 20)


static func territories_of(owner: Dictionary, seat: int) -> Array:
	var out: Array = []
	for id in owner:
		if owner[id] == seat:
			out.append(id)
	return out


static func army_total(owner: Dictionary, armies: Dictionary, seat: int) -> int:
	var n := 0
	for id in owner:
		if owner[id] == seat:
			n += int(armies[id])
	return n


## Territories held, over three, floor, minimum three - plus a bonus for every
## continent held whole. Matches the design's reinforce().
static func reinforcements(owner: Dictionary, seat: int) -> int:
	var held := territories_of(owner, seat)
	var n: int = maxi(3, held.size() / 3)
	for code in World.CONTINENTS:
		if owns_continent(owner, seat, code):
			n += int(World.CONTINENTS[code]["bonus"])
	return n


static func owns_continent(owner: Dictionary, seat: int, code: String) -> bool:
	for id in World.in_continent(code):
		if owner.get(id, -1) != seat:
			return false
	return true


static func continents_held(owner: Dictionary, seat: int) -> Array:
	var out: Array = []
	for code in World.CONTINENTS:
		if owns_continent(owner, seat, code):
			out.append(code)
	return out


# --- combat ------------------------------------------------------------------

static func attack_dice(armies_from: int) -> int:
	return mini(MAX_ATTACK_DICE, armies_from - 1)


static func defend_dice(armies_to: int) -> int:
	return mini(MAX_DEFEND_DICE, armies_to)


## Armies that walk into a captured territory. The design moves as many as it
## can up to three, always leaving one behind.
static func occupy_count(armies_from: int) -> int:
	return maxi(1, mini(3, armies_from - 1))


## Compare sorted dice pairwise. Ties go to the defender, as in the board game.
static func battle_losses(atk: Array, def: Array) -> Dictionary:
	var a_loss := 0
	var d_loss := 0
	for i in mini(atk.size(), def.size()):
		if int(atk[i]) > int(def[i]):
			d_loss += 1
		else:
			a_loss += 1
	return {"attacker": a_loss, "defender": d_loss}


# --- legality ----------------------------------------------------------------

static func can_attack_from(owner: Dictionary, armies: Dictionary, seat: int, id: String) -> bool:
	if owner.get(id, -1) != seat or int(armies[id]) < 2:
		return false
	for n in World.neighbours(id):
		if owner[n] != seat:
			return true
	return false


static func can_fortify_from(owner: Dictionary, armies: Dictionary, seat: int, id: String) -> bool:
	if owner.get(id, -1) != seat or int(armies[id]) < 2:
		return false
	for n in World.neighbours(id):
		if owner[n] == seat:
			return true
	return false


static func is_valid_attack(
	owner: Dictionary, armies: Dictionary, seat: int, from_id: String, to_id: String
) -> bool:
	return (
		owner.get(from_id, -1) == seat
		and owner.get(to_id, -1) != seat
		and int(armies[from_id]) >= 2
		and World.are_adjacent(from_id, to_id)
	)


static func is_valid_fortify(
	owner: Dictionary, armies: Dictionary, seat: int, from_id: String, to_id: String
) -> bool:
	return (
		owner.get(from_id, -1) == seat
		and owner.get(to_id, -1) == seat
		and from_id != to_id
		and int(armies[from_id]) >= 2
		and World.are_adjacent(from_id, to_id)
	)


## A territory with at least one enemy neighbour - the front line.
static func is_border(owner: Dictionary, seat: int, id: String) -> bool:
	for n in World.neighbours(id):
		if owner[n] != seat:
			return true
	return false


static func enemy_pressure(owner: Dictionary, armies: Dictionary, seat: int, id: String) -> int:
	var n := 0
	for adj in World.neighbours(id):
		if owner[adj] != seat:
			n += int(armies[adj])
	return n


# --- outcome -----------------------------------------------------------------

static func is_eliminated(owner: Dictionary, seat: int) -> bool:
	return territories_of(owner, seat).is_empty()


## The seat holding every territory, or -1 while the game is still on.
static func winner(owner: Dictionary) -> int:
	var first: int = -1
	for id in owner:
		if first == -1:
			first = owner[id]
		elif owner[id] != first:
			return -1
	return first
