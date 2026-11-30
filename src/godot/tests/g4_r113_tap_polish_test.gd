extends SceneTree
## Vong 113 — Tap-to-move nhanh hon + khong doi map giua duong
## (2 luu y live check V108 29/11).
## (1) Tap (5,1) tu (4,5) tren Map001: duong ngan nhat cu xuyen
## cua (5,4) -> chuyen map giua chung; nay BFS tranh cua, di
## vong (4,4)->(4,3)->(5,3)... toi dich, khong chuyen map.
## (2) Chi co duong xuyen cua moi toi: map hanh lang tong hop
## (tuong kin, chi hang y=4 thong, cua o (5,4)) — duong tranh
## cua rong, path_needs_door() true; Main._tap_to() toast
## "Đi qua cửa mới tới được...".
## (3) Tap chinh o cua (5,4) van di qua cua (co y sang khu).
## (4) Toc do: buoc tap 0.08s/o (AUTO_MOVE_TIME), buoc tay
## 0.15s/o (MOVE_TIME); di tap 5 o het 25 lan _process(0.02),
## di tay 5 o het 40 lan (queue noi buoc ngay trong lan goi
## hoan thanh nen tay tiet kiem 1 lan goi/o so voi tinh tay) —
## tap nhanh gap doi thay vi cham nhu cu.
##   godot --headless --path src/godot -s res://tests/g4_r113_tap_polish_test.gd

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

## Lai tay Player voi buoc 0.02s, dem so lan _process toi khi
## dieu kien dung (tile dich + het buoc + het queue). Tra -1 neu
## qua gioi han (khong toi dich).
func _drive_until(p: Player, target: Vector2i, max_calls: int) -> int:
	var calls := 0
	while calls < max_calls:
		p._process(0.02)
		calls += 1
		if p.tile == target and not p._moving and p._queued_dirs.is_empty():
			return calls
	return -1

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
		print("G4 R113-TAP-POLISH: TIMEOUT o state ", _state)
		quit(1)
		return
	match _state:
		0:
			if _frame >= 3:
				_main._on_start_pressed()
				_check("spawn (4,5)", _main.player.tile == Vector2i(4, 5), str(_main.player.tile))
				_unit_checks()
				# (1) Tap tren Main: cham vao o (5,1) qua input that.
				var sp: Vector2 = _main.get_viewport().get_canvas_transform() * _main.iso_map.tile_center(Vector2i(5, 1))
				_tap_screen(sp)
				_check("tap (5,1) ghi input", _main._last_input == "chạm (5,1)", _main._last_input)
				_check("tap (5,1) dat dich", _main.player._auto_target == Vector2i(5, 1), str(_main.player._auto_target))
				_check("duong tap 5 buoc", _main.player._auto_path.size() == 5, str(_main.player._auto_path))
				_check("duong tap tranh cua (5,4)", not (Vector2i(5, 4) in _main.player._auto_path), str(_main.player._auto_path))
				_wait = 0
				_state = 1
		1:
			_wait += 1
			if _main.player.tile == Vector2i(5, 1) and not _main.player._moving:
				_check("tap-walk toi dich (5,1)", true)
				_check("khong chuyen map giua chung", _main.current_map_id == 1, str(_main.current_map_id))
				_check("khong toast cua khi di tranh cua", not _main._toast.visible, _main._toast.text)
				_state = 2
			elif _wait >= 1200:
				_check("tap-walk toi dich (5,1)", false, "ket o " + str(_main.player.tile))
				_state = 99
		2:
			_synth_door_check()
			_state = 3
		3:
			print("G4 R113-TAP-POLISH: %d/%d PASS" % [_pass, _pass + _fail])
			quit(0 if _fail == 0 else 1)
		99:
			print("G4 R113-TAP-POLISH: %d/%d PASS" % [_pass, _pass + _fail])
			quit(1)

