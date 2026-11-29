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

## Card designs. The 42 territory cards are split evenly over the first three;
## the deck adds two wild cards that carry all three pictures and no territory.
const INFANTRY := 0
const CAVALRY := 1
const ARTILLERY := 2
const WILD := 3
const DESIGN_NAMES := ["Infantry", "Cavalry", "Artillery", "Wild"]
const WILD_CARDS := 2

## Armies for the first six sets traded in by anyone; after that, +5 a set.
const TRADE_VALUES := [4, 6, 8, 10, 12, 15]

## Owning a territory pictured on a traded card pays this, at most once a turn.
const CARD_TERRITORY_BONUS := 2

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

## The full draw pile: one card per territory, then the wild cards. Designs
## rotate through the territory list so each one appears fourteen times.
static func full_deck() -> Array:
	var deck: Array = []
	var ids := World.ids()
	for i in ids.size():
		deck.append({"terr": ids[i], "design": i % 3})
	for i in WILD_CARDS:
		deck.append({"terr": "", "design": WILD})
	return deck


static func card_label(card: Dictionary) -> String:
	if int(card["design"]) == WILD:
		return "Wild"
	return "%s · %s" % [World.terr_name(card["terr"]), DESIGN_NAMES[int(card["design"])]]


## Three cards of one design, one of each design, or any two plus a wild.
static func is_set(cards: Array) -> bool:
	if cards.size() != 3:
		return false
	var wilds := 0
	var designs := {}
	for c in cards:
		var d := int(c["design"])
		if d == WILD:
			wilds += 1
		else:
			designs[d] = true
	if wilds > 0:
		return true
	return designs.size() == 1 or designs.size() == 3


## Armies paid for the next set, given how many sets anyone has traded so far.
static func trade_value(sets_traded: int) -> int:
	if sets_traded < TRADE_VALUES.size():
		return TRADE_VALUES[sets_traded]
	return TRADE_VALUES[-1] + 5 * (sets_traded - TRADE_VALUES.size() + 1)


## Every set the hand can make, as index triples into the hand.
static func sets_in(hand: Array) -> Array:
	var out: Array = []
	for i in hand.size():
		for j in range(i + 1, hand.size()):
			for k in range(j + 1, hand.size()):
				if is_set([hand[i], hand[j], hand[k]]):
					out.append([i, j, k])
	return out


## The set a sensible player would hand in: keep wild cards back when another
## set will do, and favour one that pictures a territory you hold for the +2.
static func best_set(hand: Array, owner: Dictionary, seat: int) -> Array:
	var best: Array = []
	var best_score := -INF
	for s in sets_in(hand):
		var score := 0.0
		var pictured := false
		for i in s:
			var c: Dictionary = hand[i]
			if int(c["design"]) == WILD:
				score -= 3.0
			elif owner.get(c["terr"], -1) == seat:
				pictured = true
		if pictured:
			score += 2.0
		if score > best_score:
			best_score = score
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
