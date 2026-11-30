extends SceneTree
## Probe Vong 114 — tap o cua khi dang dung tren cua co chuyen map khong?
## Tai hien buoc 3 cua browser-verify V114 (FAIL): tren Map002, player
## dung o (5,4) = cua ve Map001; tap dung o do qua input that
## (InputEventScreenTouch + toa do tu get_canvas_transform) — mong
## doi _transfer(1). Chay: godot --headless --path src/godot -s
## res://tests/g4_r114_door_tap_test.gd
## Test hoi quy vong 114: tap o cua khi dang dung tren cua.

var _frame := 0
var _state := 0
var _wait := 0
var _pass := 0
var _fail := 0
var _main: Node = null


func _check(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", name)
	else:
		_fail += 1
		print("  FAIL ", name, " ", detail)


func _tap_screen(pos: Vector2) -> void:
	var ev := InputEventScreenTouch.new()
	ev.position = pos
	ev.pressed = true
	_main._unhandled_input(ev)


func _init() -> void:
	process_frame.connect(_on_frame)
	var ps: PackedScene = load("res://Main.tscn")
	_main = ps.instantiate()
	root.add_child(_main)


func _on_frame() -> void:
	_frame += 1
	if _frame > 3000:
		print("G4 R114-DOOR-TAP-TEST: TIMEOUT o state ", _state)
		quit(1)
		return
	match _state:
		0:
			if _frame >= 3:
				_main._on_start_pressed()
				_check("spawn (4,5) map1", _main.player.tile == Vector2i(4, 5) and _main.current_map_id == 1, str(_main.player.tile) + " map" + str(_main.current_map_id))
				# Tap cua (5,4) tu (4,5): di toi cua -> sang Map002.
				var sp: Vector2 = _main.get_viewport().get_canvas_transform() * _main.iso_map.tile_center(Vector2i(5, 4))
				print("  INFO tap cua Map001 tai man hinh ", sp)
				_tap_screen(sp)
				_wait = 0
				_state = 1
		1:
			_wait += 1
			if _main.current_map_id == 2 and _main.player.tile == Vector2i(5, 4):
				_check("tap cua sang Map002", true)
				# Dang dung tren cua (5,4) Map002: tap dung o do.
				var sp2: Vector2 = _main.get_viewport().get_canvas_transform() * _main.iso_map.tile_center(Vector2i(5, 4))
				print("  INFO tap cua Map002 tai man hinh ", sp2, " last_input truoc: ", _main._last_input)
				_tap_screen(sp2)
				print("  INFO sau tap: last_input=", _main._last_input, " map=", _main.current_map_id, " tile=", _main.player.tile)
				_wait = 0
				_state = 2
			elif _wait >= 1200:
				_check("tap cua sang Map002", false, "ket o map " + str(_main.current_map_id) + " " + str(_main.player.tile))
				_state = 99
		2:
			_wait += 1
			if _main.current_map_id == 1:
				_check("tap cua khi dung tren cua ve Map001", true)
				_state = 3
			elif _wait >= 600:
				_check("tap cua khi dung tren cua ve Map001", false, "van o map " + str(_main.current_map_id) + " tile " + str(_main.player.tile) + " last_input=" + _main._last_input)
				_state = 3
		3:
			print("G4 R114-DOOR-TAP-TEST: %d/%d PASS" % [_pass, _pass + _fail])
			quit(0 if _fail == 0 else 1)
		99:
			print("G4 R114-DOOR-TAP-TEST: %d/%d PASS" % [_pass, _pass + _fail])
			quit(1)
