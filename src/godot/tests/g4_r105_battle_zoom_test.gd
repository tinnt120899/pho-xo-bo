extends SceneTree
## G4 R105 BATTLE ZOOM selftest — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r105_battle_zoom_test.gd
## Kiem tra: camera zoom tran (Vong 105, G4 §1.4 muc 2) — luoi 12x9
## zoom 1.6x quanh dau si dang toi luot, focus kep de luoi luon
## phu kin man; tile_center/screen_to_tile doi nguoc dung o moi o;
## click qua toa do man hinh van trung o; focus doi theo luot;
## ten dau si o hang duoi khong cham panel duoi.
## In "G4 R105 BATTLE ZOOM TEST: n/n PASS".

var _pass := 0
var _fail := 0
var _scenes: Array = []
var _mbs: Array = []


func _check(test_name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", test_name)
	else:
		_fail += 1
		print("  FAIL ", test_name, " ", detail)


func _init() -> void:
	_test_zoom_consts()
	_test_focus_setup()
	_test_focus_mid_grid()
	_test_focus_clamp_corners()
	_test_roundtrip_all_tiles()
	_test_grid_fills_screen()
	_test_click_through_zoom()
	_test_focus_follows_turn()
	_test_names_above_panel()
	_test_world_screen_inverse()
	print("G4 R105 BATTLE ZOOM TEST: %d/%d PASS" % [_pass, _pass + _fail])
	for s in _scenes:
		s.free()
	for m in _mbs:
		m.free()
	quit(0 if _fail == 0 else 1)


func _new_mb() -> PxbMarketBattle:
	var mb := PxbMarketBattle.new()
	_mbs.append(mb)
	return mb


func _mk_team_a() -> Dictionary:
	return {"id": "doi-ban", "name": "Đội Bạn", "fighters": [
		PxbMarketBattle.create_fighter("ban-1", "Bạn", "Do", "Chao", {"the": 80, "tri": 40, "tam": 50}, []),
		PxbMarketBattle.create_fighter("ban-2", "Bạn Thân", "Xanh", "CaKho", {"the": 40, "tri": 80, "tam": 50}, []),
		PxbMarketBattle.create_fighter("ban-3", "Cô Tư", "Vang", "Loa", {"the": 40, "tri": 50, "tam": 80}, []),
	]}


func _new_scene(mb: PxbMarketBattle) -> BattleScene:
	var res: Dictionary = mb.create_battle({
		"teamA": _mk_team_a(),
		"teamB": PxbMarketBattle.seed_npc_team("doi-cho", "Đội Chợ Đầu Mối", 3),
		"stallId": "sap-cho-dau-moi", "gameDay": 1, "defenderTeam": "B",
	})
	var scene := BattleScene.new()
	scene.setup(mb, res["battle"], load("res://DejaVuSans.ttf"), load("res://DejaVuSans-Bold.ttf"))
	_scenes.append(scene)
	return scene


func _set_active(scene: BattleScene, fighter_id: String) -> void:
	var order: Array = scene.battle.get("turnOrder", [])
	scene.battle["turnIndex"] = order.find(fighter_id)
	scene.battle["activeFighterId"] = fighter_id
	scene._update_battle_focus()


func _test_zoom_consts() -> void:
	_check("zoom: he so 1.6 (cung muc camera map)", is_equal_approx(BattleScene.BATTLE_ZOOM, 1.6))
	_check("zoom: tam focus giua man", BattleScene.BATTLE_FOCUS_SCREEN == Vector2(360, 560))
	_check("zoom: gioi han focus min", BattleScene.BATTLE_FOCUS_MIN == Vector2(249, 460))
	_check("zoom: gioi han focus max", BattleScene.BATTLE_FOCUS_MAX == Vector2(471, 648))


func _test_focus_setup() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	# ban-1 spawn (0,3): tam the gioi (216,456) -> kep ve (249,460).
	_check("focus: setup kep dung (249,460)", scene.battle_focus() == Vector2(249, 460),
		"got %s" % str(scene.battle_focus()))
	_check("zoom: getter 1.6", is_equal_approx(scene.battle_zoom(), 1.6))


func _test_focus_mid_grid() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	var a1: Dictionary = mb.find_fighter(scene.battle, "ban-1")
	a1["x"] = 5
	a1["y"] = 4
	_set_active(scene, "ban-1")
	# Tam the gioi (5,4) = (344,552), trong gioi han nen focus dung tam.
	_check("focus: giua luoi khong kep (344,552)", scene.battle_focus() == Vector2(344, 552),
		"got %s" % str(scene.battle_focus()))
	# Dau si dang toi luot nam dung tam man hinh.
	_check("focus: tam o (5,4) ve dung tam man", scene.tile_center(Vector2i(5, 4)) == Vector2(360, 560),
		"got %s" % str(scene.tile_center(Vector2i(5, 4))))


func _test_focus_clamp_corners() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	var a1: Dictionary = mb.find_fighter(scene.battle, "ban-1")
	a1["x"] = 11
	a1["y"] = 8
	_set_active(scene, "ban-1")
	# Tam the gioi (11,8) = (408,712) -> y kep ve 648.
	_check("focus: goc (11,8) kep y ve 648", scene.battle_focus() == Vector2(408, 648),
		"got %s" % str(scene.battle_focus()))
	a1["x"] = 0
	a1["y"] = 0
	_set_active(scene, "ban-1")
	# Tam the gioi (0,0) = (312,408) -> x giu nguyen, y kep ve 460.
	_check("focus: goc (0,0) kep ve (312,460)", scene.battle_focus() == Vector2(312, 460),
		"got %s" % str(scene.battle_focus()))


func _test_roundtrip_all_tiles() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	var bad := 0
	for y in range(PxbMarketBattle.GRID_H):
		for x in range(PxbMarketBattle.GRID_W):
			var t := Vector2i(x, y)
			if scene.screen_to_tile(scene.tile_center(t)) != t:
				bad += 1
	_check("doi nguoc: 108/108 o qua zoom", bad == 0, "bad=%d" % bad)


func _test_grid_fills_screen() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	var corners: Array[Vector2i] = [Vector2i(0, 0), Vector2i(11, 0), Vector2i(0, 8), Vector2i(11, 8)]
	var min_p := Vector2(1e9, 1e9)
	var max_p := Vector2(-1e9, -1e9)
	for t in corners:
		var c := scene.tile_center(t)
		min_p = Vector2(minf(min_p.x, c.x), minf(min_p.y, c.y))
		max_p = Vector2(maxf(max_p.x, c.x), maxf(max_p.y, c.y))
	var half := Vector2(32.0 * BattleScene.BATTLE_ZOOM, 16.0 * BattleScene.BATTLE_ZOOM)
	min_p -= half
	max_p += half
	# Luoi zoom rong hon man hinh (truoc zoom chi 672px) va van
	# nam gon trong vung trong y 150..990 (duoi HUD, tren panel).
	_check("luoi: rong hon man hinh sau zoom", max_p.x - min_p.x >= 1000.0,
		"w=%.1f" % (max_p.x - min_p.x))
	_check("luoi: mep tren >= 130 (duoi HUD)", min_p.y >= 130.0, "min_y=%.1f" % min_p.y)
	_check("luoi: mep duoi <= 990 (tren panel)", max_p.y <= 990.0, "max_y=%.1f" % max_p.y)


func _test_click_through_zoom() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	# ban-1 (0,3), tam di 3: click dung tam man hinh cua o (1,3).
	_check("click: qua toa do man hinh van di duoc",
		scene.click_screen(scene.tile_center(Vector2i(1, 3))) == "moved")
	_check("click: ban-1 da sang (1,3)",
		Vector2i(int(scene.active_fighter()["x"]), int(scene.active_fighter()["y"])) == Vector2i(1, 3))
	# Click tren vung HUD (y=200, ngoai luoi) thi none.
	_check("click: tren HUD la none", scene.click_screen(Vector2(360, 200)) == "none")
	# Dich xa o goc (11,8): dat dich o do roi click qua man hinh
	# thi chi xem, khong danh (ngoai tam vu khi).
	var mb2 := _new_mb()
	var scene2 := _new_scene(mb2)
	var b2: Dictionary = mb2.find_fighter(scene2.battle, "doi-cho-npc-2")
	b2["x"] = 11
	b2["y"] = 8
	_check("click: dich xa qua zoom chi xem",
		scene2.click_screen(scene2.tile_center(Vector2i(11, 8))) == "selected")


func _test_focus_follows_turn() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	_check("luot: focus ban dau (249,460)", scene.battle_focus() == Vector2(249, 460))
	_check("luot: ket thuc luot ban-1", scene.end_turn_now())
	# Luot sang B1 (doi-cho-npc-1) o (11,3): tam the gioi (568,632)
	# -> focus kep ve (471,632).
	_check("luot: focus theo B1 ve (471,632)", scene.battle_focus() == Vector2(471, 632),
		"got %s" % str(scene.battle_focus()))
	_check("luot: B1 nam trong man hinh",
		scene.tile_center(Vector2i(11, 3)).x >= 0.0 and scene.tile_center(Vector2i(11, 3)).x <= 720.0)


func _test_names_above_panel() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	var a1: Dictionary = mb.find_fighter(scene.battle, "ban-1")
	a1["x"] = 11
	a1["y"] = 8
	var rects := scene.fighter_name_rects()
	var all_above := true
	for nr in rects:
		if (nr["rect"] as Rect2).end.y > BattleScene.FIGHTER_NAME_MAX_Y:
			all_above = false
	_check("ten: dau si (11,8) van tren panel", all_above)
	var r1 := Rect2()
	for nr in rects:
		if str(nr["id"]) == "ban-1":
			r1 = nr["rect"]
	_check("ten: nhan ban-1 (11,8) kep dung 980", is_equal_approx(r1.end.y, 980.0),
		"end_y=%.1f" % r1.end.y)


func _test_world_screen_inverse() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	var ok := true
	for p in [Vector2(56, 408), Vector2(360, 560), Vector2(664, 712), Vector2(216, 456)]:
		if scene.screen_to_world(scene.world_to_screen(p)).distance_to(p) > 0.01:
			ok = false
	_check("chieu: world<->screen doi nguoc dung", ok)
	# Focus hien dung tam man hinh.
	_check("chieu: focus ve dung tam man",
		scene.world_to_screen(scene.battle_focus()) == Vector2(360, 560))
