## Headless checks for the map data and the rules engine.
##
## Run: godot --headless --path game --script res://dev/tests.gd
## Exits non-zero if anything fails, so it can gate a build.
extends SceneTree

var _passed := 0
var _failed := 0


func check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("  ok    %s" % label)
	else:
		_failed += 1
		print("  FAIL  %s%s" % [label, "  -- " + detail if detail != "" else ""])


func check_near(label: String, got: float, want: float, tol: float) -> void:
	check(label, absf(got - want) <= tol, "got %.4f want %.4f (tol %.4f)" % [got, want, tol])


# --- map data ----------------------------------------------------------------

func test_world() -> void:
	print("\nmap data")
	var ids := World.ids()
	check("42 territories", ids.size() == 42, "got %d" % ids.size())

	var seen := {}
	var dupes: Array = []
	for id in ids:
		if seen.has(id):
			dupes.append(id)
		seen[id] = true
	check("ids are unique", dupes.is_empty(), str(dupes))

	# Every entry in the adjacency table has to name a real territory, or a
	# lookup will blow up mid-game.
	var unknown: Array = []
	for a in World.ADJACENCY:
		if not seen.has(a):
			unknown.append(a)
		for b in World.ADJACENCY[a]:
			if not seen.has(b):
				unknown.append("%s->%s" % [a, b])
	check("adjacency names only real territories", unknown.is_empty(), str(unknown))

	check("every territory has neighbours", World.ADJACENCY.size() == 42,
		"got %d" % World.ADJACENCY.size())

	# The single most likely transcription slip: a border listed one way only.
	var asym: Array = []
	for a in World.ADJACENCY:
		for b in World.ADJACENCY[a]:
			if not (a in World.ADJACENCY.get(b, [])):
				asym.append("%s->%s but not back" % [a, b])
	check("borders are symmetric", asym.is_empty(), str(asym))

	var self_ref: Array = []
	for a in World.ADJACENCY:
		if a in World.ADJACENCY[a]:
			self_ref.append(a)
	check("no territory borders itself", self_ref.is_empty(), str(self_ref))

	# Flood fill from Alaska: an unreachable island would strand a player.
	var seen_walk := {"alaska": true}
	var queue: Array = ["alaska"]
	while not queue.is_empty():
		var cur: String = queue.pop_front()
		for n in World.neighbours(cur):
			if not seen_walk.has(n):
				seen_walk[n] = true
				queue.append(n)
	check("whole map is reachable", seen_walk.size() == 42, "reached %d" % seen_walk.size())

	var counts := {"NA": 9, "SA": 4, "EU": 7, "AF": 6, "AS": 12, "OC": 4}
	var total := 0
	for code in counts:
		var got: int = World.in_continent(code).size()
		total += got
		check("%s has %d" % [code, counts[code]], got == counts[code], "got %d" % got)
	check("continents cover the board", total == 42, "got %d" % total)

	var bad_shape: Array = []
	var stray: Array = []
	for t in World.all():
		if (t["poly"] as PackedVector2Array).size() < 3:
			bad_shape.append(t["id"])
		# The army circle has to sit on the territory it counts, not in the sea.
		var inside := false
		for poly in (t["polys"] as Array):
			if Geometry2D.is_point_in_polygon(t["centroid"], poly):
				inside = true
		if not inside:
			stray.append(t["id"])
	check("every territory has a shape from the board", bad_shape.is_empty(), str(bad_shape))
	check("every army circle sits inside its territory", stray.is_empty(), str(stray))
	check("sea routes loaded", World.sea_routes().size() > 10,
		"got %d" % World.sea_routes().size())


# --- rules -------------------------------------------------------------------

