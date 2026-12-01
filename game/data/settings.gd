## The player's choices from the Settings screen, kept between sessions in
## user://settings.cfg.
class_name Settings
extends RefCounted

const PATH := "user://settings.cfg"

const SPEED_NAMES := ["Slow", "Normal", "Fast"]
const BOT_STEPS := [0.45, 0.22, 0.08]     ## seconds between bot actions
const TURN_PAUSES := [0.9, 0.5, 0.2]      ## beat at the start of a bot turn

static var opponents := 5                 ## bots you play against, 1-5
static var speed := 1                     ## index into SPEED_NAMES
static var player_name := ""              ## shown to friends in online games
static var _loaded := false


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	opponents = clampi(int(cfg.get_value("game", "opponents", opponents)), 1, 5)
	speed = clampi(int(cfg.get_value("game", "speed", speed)), 0, SPEED_NAMES.size() - 1)
	player_name = str(cfg.get_value("game", "name", ""))


static func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "opponents", opponents)
	cfg.set_value("game", "speed", speed)
	cfg.set_value("game", "name", player_name)
	cfg.save(PATH)


static func bot_step() -> float:
	return BOT_STEPS[speed]


static func turn_pause() -> float:
	return TURN_PAUSES[speed]
