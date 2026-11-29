extends SceneTree
## G4 R106 BATTLE OVERVIEW selftest — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r106_battle_overview_test.gd
## Kiem tra: nut xem toan luoi (Vong 106, G4 §1.4 muc 2) — phim O /
## nut "Toan luoi" doi giua can canh (zoom 1.6, focus theo dau si)
## va toan luoi (zoom 1.0, focus tam luoi); luoi 12x9 vua gon man
## hinh o overview; doi nguoc tile dung; click qua toa do man hinh
## van di duoc; doi luot khong lac focus khi overview; ten khong
## cham panel; vi tri ve snap ngay khi doi zoom (khong truot).
## In "G4 R106 BATTLE OVERVIEW TEST: n/n PASS".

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
	_test_overview_consts()
	_test_default_zoomed()
	_test_toggle()
	_test_set_idempotent()
	_test_overview_grid_fits()
	_test_roundtrip_overview()
	_test_world_screen_inverse_overview()
	_test_click_button()
	_test_click_tile_overview()
	_test_focus_stays_overview_on_turn()
	_test_names_overview()
	_test_key_o()
	_test_visual_snap_on_toggle()
	_test_status_fields()
	print("G4 R106 BATTLE OVERVIEW TEST: %d/%d PASS" % [_pass, _pass + _fail])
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


func _test_overview_consts() -> void:
	_check("overview: zoom 1.0", is_equal_approx(BattleScene.OVERVIEW_ZOOM, 1.0))
	_check("overview: focus tam luoi (360,560)", BattleScene.OVERVIEW_FOCUS == Vector2(360, 560))
	var r := BattleScene.new().overview_rect()
	_check("overview: nut trong man hinh", r.end.x <= 720.0 and r.end.y <= 130.0,
		"rect=%s" % str(r))
	_check("overview: nut tren vung luoi (y<300)", r.end.y < 300.0, "end_y=%.1f" % r.end.y)


func _test_default_zoomed() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	_check("mac dinh: khong overview", not scene.is_overview())
	_check("mac dinh: zoom 1.6", is_equal_approx(scene.battle_zoom(), 1.6))
	_check("mac dinh: status overview false", bool(scene.battle_status().get("overview", true)) == false)
	_check("mac dinh: status zoom 1.6", is_equal_approx(float(scene.battle_status().get("zoom", 0.0)), 1.6))


func _test_toggle() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	_check("doi: toggle ve true", scene.toggle_overview())
	_check("doi: zoom 1.0 sau toggle", is_equal_approx(scene.battle_zoom(), 1.0))
	_check("doi: focus ve tam luoi", scene.battle_focus() == Vector2(360, 560),
		"got %s" % str(scene.battle_focus()))
	_check("doi: toggle lai ve false", not scene.toggle_overview())
	_check("doi: zoom 1.6 tro lai", is_equal_approx(scene.battle_zoom(), 1.6))
	# ban-1 (0,3): tam the gioi (216,456) -> kep ve (249,460) nhu r105.
	_check("doi: focus tro ve theo dau si (249,460)", scene.battle_focus() == Vector2(249, 460),
		"got %s" % str(scene.battle_focus()))


func _test_set_idempotent() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	scene.set_overview(true)
	scene.set_overview(true)
	_check("set: goi 2 lan van overview", scene.is_overview())
	_check("set: focus khong doi sau goi lap", scene.battle_focus() == Vector2(360, 560))
	scene.set_overview(false)
	scene.set_overview(false)
	_check("set: tat 2 lan van can canh", not scene.is_overview())


func _test_overview_grid_fits() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	scene.set_overview(true)
	var min_p := Vector2(1e9, 1e9)
	var max_p := Vector2(-1e9, -1e9)
	var bad_center := 0
	for y in range(PxbMarketBattle.GRID_H):
		for x in range(PxbMarketBattle.GRID_W):
			var c := scene.tile_center(Vector2i(x, y))
			if c.x < 0.0 or c.x > 720.0 or c.y < 150.0 or c.y > 990.0:
				bad_center += 1
			min_p = Vector2(minf(min_p.x, c.x), minf(min_p.y, c.y))
			max_p = Vector2(maxf(max_p.x, c.x), maxf(max_p.y, c.y))
	var half := Vector2(32.0 * BattleScene.OVERVIEW_ZOOM, 16.0 * BattleScene.OVERVIEW_ZOOM)
	min_p -= half
	max_p += half
	_check("luoi: 108/108 tam o trong man hinh", bad_center == 0, "bad=%d" % bad_center)
	# Luoi the gioi x 24..696, y 392..728 — vua gon trong man, duoi
	# HUD va tren panel, khong can cuon.
	_check("luoi: mep trai >= 0", min_p.x >= 0.0, "min_x=%.1f" % min_p.x)
	_check("luoi: mep phai <= 720", max_p.x <= 720.0, "max_x=%.1f" % max_p.x)
	_check("luoi: mep tren >= 130 (duoi HUD)", min_p.y >= 130.0, "min_y=%.1f" % min_p.y)
	_check("luoi: mep duoi <= 990 (tren panel)", max_p.y <= 990.0, "max_y=%.1f" % max_p.y)