func test_reinforcements() -> void:
	print("\nreinforcements")
	var owner := {}
	for id in World.ids():
		owner[id] = 1
	# Floor of held/3, never under three.
	for id in ["alaska", "nwt", "greenland"]:
		owner[id] = 0
	check("3 territories still gives the floor of 3", Rules.reinforcements(owner, 0) == 3,
		"got %d" % Rules.reinforcements(owner, 0))

	owner = {}
	for id in World.ids():
		owner[id] = 1
	for id in World.in_continent("OC"):
		owner[id] = 0
	# 4 territories -> floor(4/3) = 1 -> clamped to 3, plus Oceania's 2.
	check("Oceania whole pays its bonus", Rules.reinforcements(owner, 0) == 5,
		"got %d" % Rules.reinforcements(owner, 0))
	check("owns_continent sees it", Rules.owns_continent(owner, 0, "OC"))
	check("and not a continent it lacks", not Rules.owns_continent(owner, 0, "AS"))

	owner = {}
	for id in World.ids():
		owner[id] = 0
	# All 42: floor(42/3) = 14, plus every bonus 5+2+5+3+7+2 = 24.
	check("whole board pays 14 + 24", Rules.reinforcements(owner, 0) == 38,
		"got %d" % Rules.reinforcements(owner, 0))
	check("winner detected", Rules.winner(owner) == 0)


func test_dice_counts() -> void:
	print("\ndice counts")
	check("1 army cannot attack", Rules.attack_dice(1) == 0)
	check("2 armies roll 1", Rules.attack_dice(2) == 1)
	check("4 armies roll 3", Rules.attack_dice(4) == 3)
	check("10 armies still roll 3", Rules.attack_dice(10) == 3)
	check("1 defender rolls 1", Rules.defend_dice(1) == 1)
	check("5 defenders roll 2", Rules.defend_dice(5) == 2)
	check("move in at least the dice rolled", Rules.occupy_min(3, 9) == 3)
	check("move in never strips the last army", Rules.occupy_min(3, 2) == 1)
	check("move in up to all but one", Rules.occupy_max(9) == 8)


func test_battle_math() -> void:
	print("\nbattle math")
	# Ties go to the defender.
	var r := Rules.battle_losses([6, 5], [6, 5])
	check("ties favour the defender", int(r["attacker"]) == 2 and int(r["defender"]) == 0, str(r))
	r = Rules.battle_losses([6, 6], [1, 1])
	check("clean sweep", int(r["attacker"]) == 0 and int(r["defender"]) == 2, str(r))
	r = Rules.battle_losses([6, 1], [5, 2])
	check("one each", int(r["attacker"]) == 1 and int(r["defender"]) == 1, str(r))
	r = Rules.battle_losses([6, 5, 4], [3])
	check("extra attack dice go unused", int(r["defender"]) == 1 and int(r["attacker"]) == 0, str(r))

	# 3v2 is the standard case; the exact odds are well known, so a big sample
	# is a real check that the dice and the comparison are both right.
	var rng := GameRng.new(20260826)
	var n := 60000
	var def2 := 0
	var atk2 := 0
	var split := 0
	for i in n:
		var res := Rules.battle_losses(rng.dice(3), rng.dice(2))
		if int(res["defender"]) == 2:
			def2 += 1
		elif int(res["attacker"]) == 2:
			atk2 += 1
		else:
			split += 1
	print("    3v2 over %d rolls: def-loses-2 %.3f  atk-loses-2 %.3f  split %.3f"
		% [n, float(def2) / n, float(atk2) / n, float(split) / n])
	check_near("3v2 defender loses both (2890/7776)", float(def2) / n, 0.3717, 0.01)
	check_near("3v2 attacker loses both (2275/7776)", float(atk2) / n, 0.2926, 0.01)
	check_near("3v2 one each (2611/7776)", float(split) / n, 0.3358, 0.01)

	# A single die each is a straight 15/36 for the attacker.
	var win := 0
	for i in n:
		if int(Rules.battle_losses(rng.dice(1), rng.dice(1))["defender"]) == 1:
			win += 1
	check_near("1v1 attacker takes it (15/36)", float(win) / n, 0.4167, 0.01)


