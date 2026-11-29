## The rules of Risico, as pure functions over plain data.
##
## Nothing here touches the UI or holds state, so the same code can run on a
## Supabase RPC in build 2 to make moves server-authoritative. The rules follow
## the classic World Domination game in the Parker Brothers rulebook (1993).
class_name Rules
extends RefCounted

## Classic Risk opening armies by player count.
const STARTING_ARMIES := {2: 40, 3: 35, 4: 30, 5: 25, 6: 20}

const MAX_ATTACK_DICE := 3
const MAX_DEFEND_DICE := 2

## Card shapes. A card is just a shape: no territory, no wild cards. The deck
## holds fourteen of each.
const CIRCLE := 0
const DIAMOND := 1
const STAR := 2
const SHAPE_NAMES := ["Circle", "Diamond", "Star"]
const CARDS_PER_SHAPE := 14
const DECK_SIZE := 42

## What a set of three pays, always the same no matter how many sets have
## gone before: three circles 4, three diamonds 6, one of each 8, three stars 10.
const SET_THREE := [4, 6, 10]   ## by shape
const SET_MIXED := 8

## Holding this many cards at the start of your turn forces a trade.
const MUST_TRADE_AT := 5
## Winning cards off an eliminated player forces trading down past this.
const ELIMINATION_TRADE_AT := 6
const ELIMINATION_TRADE_TO := 4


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

## The most dice an attacker may roll: one fewer than the armies on the square,
## and never more than three. The attacker may choose to roll fewer.
static func attack_dice(armies_from: int) -> int:
	return mini(MAX_ATTACK_DICE, armies_from - 1)


## The defender rolls two when holding two or more. The rulebook lets the
## defender choose to roll one; here they always roll the most they may, as in
## most digital editions, so a defending player is never stopped mid-turn.
static func defend_dice(armies_to: int) -> int:
	return mini(MAX_DEFEND_DICE, armies_to)


## Armies that must walk into a captured territory: at least as many as the
## dice rolled in the winning battle, always leaving one behind.
static func occupy_min(dice_rolled: int, armies_from: int) -> int:
	return clampi(dice_rolled, 1, maxi(1, armies_from - 1))


## The most that may walk in: everything but the one that stays behind.
static func occupy_max(armies_from: int) -> int:
	return maxi(1, armies_from - 1)


# --- cards -------------------------------------------------------------------

## The full draw pile: fourteen circles, fourteen diamonds, fourteen stars.
static func full_deck() -> Array:
	var deck: Array = []
	for shape in 3:
		for i in CARDS_PER_SHAPE:
			deck.append({"shape": shape})
	return deck


static func card_label(card: Dictionary) -> String:
	return SHAPE_NAMES[int(card["shape"])]


## Three of one shape, or one of each.
static func is_set(cards: Array) -> bool:
	if cards.size() != 3:
		return false
	var shapes := {}
	for c in cards:
		shapes[int(c["shape"])] = true
	return shapes.size() == 1 or shapes.size() == 3


## Armies a set pays: 4 for circles, 6 for diamonds, 8 for one of each, 10 for
## stars. Zero when the cards are not a set.
static func set_value(cards: Array) -> int:
	if not is_set(cards):
		return 0
	var a := int(cards[0]["shape"])
	if a == int(cards[1]["shape"]):
		return SET_THREE[a]
	return SET_MIXED


## Every set the hand can make, as index triples into the hand.
static func sets_in(hand: Array) -> Array:
	var out: Array = []
	for i in hand.size():
		for j in range(i + 1, hand.size()):
			for k in range(j + 1, hand.size()):
				if is_set([hand[i], hand[j], hand[k]]):
					out.append([i, j, k])
	return out


static func picks_value(hand: Array, picks: Array) -> int:
	var cards: Array = []
	for i in picks:
		cards.append(hand[int(i)])
	return set_value(cards)


## The set worth the most armies; empty when the hand holds none.
static func best_set(hand: Array) -> Array:
	var best: Array = []
	var best_value := 0
	for s in sets_in(hand):
		var v := picks_value(hand, s)
		if v > best_value:
			best_value = v
			best = s
	return best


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
