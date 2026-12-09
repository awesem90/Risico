## A stand-in friend for testing online play: joins a room by code and plays
## its own turns with the bot brain, sending each move like the app does.
##
##   godot --headless --path game --script res://dev/friend.gd -- <CODE> [minutes]
extends SceneTree

var o: Online


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var code: String = args[0] if args.size() > 0 else ""
	var minutes := float(args[1]) if args.size() > 1 else 5.0
	o = Online.new()
	root.add_child(o)
	o.token = Online._uuid()
	var r := await o.join_room(code, "Friend")
	print("join %s: %s" % [code, r])
	if not r["ok"]:
		quit(1)
		return
	var gs := GameState.new()
	var brain := Bot.new()
	var started := false
	var turns := 0
	var deadline := Time.get_ticks_msec() + int(minutes * 60000)
	while Time.get_ticks_msec() < deadline:
		await create_timer(1.0).timeout
		r = await o.get_room()
		if not r["ok"] or not (r["data"] is Dictionary):
			continue
		var room: Dictionary = r["data"]
		if room["state"] == null:
			continue
		if not started:
			print("game started, I am seat %d" % o.my_seat)
			started = true
		o.version = int(room["version"])
		gs.load_dict(room["state"])
		if gs.winner_seat != -1:
			print("game over, winner seat %d" % gs.winner_seat)
			break
		if gs.phase == GameState.PHASE_SETUP:
			if int(gs.setup_left[o.my_seat]) > 0:
				# Place like a bot would, and send just the additions.
				var before: Dictionary = gs.armies.duplicate()
				gs._bot_place(o.my_seat)
				var place := {}
				for id in gs.armies:
					if int(gs.armies[id]) != int(before[id]):
						place[id] = int(gs.armies[id]) - int(before[id])
				r = await o.submit_setup(place)
				print("placed opening armies: %s" % ("ok" if r["ok"] else r["error"]))
			elif gs.setup_complete() and gs.first_seat == o.my_seat:
				gs.finish_setup()
				o.push(gs.to_dict())
				while o.is_pushing():
					await create_timer(0.1).timeout
				print("started the war: %s" % (o.push_failed if o.push_failed != "" else "sent"))
			continue
		if gs.current != o.my_seat:
			continue
		# My turn: play it out, sending every few actions and at the end.
		turns += 1
		var n := 0
		while gs.current == o.my_seat and gs.winner_seat == -1 and n < 400:
			Bot.apply(gs, brain.next_action(gs))
			n += 1
			if n % 5 == 0:
				o.push(gs.to_dict())
				while o.is_pushing():
					await create_timer(0.1).timeout
		o.push(gs.to_dict())
		while o.is_pushing():
			await create_timer(0.1).timeout
		print("played turn %d (%d actions), now v%d, %s" % [turns, n, o.version,
			o.push_failed if o.push_failed != "" else "sent"])
	quit(0)