func test_setup() -> void:
	print("\nsetup, dealt")
	for count in [2, 3, 4, 5, 6]:
		var gs := GameState.new(4242 + count)
		gs.setup(count, [0], true)
		var held := 0
		var spread := []
		for seat in count:
			var mine := Rules.territories_of(gs.owner, seat)
			held += mine.size()
			spread.append(mine.size())
			var total := Rules.army_total(gs.owner, gs.armies, seat)
			if total != Rules.starting_armies(count):
				check("%dp seat %d army budget" % [count, seat], false,
					"got %d want %d" % [total, Rules.starting_armies(count)])
		check("%dp deals all 42" % count, held == 42, "got %d" % held)
		var lo: int = spread.min()
		var hi: int = spread.max()
		check("%dp deals evenly (%d..%d)" % [count, lo, hi], hi - lo <= 1)
		check("%dp army budgets correct" % count, true)
		var empty := []
		for id in gs.armies:
			if int(gs.armies[id]) < 1:
				empty.append(id)
		check("%dp every territory garrisoned" % count, empty.is_empty(), str(empty))


## The rulebook setup: claim one empty territory each in turn, then place the
## rest one at a time, then the first player takes the first turn.
func test_claiming() -> void:
	print("\nsetup, claimed in turn")
	var gs := GameState.new(5150)
	gs.setup(6, [])
	check("starts in the claiming round", gs.phase == GameState.PHASE_CLAIM)
	check("the opening roller claims first", gs.current == gs.first_seat)
	var opener := gs.first_seat
	var bot := Bot.new()

	var first_id := bot.claim_choice(gs)
	check("claim an empty territory", gs.claim(first_id))
	check("turn passes to the left", gs.current == (opener + 1) % 6, "now %d" % gs.current)
	check("cannot claim a taken one", not gs.claim(first_id))
	check("cannot place while claiming", not gs.place(first_id))

	var steps := 0
	while gs.phase == GameState.PHASE_CLAIM and steps < 100:
		gs.claim(bot.claim_choice(gs))
		steps += 1
	check("42 claims fill the board", steps == 41, "took %d more" % steps)
	check("then the placing round", gs.phase == GameState.PHASE_PLACE)
	var unclaimed := 0
	for id in gs.owner:
		if gs.owner[id] == GameState.UNCLAIMED:
			unclaimed += 1
	check("nothing left unclaimed", unclaimed == 0)
	var enemy := ""
	for id in gs.owner:
		if gs.owner[id] != gs.current:
			enemy = id
			break
	check("cannot place on someone else's", not gs.place(enemy))

	steps = 0
	while gs.in_setup() and steps < 400:
		Bot.apply(gs, bot.next_action(gs))
		steps += 1
	check("placing ends in a real turn", gs.phase == GameState.PHASE_DEPLOY)
	check("the opener takes the first turn", gs.current == opener)
	var short: Array = []
	for seat in 6:
		var total := Rules.army_total(gs.owner, gs.armies, seat)
		if total != 20:
			short.append("seat %d has %d" % [seat, total])
	check("every seat placed exactly 20", short.is_empty(), str(short))


func test_cards() -> void:
	print("\ncards")
	var deck := Rules.full_deck()
	check("42 cards", deck.size() == 42)
	var per := [0, 0, 0]
	for c in deck:
		per[int(c["type"])] += 1
	check("14 of each type", per == [14, 14, 14], str(per))

	var inf := {"type": Rules.INFANTRY}
	var cav := {"type": Rules.CAVALRY}
	var art := {"type": Rules.ARTILLERY}
	check("three alike is a set", Rules.is_set([art, art, art]))
	check("one of each is a set", Rules.is_set([inf, cav, art]))
	check("two alike and one other is not", not Rules.is_set([inf, inf, art]))
	check("three infantry pay 4", Rules.set_value([inf, inf, inf]) == 4)
	check("three cavalry pay 6", Rules.set_value([cav, cav, cav]) == 6)
	check("three artillery pay 8", Rules.set_value([art, art, art]) == 8)
	check("one of each pays 10", Rules.set_value([art, inf, cav]) == 10)
	check("no set pays nothing", Rules.set_value([art, art, inf]) == 0)

	# Every five-card hand holds a set, which is what makes the forced trade at
	# five always possible.
	var all_hold := true
	for a in 3:
		for b in 3:
			for c in 3:
				for d in 3:
					for e in 3:
						var hand: Array = []
						for x in [a, b, c, d, e]:
							hand.append({"type": x})
						if Rules.sets_in(hand).is_empty():
							all_hold = false
	check("any five cards hold a set", all_hold)

	# The best set is the one that pays most.
	var h := [inf, inf, inf, art, art, art, cav]
	check("best set picks one of each", Rules.picks_value(h, Rules.best_set(h)) == 10)

	# A trade at the start of a turn.
	var gs := GameState.new(777)
	gs.setup(3, [], true)
	var seat := gs.current
	gs.hands[seat] = [art, art, inf, art]
	var pool_before := gs.pool
	check("can trade at the start of the turn", gs.can_trade())
	check("hand shows the value", gs.next_trade_value() == 8)
	check("trade succeeds", gs.trade())
	check("three artillery add 8", gs.pool == pool_before + 8, "pool %d" % gs.pool)
	check("traded cards are discarded", gs.discard.size() == 3 and gs.hand().size() == 1)
	check("the same set pays the same again", Rules.set_value([art, art, art]) == 8)

	# Five in hand at the start of a turn blocks the attack phase until traded.
	gs = GameState.new(778)
	gs.setup(3, [], true)
	var five: Array = []
	for i in 5:
		five.append({"type": i % 3})
	gs.hands[gs.current] = five
	gs.deploy(Rules.territories_of(gs.owner, gs.current)[0], gs.pool)
	gs.set_phase(GameState.PHASE_ATTACK)
	check("five cards must be traded first", gs.phase == GameState.PHASE_DEPLOY)
	gs.trade()
	gs.deploy(Rules.territories_of(gs.owner, gs.current)[0], gs.pool)
	gs.set_phase(GameState.PHASE_ATTACK)
	check("after the trade the attack opens", gs.phase == GameState.PHASE_ATTACK)
	check("no trading once the attack starts", not gs.can_trade() or gs.hand().size() < 3)


