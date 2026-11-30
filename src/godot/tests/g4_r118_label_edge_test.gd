extends SceneTree
## G4 vong 118 — nhan khong cham mep phai man hinh. Chay headless:
##   godot --headless --path src/godot -s res://tests/g4_r118_label_edge_test.gd
## Goc: anh that V117 (Map002, player (5,4)) — nhan hotspot
## "Goc phe lieu cho" (o (10,2), sat mep phai map) bi kep o mep
## phai 704, chi cach man hinh 16px, doc nhu cham mep phai.
## Sua: le mep PHAI nhan len 28px (Marker.LABEL_EDGE_MARGIN_RIGHT),
## ap dung chung o label_screen_rect() + resolver (dich ngang /
## kep cuoi / _nudge_clear_of_signs). Le TRAI GIU 16px: day nhan
## kep-trai sang phai de bien sap — r65 chung minh "Goc Che Tao"
## o camera (9,2) chi cach bien GIA VI ~8px (le trai 28px lam
## de bien 3,5x15px, hoi quy vong 118 da bat duoc). Nhan NPC
## khong xet o day (nhan the gioi co dinh tren dau NPC, chi hien
## khi nguoi choi o gan nen khong ra mep — xem marker.gd
## _npc_label_should_show).

var _pass := 0
var _fail := 0
var _frame := 0
var _state := 0
var _main: Node = null
var _wait_until := 0

func _check(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", name)
	else:
		_fail += 1
		print("  FAIL ", name, " ", detail)

func _display_rect(mk) -> Rect2:
	return mk.label_override if mk.label_override.size != Vector2.ZERO else mk.label_screen_rect()

func _labels_within_margin() -> String:
	# Tra ve "" neu moi nhan hien (tru NPC) nam trong [16, 692]
	# (trai 16 / phai 28 — bat doi xung, xem ghi chu dau file),
	# neu khong tra ve ten nhan vi pham dau tien + rect cua no.
	for mk in _main.iso_map.markers:
		if String(mk.event_data.get("kind", "")) == "npc":
			continue
		var r: Rect2 = _display_rect(mk)
		if r.size == Vector2.ZERO:
			continue
		if r.position.x < 16.0 - 0.5 or r.end.x > 692.0 + 0.5:
			return "%s rect %s" % [String(mk.event_data.get("name", "")), str(r)]
	return ""

func _labels_overlap() -> String:
	var rects := {}
	for mk in _main.iso_map.markers:
		var r: Rect2 = _display_rect(mk)
		if r.size != Vector2.ZERO:
			rects[String(mk.event_data.get("name", ""))] = r
	var keys := rects.keys()
	for i in range(keys.size()):
		for j in range(i + 1, keys.size()):
			if (rects[keys[i]] as Rect2).intersects(rects[keys[j]] as Rect2):
				return "%s vs %s" % [keys[i], keys[j]]
	return ""

func _rect_of(label_name: String) -> Rect2:
	for mk in _main.iso_map.markers:
		if String(mk.event_data.get("name", "")) == label_name:
			return _display_rect(mk)
	return Rect2()

func _init() -> void:
	process_frame.connect(_on_frame)
	var ps: PackedScene = load("res://Main.tscn")
	_main = ps.instantiate()
	root.add_child(_main)

func _on_frame() -> void:
	_frame += 1
	if _frame > 600:
		print("G4 R118 TEST: TIMEOUT")
		quit(1)
		return
	match _state:
		0:
			if _frame >= 3:
				# Hang le mep moi: trai 16 (giu), phai 28 (moi).
				_check("hang LABEL_EDGE_MARGIN_LEFT = 16", Marker.LABEL_EDGE_MARGIN_LEFT == 16.0, str(Marker.LABEL_EDGE_MARGIN_LEFT))
				_check("hang LABEL_EDGE_MARGIN_RIGHT = 28", Marker.LABEL_EDGE_MARGIN_RIGHT == 28.0, str(Marker.LABEL_EDGE_MARGIN_RIGHT))
				_main._on_start_pressed()
				_main.load_map(2, Vector2i(5, 4))
				_wait_until = _frame + 40
				_state = 1
		1:
			if _frame < _wait_until:
				return
			# Trang thai dung anh V117: player (5,4) Map002.
			var r: Rect2 = _rect_of("Góc phế liệu chợ")
			_check("Map002: nhan Goc phe lieu cho hien", r.size != Vector2.ZERO)
			_check("Map002: Goc phe lieu cho khong cham mep phai (<= 692)", r.end.x <= 692.0 + 0.5, str(r))
			_check("Map002: Goc phe lieu cho van sat mep phai (>= 660)", r.end.x >= 660.0, str(r))
			_check("Map002: moi nhan trong le trai 16 / phai 28", _labels_within_margin() == "", _labels_within_margin())
			_check("Map002: nhan khong chong nhau", _labels_overlap() == "", _labels_overlap())
			_main.load_map(1, Vector2i(4, 5))
			_wait_until = _frame + 40
			_state = 2
		2:
			if _frame < _wait_until:
				return
			_check("Map001: moi nhan trong le trai 16 / phai 28", _labels_within_margin() == "", _labels_within_margin())
			_check("Map001: nhan khong chong nhau", _labels_overlap() == "", _labels_overlap())
			_main.load_map(3, Vector2i(5, 4))
			_wait_until = _frame + 40
			_state = 3
		3:
			if _frame < _wait_until:
				return
			_check("Map003: moi nhan trong le trai 16 / phai 28", _labels_within_margin() == "", _labels_within_margin())
			_check("Map003: nhan khong chong nhau", _labels_overlap() == "", _labels_overlap())
			print("G4 R118 TEST: %d/%d PASS" % [_pass, _pass + _fail])
			quit(0 if _fail == 0 else 1)
