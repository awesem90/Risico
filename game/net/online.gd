## Talks to the Risico tables in Supabase, only through the functions in
## supabase/schema.sql.
##
## The publishable key is meant to ship inside apps; the database only lets it
## call those functions. Each install has a secret player token, kept in
## user://online.cfg, that proves which seat is yours.
class_name Online
extends Node

const URL := "https://ddmjuyfswzztnygpfnbi.supabase.co"
const KEY := "sb_publishable_JweK1UnLV7TIxJq78MB-SA__DWPtulU"
const CFG := "user://online.cfg"

var token := ""
var code := ""          ## the room you are in, "" when none
var my_seat := -1
var is_host := false
var version := 0        ## the last state version you sent or received

var _pending: Variant = null   ## newest state waiting to be sent
var _sending := false
var push_failed := ""          ## last push error, for the bar


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	token = str(cfg.get_value("online", "token", ""))
	if token == "":
		token = _uuid()
		cfg.set_value("online", "token", token)
		cfg.save(CFG)


static func _uuid() -> String:
	var b := PackedByteArray()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in 16:
		b.append(rng.randi_range(0, 255))
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	var h := b.hex_encode()
	return "%s-%s-%s-%s-%s" % [h.substr(0, 8), h.substr(8, 4), h.substr(12, 4),
		h.substr(16, 4), h.substr(20, 12)]


## Call one database function. Returns {"ok": bool, "data": ..., "error": text}.
func call_fn(fn: String, args: Dictionary) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = 15.0
	add_child(req)
	var headers := PackedStringArray([
		"apikey: " + KEY,
		"Content-Type: application/json",
	])
	var err := req.request("%s/rest/v1/rpc/%s" % [URL, fn], headers, HTTPClient.METHOD_POST,
		JSON.stringify(args))
	if err != OK:
		req.queue_free()
		return {"ok": false, "data": null, "error": "No connection"}
	var res: Array = await req.request_completed
	req.queue_free()
	var result: int = res[0]
	var status: int = res[1]
	var text: String = (res[3] as PackedByteArray).get_string_from_utf8()
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "data": null, "error": "No connection"}
	var data = JSON.parse_string(text) if text != "" else null
	if status >= 300:
		var msg := "Server error %d" % status
		if data is Dictionary and data.has("message"):
			msg = str(data["message"])
		return {"ok": false, "data": data, "error": msg}
	return {"ok": true, "data": data, "error": ""}


# --- rooms -------------------------------------------------------------------

func create_room(player_name: String) -> Dictionary:
	var r := await call_fn("risico_create_room", {"p_name": player_name, "p_token": token})
	if r["ok"]:
		code = str(r["data"])
		my_seat = 0
		write_notify_config()
		is_host = true
		version = 0
	return r


func join_room(room_code: String, player_name: String) -> Dictionary:
	room_code = room_code.strip_edges().to_upper()
	var r := await call_fn("risico_join_room",
		{"p_code": room_code, "p_name": player_name, "p_token": token})
	if r["ok"]:
		code = room_code
		my_seat = int(r["data"])
		write_notify_config()
		is_host = my_seat == 0
		version = 0
	return r


func leave_room() -> void:
	if code != "":
		call_fn("risico_leave_room", {"p_code": code, "p_token": token})
	code = ""
	my_seat = -1
	is_host = false
	version = 0
	_pending = null


## {status, version, players, state-or-null}. The state only comes when it is
## newer than what you have.
func get_room() -> Dictionary:
	return await call_fn("risico_get_room", {"p_code": code, "p_since": version})


## Leave what the Android turn check needs to ask about your games: the
## server, the publishable key and your token. Written once you play online.
func write_notify_config() -> void:
	var f := FileAccess.open("user://notify.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"url": URL, "key": KEY, "token": token, "on": true}))


## Every game this phone sits in: [{code, seat, name, status, host, players,
## current, phase, winner, setup_left, turn_age}].
func my_games() -> Dictionary:
	return await call_fn("risico_my_games", {"p_token": token})


## Sit back down at a game from the list, without typing its code again.
func resume(game: Dictionary) -> void:
	code = str(game["code"])
	my_seat = int(game["seat"])
	write_notify_config()
	is_host = bool(game["host"])
	version = 0
	_pending = null
	push_failed = ""


## Forget the room on this device without leaving it on the server.
func step_out() -> void:
	code = ""
	my_seat = -1
	is_host = false
	version = 0
	_pending = null


## Send this player's whole opening placement: {territory id: armies}.
func submit_setup(placement: Dictionary) -> Dictionary:
	# The version is left alone: the next check fetches the merged board.
	return await call_fn("risico_submit_setup",
		{"p_code": code, "p_token": token, "p_place": placement})


func start_room(state: Dictionary) -> Dictionary:
	var r := await call_fn("risico_start_room",
		{"p_code": code, "p_token": token, "p_state": state})
	if r["ok"]:
		version = int(r["data"])
	return r


# --- moves -------------------------------------------------------------------

## Queue the state to send. Pushes go one at a time; while one is on its way,
## newer states replace each other so only the latest goes next.
func push(state: Dictionary) -> void:
	_pending = state
	if not _sending:
		_send_loop()


func is_pushing() -> bool:
	return _sending or _pending != null


func _send_loop() -> void:
	_sending = true
	while _pending != null:
		var state: Dictionary = _pending
		_pending = null
		var r := await call_fn("risico_push_state",
			{"p_code": code, "p_token": token, "p_version": version, "p_state": state})
		if r["ok"]:
			version = int(r["data"])
			push_failed = ""
		else:
			push_failed = r["error"]
			if r["error"] == "No connection":
				# Try the same state again in a moment, unless a newer one came.
				if _pending == null:
					_pending = state
				await get_tree().create_timer(2.0).timeout
	_sending = false