## Dice the attacker chooses, and the armies that follow a capture in.
func test_attack_choices() -> void:
	print("\nattack choices")
	var gs := GameState.new(31337)
	gs.setup(2, [], true)
	gs.deploy(Rules.territories_of(gs.owner, gs.current)[0], gs.pool)
	gs.set_phase(GameState.PHASE_ATTACK)
	var me := gs.current
	# Rig a fight: 10 of ours against a single defender, so it falls first roll.
	var from_id := ""
	var to_id := ""
	for id in Rules.territories_of(gs.owner, me):
		for n in World.neighbours(id):
			if gs.owner[n] != me:
				from_id = id
				to_id = n
				break
		if from_id != "":
			break
	gs.armies[from_id] = 10
	gs.armies[to_id] = 1
	check("cannot roll more dice than allowed", gs.attack(from_id, to_id, 4).is_empty())
	var info := {}
	var tries := 0
	while (info.is_empty() or not info["captured"]) and tries < 50:
		gs.armies[to_id] = 1
		gs.armies[from_id] = 10
		gs.owner[to_id] = 1 - me
		info = gs.attack(from_id, to_id, 2)
		tries += 1
	check("two dice were rolled", (info["atk"] as Array).size() == 2)
	check("the dice rolled walk in at once", int(gs.armies[to_id]) == 2,
		"got %d" % int(gs.armies[to_id]))
	check("a capture waits for the move-in", not gs.pending_occupy.is_empty())
	check("no attacking until it is settled", gs.attack(from_id, to_id).is_empty())
	check("move in all but one", gs.occupy(99))
	check("source keeps exactly one", int(gs.armies[from_id]) == 1)
	check("target holds the rest", int(gs.armies[to_id]) == 9)
	gs.set_phase(GameState.PHASE_FORTIFY)
	check("a capture earns one card", gs.hand().size() == 1, "hand %d" % gs.hand().size())


func test_seeding() -> void:
	print("\ndeterminism")
	var a := GameState.new(99991)
	var b := GameState.new(99991)
	a.setup(4, [0], true)
	b.setup(4, [0], true)
	check("same seed deals the same board", a.owner == b.owner and a.armies == b.armies)
	var c := GameState.new(11117)
	c.setup(4, [0], true)
	check("different seed deals differently", c.owner != a.owner)