## Kiem tra don vi tren Player + IsoMap rieng (khong qua Main):
## toc do buoc + BFS tranh cua + path_needs_door.
func _unit_checks() -> void:
	var font: Font = load("res://DejaVuSans.ttf")
	var raw := FileAccess.get_file_as_string("res://data/maps.json")
	var data: Dictionary = JSON.parse_string(raw)
	var m1: Dictionary = {}
	for m in data["maps"]:
		if int(m["id"]) == 1:
			m1 = m
	var iso := IsoMap.new()
	root.add_child(iso)
	iso.build(m1, Marker, font, null)
	var p := Player.new()
	root.add_child(p)
	p.set_process(false)  # Chi lai tay _process, cay khong goi them.
	p.place(iso, Vector2i(4, 5))

	# (4) Buoc tay 1 o = 8 lan _process(0.02) (0.15s/o).
	p.press_dir(Vector2i(0, -1))
	_check("buoc tay dung MOVE_TIME 0.15", p._step_time == 0.15, str(p._step_time))
	var manual_one := _drive_until(p, Vector2i(4, 4), 50)
	_check("buoc tay 1 o het 8 lan goi", manual_one == 8, str(manual_one))
	p.release_dir(Vector2i(0, -1))

	# (4) Buoc tap 1 o = 5 lan _process(0.02) (0.08s/o).
	p.place(iso, Vector2i(4, 5))
	p.set_auto_target(Vector2i(4, 4))
	var auto_one := _drive_until(p, Vector2i(4, 4), 50)
	_check("buoc tap 1 o het 5 lan goi", auto_one == 5, str(auto_one))
	_check("buoc tap dung AUTO_MOVE_TIME 0.08", p._step_time == 0.08, str(p._step_time))

	# (1) Duong tap (4,5)->(5,1): 5 buoc, tranh cua, nhanh gap doi.
	p.place(iso, Vector2i(4, 5))
	p.set_auto_target(Vector2i(5, 1))
	_check("BFS tranh cua: duong 5 buoc", p._auto_path.size() == 5, str(p._auto_path))
	_check("BFS tranh cua: khong qua (5,4)", not (Vector2i(5, 4) in p._auto_path), str(p._auto_path))
	_check("co duong tranh cua nen khong can cua", not p.path_needs_door(Vector2i(5, 1)))
	var auto_calls := _drive_until(p, Vector2i(5, 1), 100)
	_check("di tap 5 o het 25 lan goi", auto_calls == 25, str(auto_calls))

	# Di tay 5 o phai (4,5)->(9,5) de doi chieu toc do.
	p.place(iso, Vector2i(4, 5))
	for i in range(5):
		p.press_dir(Vector2i(1, 0))
	p.release_dir(Vector2i(1, 0))
	var manual_calls := _drive_until(p, Vector2i(9, 5), 100)
	_check("di tay 5 o het 40 lan goi", manual_calls == 40, str(manual_calls))
	_check("tap nhanh hon tay (25 < 45)", auto_calls > 0 and manual_calls > 0 and auto_calls + 10 < manual_calls, "%d vs %d" % [auto_calls, manual_calls])

	# (3) Tap chinh o cua van di qua cua.
	p.place(iso, Vector2i(4, 5))
	p.set_auto_target(Vector2i(5, 4))
	_check("tap cua: duong toi cua", p._auto_path.size() == 2, str(p._auto_path))
	_check("tap cua: dich la cua", p._auto_path[p._auto_path.size() - 1] == Vector2i(5, 4), str(p._auto_path))
	_check("tap cua: khong bao can cua", not p.path_needs_door(Vector2i(5, 4)))
	p.queue_free()
	iso.queue_free()

## (2) Map hanh lang tong hop: chi co duong xuyen cua moi toi.
func _synth_door_check() -> void:
	var font: Font = load("res://DejaVuSans.ttf")
	var raw := FileAccess.get_file_as_string("res://data/maps.json")
	var data: Dictionary = JSON.parse_string(raw)
	var m1: Dictionary = {}
	for m in data["maps"]:
		if int(m["id"]) == 1:
			m1 = m
	var synth: Dictionary = m1.duplicate(true)
	var l0: Array = []
	l0.resize(108)
	l0.fill(1)
	var l1: Array = []
	l1.resize(108)
	l1.fill(3)  # Tuong kin khap map (tile atlas 3 hop le).
	for x in range(12):
		l1[4 * 12 + x] = 0  # Chi hang y=4 thong.
	synth["layers"] = [l0, l1]
	synth["events"] = [{"kind": "door", "name": "Cửa test", "tile": [5, 4], "to_map": 2}]
	synth["id"] = 0
	synth["name"] = "Hành lang test"
	var iso := IsoMap.new()
	root.add_child(iso)
	iso.build(synth, Marker, font, null)
	_main.player.place(iso, Vector2i(2, 4))
	_main.player.set_auto_target(Vector2i(8, 4))
	_check("hanh lang: duong tranh cua rong", _main.player._auto_path.is_empty(), str(_main.player._auto_path))
	_check("hanh lang: path_needs_door true", _main.player.path_needs_door(Vector2i(8, 4)))
	_main._tap_to(Vector2i(8, 4))
	_check("hanh lang: toast bao di qua cua", _main._toast.visible and "Đi qua cửa" in _main._toast.text, _main._toast.text)
	_check("hanh lang: nhan vat dung yen", _main.player.tile == Vector2i(2, 4), str(_main.player.tile))
	iso.queue_free()
