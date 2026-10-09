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

	for t in World.all():
		if (t["poly"] as PackedVector2Array).size() < 3:
			check("%s is a polygon" % t["id"], false)
	check("all polygons have 3+ points", true)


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
	check("occupy leaves one behind", Rules.occupy_count(2) == 1)
	check("occupy caps at 3", Rules.occupy_count(9) == 3)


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
	print("\nsetup")
	for count in [2, 3, 4, 5, 6]:
		var gs := GameState.new(4242 + count)
		gs.setup(count)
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


func test_seeding() -> void:
	print("\ndeterminism")
	var a := GameState.new(99991)
	var b := GameState.new(99991)
	a.setup(4)
	b.setup(4)
	check("same seed deals the same board", a.owner == b.owner and a.armies == b.armies)
	var c := GameState.new(11117)
	c.setup(4)
	check("different seed deals differently", c.owner != a.owner)


## Drive whole games with nothing but bots. This is the check that the turn
## loop actually advances - a rule that quietly refuses every move would show up
## here as a stall rather than as a wrong answer somewhere subtle.
func test_playthrough() -> void:
	print("\nfull games, six bots")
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


func _initialize() -> void:
	print("Risico - data and rules checks")
	test_world()
	test_reinforcements()
	test_dice_counts()
	test_battle_math()
	test_setup()
	test_seeding()
	test_playthrough()
	print("\n%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