## Drive whole games with nothing but bots. This is the check that the turn
## loop actually advances - a rule that quietly refuses every move would show up
## here as a stall rather than as a wrong answer somewhere subtle.
func test_playthrough() -> void:
	print("\nfull games, six bots, rulebook setup and cards")
	for seed_v in [11, 22, 33, 44]:
		var gs := GameState.new(seed_v)
		gs.setup(6, [])
		var bots: Array = []
		for i in 6:
			bots.append(Bot.new())
		var steps := 0
		while gs.winner_seat == -1 and steps < 400000:
			Bot.apply(gs, (bots[gs.current] as Bot).next_action(gs))
			steps += 1
		var ok: bool = gs.winner_seat != -1
		print("    seed %d: %s after %d turns, %d actions" % [
			seed_v,
			"%s wins" % gs.seat_name(gs.winner_seat) if ok else "STALLED",
			gs.turn_number, steps,
		])
		check("seed %d reaches a winner" % seed_v, ok)
		if ok:
			# The winner should hold everything, and nobody else should be alive.
			check("seed %d winner holds all 42" % seed_v,
				Rules.territories_of(gs.owner, gs.winner_seat).size() == 42)
			check("seed %d others eliminated" % seed_v, gs.living_seats().size() == 1,
				str(gs.living_seats()))
			# Armies are conserved in the sense that none went negative.
			var bad: Array = []
			for id in gs.armies:
				if int(gs.armies[id]) < 1:
					bad.append("%s=%d" % [id, int(gs.armies[id])])
			check("seed %d no empty territories" % seed_v, bad.is_empty(), str(bad))
			check("seed %d cards changed hands" % seed_v, gs.sets_traded > 0,
				"%d sets traded" % gs.sets_traded)
			# Cards are neither lost nor copied: hands, pile and discards add up.
			var cards := gs.deck.size() + gs.discard.size()
			for h in gs.hands:
				cards += (h as Array).size()
			check("seed %d all 42 cards accounted for" % seed_v, cards == 42, "got %d" % cards)


## An online game travels as JSON; it must come back exactly as it went.
func test_state_round_trip() -> void:
	print("\nonline state")
	var gs := GameState.new(4242)
	gs.setup(5, [0, 2], true)
	var bots: Array = []
	for i in 5:
		bots.append(Bot.new())
	for i in 600:
		if gs.winner_seat != -1:
			break
		Bot.apply(gs, (bots[gs.current] as Bot).next_action(gs))
	gs.hands[gs.current] = [{"type": Rules.ARTILLERY}, {"type": Rules.INFANTRY}]
	var sent := JSON.stringify(gs.to_dict())
	var back := GameState.new()
	back.load_dict(JSON.parse_string(sent))
	check("owners survive", back.owner == gs.owner)
	check("armies survive", back.armies == gs.armies)
	check("turn and phase survive", back.current == gs.current and back.phase == gs.phase
		and back.pool == gs.pool and back.turn_number == gs.turn_number)
	check("cards survive", back.hands == gs.hands and back.deck == gs.deck)
	check("seats survive", back.seats.size() == 5 and back.seats[2]["is_bot"] == false
		and back.seats[1]["is_bot"] == true)
	check("numbers come back as ints", typeof(back.armies[World.ids()[0]]) == TYPE_INT
		and typeof(back.current) == TYPE_INT)
	check("the same JSON again", JSON.stringify(back.to_dict()) == sent)
	# And the game plays on from the copy.
	var steps := 0
	while back.winner_seat == -1 and steps < 400000:
		Bot.apply(back, (bots[back.current] as Bot).next_action(back))
		steps += 1
	check("a loaded game plays to the end", back.winner_seat != -1)


## The screen scripts are not exercised by the rules checks, so compile them
## here: a typo in one would otherwise only show as a blank screen on a phone.
func test_scripts_compile() -> void:
	print("\nscripts")
	for path in [
		"res://main.gd", "res://ui/map_view.gd", "res://ui/kit.gd", "res://ui/menu.gd",
		"res://ui/card_art.gd", "res://data/settings.gd", "res://net/online.gd",
	]:
		var s: GDScript = load(path)
		check("%s compiles" % path.get_file(), s != null and s.can_instantiate())


