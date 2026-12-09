## Checks the Supabase side against the real project: two players open and join
## a room, the host starts, and the turn rules on pushes hold.
##
##   godot --headless --path game --script res://dev/online_check.gd
extends SceneTree

var failures := 0


func check(what: String, ok: bool, extra: String = "") -> void:
	print("  %s %s %s" % ["ok  " if ok else "FAIL", what, extra])
	if not ok:
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _player(n: String) -> Online:
	var o := Online.new()
	o.name = n
	root.add_child(o)
	o.token = Online._uuid()   # a fresh identity, not this machine's saved one
	return o


func _run() -> void:
	var host := _player("host")
	var guest := _player("guest")
	var stranger := _player("stranger")

	var r := await host.create_room("Host")
	check("create a room", r["ok"], str(r["error"]))
	if not r["ok"]:
		quit(1)
		return
	print("  room %s" % host.code)
	r = await guest.join_room(host.code.to_lower(), "Guest")
	check("join with the code, any case", r["ok"] and guest.my_seat == 1, str(r))
	r = await guest.join_room(host.code, "Guest")
	check("joining again keeps the seat", r["ok"] and guest.my_seat == 1)
	r = await stranger.join_room("ZZZZZ", "Nobody")
	check("a wrong code is refused", not r["ok"], str(r["error"]))

	r = await guest.get_room()
	check("the room lists both", r["ok"] and (r["data"]["players"] as Array).size() == 2,
		str(r["data"]))

	var gs := GameState.new()
	gs.setup(3, [0, 1], true)
	r = await guest.start_room(gs.to_dict())
	check("a guest cannot start", not r["ok"])
	r = await host.start_room(gs.to_dict())
	check("the host starts", r["ok"] and host.version == 1, str(r))
	r = await stranger.join_room(host.code, "Late")
	check("no joining once started", not r["ok"], str(r["error"]))

	r = await guest.get_room()
	check("the guest gets the state", r["ok"] and r["data"]["state"] != null)
	guest.version = int(r["data"]["version"])
	r = await guest.get_room()
	check("no state when nothing is new", r["ok"] and r["data"]["state"] == null)

	# Whoever is on move may push; anyone else is refused.
	var mover: Online = host if gs.current == 0 else guest
	var other: Online = guest if mover == host else host
	if gs.seats[gs.current]["is_bot"]:
		mover = host
		other = guest
	other.version = 1
	r = await other.call_fn("risico_push_state",
		{"p_code": host.code, "p_token": other.token, "p_version": 1, "p_state": gs.to_dict()})
	check("pushing out of turn is refused", not r["ok"], str(r["error"]))
	mover.version = 1
	gs.ticker = "moved"
	r = await mover.call_fn("risico_push_state",
		{"p_code": host.code, "p_token": mover.token, "p_version": 1, "p_state": gs.to_dict()})
	check("the player on move pushes", r["ok"] and int(r["data"]) == 2, str(r))
	r = await mover.call_fn("risico_push_state",
		{"p_code": host.code, "p_token": mover.token, "p_version": 1, "p_state": gs.to_dict()})
	check("an old version is refused", not r["ok"], str(r["error"]))

	other.version = 1
	r = await other.get_room()
	check("the others see the move", r["ok"] and r["data"]["state"]["ticker"] == "moved")

	r = await guest.my_games()
	var listed: Array = (r["data"] as Array).filter(func(g): return g["code"] == host.code) if r["ok"] else []
	check("the game is in the guest's list", listed.size() == 1 and int(listed[0]["seat"]) == 1, str(r))
	r = await stranger.my_games()
	check("a stranger lists nothing", r["ok"] and (r["data"] as Array).is_empty(), str(r))

	# The "everyone at once" opening, in a second room.
	r = await host.create_room("Host")
	r = await guest.join_room(host.code, "Guest")
	var sg := GameState.new()
	sg.setup(3, [0, 1], true, true)
	r = await host.start_room(sg.to_dict())
	check("a placing game starts", r["ok"], str(r))
	var mine := Rules.territories_of(sg.owner, 1)
	var left := int(sg.setup_left[1])
	r = await guest.submit_setup({mine[0]: left - 1})
	check("too few armies are refused", not r["ok"], str(r["error"]))
	r = await guest.submit_setup({Rules.territories_of(sg.owner, 0)[0]: left})
	check("someone else's territory is refused", not r["ok"], str(r["error"]))
	r = await stranger.submit_setup({mine[0]: left})
	check("a stranger cannot place", not r["ok"], str(r["error"]))
	r = await guest.submit_setup({mine[0]: left - 2, mine[1]: 2})
	check("an exact placement goes in", r["ok"], str(r))
	r = await guest.submit_setup({mine[0]: left})
	check("placing twice is refused", not r["ok"], str(r["error"]))
	host.version = 1
	r = await host.get_room()
	var st: Dictionary = r["data"]["state"] if r["ok"] and r["data"]["state"] != null else {}
	check("the host sees the merged board",
		not st.is_empty() and int(st["setup_left"][1]) == 0
		and int(st["armies"][mine[0]]) == 1 + left - 2 and int(st["armies"][mine[1]]) == 3,
		str(st.get("setup_left", "")))
	check("the clock is reported", r["ok"] and r["data"].has("turn_age"))

	# Clean up: the room is closed by the leave call only in the lobby, so these
	# age out after a month.
	print("%s" % ("all good" if failures == 0 else "%d failed" % failures))
	quit(0 if failures == 0 else 1)