func _test_roundtrip_overview() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	scene.set_overview(true)
	var bad := 0
	for y in range(PxbMarketBattle.GRID_H):
		for x in range(PxbMarketBattle.GRID_W):
			var t := Vector2i(x, y)
			if scene.screen_to_tile(scene.tile_center(t)) != t:
				bad += 1
	_check("doi nguoc: 108/108 o o overview", bad == 0, "bad=%d" % bad)


func _test_world_screen_inverse_overview() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	scene.set_overview(true)
	var ok := true
	for p in [Vector2(24, 392), Vector2(360, 560), Vector2(696, 728), Vector2(216, 456)]:
		if scene.screen_to_world(scene.world_to_screen(p)).distance_to(p) > 0.01:
			ok = false
	_check("chieu: world<->screen doi nguoc dung o overview", ok)
	_check("chieu: focus overview ve dung tam man",
		scene.world_to_screen(scene.battle_focus()) == Vector2(360, 560))


func _test_click_button() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	var c := scene.overview_rect().get_center()
	_check("click nut: tra 'overview'", scene.click_screen(c) == "overview")
	_check("click nut: da bat overview", scene.is_overview())
	_check("click nut: bam lai tra 'overview'", scene.click_screen(c) == "overview")
	_check("click nut: da tat overview", not scene.is_overview())
	_check("click nut: zoom tro ve 1.6", is_equal_approx(scene.battle_zoom(), 1.6))


func _test_click_tile_overview() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	scene.set_overview(true)
	# ban-1 (0,3), tam di 3: click dung tam man hinh cua o (1,3).
	_check("click o overview: di duoc",
		scene.click_screen(scene.tile_center(Vector2i(1, 3))) == "moved")
	_check("click o overview: ban-1 da sang (1,3)",
		Vector2i(int(scene.active_fighter()["x"]), int(scene.active_fighter()["y"])) == Vector2i(1, 3))
	# Click tren vung HUD (y=200, ngoai luoi) thi none.
	_check("click o overview: tren HUD la none", scene.click_screen(Vector2(360, 200)) == "none")


func _test_focus_stays_overview_on_turn() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	scene.set_overview(true)
	_check("luot overview: ket thuc luot ban-1", scene.end_turn_now())
	# Luot sang B1 (doi-cho-npc-1) o (11,3) nhung overview giu focus.
	_check("luot overview: focus van tam luoi", scene.battle_focus() == Vector2(360, 560),
		"got %s" % str(scene.battle_focus()))
	scene.set_overview(false)
	# Tat overview: focus theo lai dau si dang toi luot (471,632).
	_check("luot overview: tat thi focus theo B1 (471,632)", scene.battle_focus() == Vector2(471, 632),
		"got %s" % str(scene.battle_focus()))


func _test_names_overview() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	var a1: Dictionary = mb.find_fighter(scene.battle, "ban-1")
	a1["x"] = 11
	a1["y"] = 8
	scene.set_overview(true)
	var rects := scene.fighter_name_rects()
	var all_ok := true
	for nr in rects:
		var r: Rect2 = nr["rect"]
		if r.end.y > BattleScene.FIGHTER_NAME_MAX_Y or r.position.x < 0.0 or r.end.x > 720.0:
			all_ok = false
	_check("ten overview: tat ca trong man, tren panel", all_ok)


func _test_key_o() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	var ev := InputEventKey.new()
	ev.keycode = KEY_O
	ev.pressed = true
	ev.echo = false
	scene._unhandled_input(ev)
	_check("phim O: bat overview", scene.is_overview())
	scene._unhandled_input(ev)
	_check("phim O: tat overview", not scene.is_overview())
	var ev_p := InputEventKey.new()
	ev_p.keycode = KEY_P
	ev_p.pressed = true
	ev_p.echo = false
	scene._unhandled_input(ev_p)
	_check("phim P: khong doi che do", not scene.is_overview())


func _test_visual_snap_on_toggle() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	scene.set_overview(true)
	# Vi tri ve snap ngay ve o logic o zoom moi, khong truot.
	var want: Vector2 = scene.tile_center(Vector2i(0, 3)) + Vector2(0, -4)
	_check("snap: vi tri ve ban-1 khop ngay sau toggle",
		scene.visual_pos_of("ban-1").distance_to(want) < 0.01,
		"got %s want %s" % [str(scene.visual_pos_of("ban-1")), str(want)])
	scene.set_overview(false)
	want = scene.tile_center(Vector2i(0, 3)) + Vector2(0, -4)
	_check("snap: vi tri ve khop ngay khi tat overview",
		scene.visual_pos_of("ban-1").distance_to(want) < 0.01)


func _test_status_fields() -> void:
	var mb := _new_mb()
	var scene := _new_scene(mb)
	scene.set_overview(true)
	_check("status: overview true", bool(scene.battle_status().get("overview", false)))
	_check("status: zoom 1.0", is_equal_approx(float(scene.battle_status().get("zoom", 0.0)), 1.0))
	scene.set_overview(false)
	_check("status: overview false tro lai", bool(scene.battle_status().get("overview", true)) == false)