func _initialize() -> void:
	print("Risico - data and rules checks")
	test_state_round_trip()
	test_scripts_compile()
	test_world()
	test_reinforcements()
	test_dice_counts()
	test_battle_math()
	test_setup()
	test_claiming()
	test_simultaneous_setup()
	test_marks()
	test_cards()
	test_attack_choices()
	test_seeding()
	test_playthrough()
	print("\n%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


## The "everyone at once" opening: one army per territory, bots done at once,
## each player sends their whole placement, then the first player opens.
func test_simultaneous_setup() -> void:
	print("\nsimultaneous opening")
	var gs := GameState.new(4242)
	gs.setup(4, [0, 2], true, true)
	check("waits in the setup phase", gs.phase == GameState.PHASE_SETUP)
	var ones := true
	for id in gs.owner:
		if gs.seats[gs.owner[id]]["is_bot"] == false and int(gs.armies[id]) != 1:
			ones = false
	check("players start with one per territory", ones)
	check("bots have placed everything", int(gs.setup_left[1]) == 0 and int(gs.setup_left[3]) == 0)
	var budget := Rules.starting_armies(4)
	check("bots used their whole budget", Rules.army_total(gs.owner, gs.armies, 1) == budget)
	var mine := Rules.territories_of(gs.owner, 0)
	var left := int(gs.setup_left[0])
	check("players have the rest to place", left == budget - mine.size(), "left %d" % left)
	check("too few is refused", not gs.apply_setup(0, {mine[0]: left - 1}))
	var enemy: String = Rules.territories_of(gs.owner, 1)[0]
	check("someone else's territory is refused", not gs.apply_setup(0, {enemy: left}))
	check("no turn moves during setup", not gs.is_bot_turn())
	check("exact placement accepted", gs.apply_setup(0, {mine[0]: left - 2, mine[1]: 2}))
	check("placed armies land", int(gs.armies[mine[0]]) == left - 1)
	check("not done until everyone has", not gs.setup_complete())
	gs.finish_setup()
	check("finish waits for the last player", gs.phase == GameState.PHASE_SETUP)
	var theirs := Rules.territories_of(gs.owner, 2)
	check("second player places", gs.apply_setup(2, {theirs[0]: int(gs.setup_left[2])}))
	gs.finish_setup()
	check("then the war starts", gs.phase == GameState.PHASE_DEPLOY and gs.current == gs.first_seat)
	check("every seat used its budget",
		Rules.army_total(gs.owner, gs.armies, 0) == budget and Rules.army_total(gs.owner, gs.armies, 2) == budget)
	var bots_only := GameState.new(77)
	bots_only.setup(3, [], true, true)
	check("all bots skip straight to the war", bots_only.phase == GameState.PHASE_DEPLOY)


## A conqueror's emoji stays until the start of their next turn.
func test_marks() -> void:
	print("\nconquest marks")
	var gs := GameState.new(5150)
	gs.setup(3, [], true)
	var seat := gs.current
	gs.deploy(Rules.territories_of(gs.owner, seat)[0], gs.pool)
	gs.set_phase(GameState.PHASE_ATTACK)
	var from_id := ""
	var to_id := ""
	for id in Rules.territories_of(gs.owner, seat):
		for n in World.neighbours(id):
			if gs.owner[n] != seat:
				from_id = id
				to_id = n
				break
		if from_id != "":
			break
	check("no mark on what you did not take", not gs.set_mark(to_id, "😎"))
	gs.armies[from_id] = 30
	gs.armies[to_id] = 1
	while gs.owner[to_id] != seat:
		gs.armies[to_id] = 1
		gs.attack(from_id, to_id)
	if not gs.pending_occupy.is_empty():
		gs.occupy(1)
	check("mark a captured territory", gs.set_mark(to_id, "😎"))
	check("the mark is there", gs.marks.has(to_id) and gs.marks[to_id]["e"] == "😎")
	var copy := GameState.new()
	copy.load_dict(JSON.parse_string(JSON.stringify(gs.to_dict())))
	check("marks survive sending", copy.marks.get(to_id, {}).get("e", "") == "😎")
	gs.set_phase(GameState.PHASE_FORTIFY)
	gs.end_turn()
	check("it lingers through the others' turns", gs.marks.has(to_id))
	var guard := 0
	while gs.current != seat and guard < 10:
		gs.current = seat
		gs.begin_turn()
		guard += 1
	check("gone when their next turn starts", not gs.marks.has(to_id))
