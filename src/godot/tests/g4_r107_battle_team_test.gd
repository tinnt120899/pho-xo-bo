extends SceneTree
## G4 R107 BATTLE TEAM TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r107_battle_team_test.gd
## Kiem tra chon thanh vien doi truoc tran (vong 107, G4 §128):
## vi tri 1 "Ban" co dinh; vi tri 2/3 doi duoc bang NPC mo khoa
## theo chuong truyen (C1: Ban Than/Co Tu; C2: +Chi Le/Anh Hai;
## C3: +Anh Boc Vac/Bac Tai; C4: +Sinh Vien; C5: +Chu Sap Dem);
## khoa chuong / trung vi tri / id la bi chan; picks di theo save;
## save cu khong co picks thi ve mac dinh. Khong can server.
## In "G4 R107 BATTLE TEAM TEST: n/n PASS".

const GLOBAL_TIMEOUT_MS := 120000

var _pass := 0
var _fail := 0
var _frame := 0
var _phase := 0
var _finished := false
var _main: Node = null


func _check(test_name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", test_name)
	else:
		_fail += 1
		print("  FAIL ", test_name, " ", detail)


func _finish() -> void:
	if _finished:
		return
	_finished = true
	print("G4 R107 BATTLE TEAM TEST: %d/%d PASS" % [_pass, _pass + _fail])
	quit(0 if _fail == 0 else 1)


func _key_b() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_B
	ev.pressed = true
	ev.echo = false
	_main._unhandled_input(ev)


func _fighter(battle: Dictionary, fid: String) -> Dictionary:
	for f in (battle.get("teamA", {}) as Dictionary).get("fighters", []):
		var fd: Dictionary = f
		if String(fd.get("id", "")) == fid:
			return fd
	return {}


func _init() -> void:
	var ps: PackedScene = load("res://Main.tscn")
	_main = ps.instantiate()
	root.add_child(_main)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _finished:
		return
	_frame += 1
	if Time.get_ticks_msec() > GLOBAL_TIMEOUT_MS:
		print("G4 R107 BATTLE TEAM TEST: TIMEOUT")
		quit(1)
		return
	match _phase:
		0:
			# Helper tinh: roster + mo khoa theo chuong + loc picks.
			_check("roster: 8 dau si", _main.BATTLE_FIGHTER_ROSTER.size() == 8)
			var u1: Array = _main.battle_unlocked_fighters(1)
			_check("mo khoa C1: 2 nguoi", u1.size() == 2)
			_check("mo khoa C2: 4 nguoi", _main.battle_unlocked_fighters(2).size() == 4)
			_check("mo khoa C3: 6 nguoi", _main.battle_unlocked_fighters(3).size() == 6)
			_check("mo khoa C4: 7 nguoi", _main.battle_unlocked_fighters(4).size() == 7)
			_check("mo khoa C5: 8 nguoi", _main.battle_unlocked_fighters(5).size() == 8)
			_check("mo khoa C0 tinh nhu C1", _main.battle_unlocked_fighters(0).size() == 2)
			var roles_ok := true
			for f in _main.BATTLE_FIGHTER_ROSTER:
				var fd: Dictionary = f
				if String(fd.get("role", "")) != PxbMarketBattle.role_from_stats(fd.get("stats", {})):
					roles_ok = false
			_check("vai tro roster khop chi so", roles_ok)
			var defs: Dictionary = _main.battle_default_team_picks()
			_check("doi mac dinh slot2 Ban Than", String(defs.get("slot2", "")) == "ban-2")
			_check("doi mac dinh slot3 Co Tu", String(defs.get("slot3", "")) == "ban-3")
			_check("loc: dict rong ve mac dinh",
				_main.clean_battle_team_picks({}, 1) == defs)
			_check("loc: null ve mac dinh",
				_main.clean_battle_team_picks(null, 2) == defs)
			_check("loc: kieu la ve mac dinh",
				_main.clean_battle_team_picks("xau", 2) == defs)
			_check("loc: Chi Le khoa o C1 ve Ban Than",
				String(_main.clean_battle_team_picks({"slot2": "chi-le", "slot3": "ban-3"}, 1).get("slot2", "")) == "ban-2")
			_check("loc: Chi Le mo o C2 giu lai",
				String(_main.clean_battle_team_picks({"slot2": "chi-le", "slot3": "ban-3"}, 2).get("slot2", "")) == "chi-le")
			_check("loc: trung nhau thi slot3 ve mac dinh",
				String(_main.clean_battle_team_picks({"slot2": "chi-le", "slot3": "chi-le"}, 2).get("slot3", "")) == "ban-3")
			_check("loc: Ban o slot2 bi chan",
				String(_main.clean_battle_team_picks({"slot2": "ban-1", "slot3": "ban-3"}, 2).get("slot2", "")) == "ban-2")
			_check("loc: id la bi chan",
				String(_main.clean_battle_team_picks({"slot2": "nguoi-la", "slot3": "ban-3"}, 5).get("slot2", "")) == "ban-2")
			# Dung doi A tu picks + chuong.
			var ids1: Array = _main.battle_team_fighter_ids({}, 1)
			_check("ids mac dinh C1", ids1 == ["ban-1", "ban-2", "ban-3"])
			var team_def: Dictionary = _main.build_battle_team_a({}, {}, 1)
			var fd_def: Array = team_def.get("fighters", [])
			_check("doi A mac dinh: Ban Than/Co Tu",
				String((fd_def[1] as Dictionary).get("name", "")) == "Bạn Thân"
				and String((fd_def[2] as Dictionary).get("name", "")) == "Cô Tư")
			var team_le: Dictionary = _main.build_battle_team_a(
				{}, {"slot2": "chi-le", "slot3": "ban-3"}, 2)
			var fd_le: Array = team_le.get("fighters", [])
			_check("doi A: slot2 Chi Le o C2",
				String((fd_le[1] as Dictionary).get("name", "")) == "Chị Lệ"
				and String((fd_le[1] as Dictionary).get("role", "")) == "Vang"
				and int(((fd_le[1] as Dictionary).get("stats", {}) as Dictionary).get("tam", 0)) == 70)
			_check("doi A: Chi Le vu khi mac dinh CaKho",
				String((fd_le[1] as Dictionary).get("weapon", "")) == "CaKho")
			var team_le_w: Dictionary = _main.build_battle_team_a(
				{"chi-le": "GheNhua"}, {"slot2": "chi-le", "slot3": "ban-3"}, 2)
			_check("doi A: vu khi Chi Le theo picks GheNhua",
				String(((team_le_w.get("fighters", []) as Array)[1] as Dictionary).get("weapon", "")) == "GheNhua")
			var team_le_c1: Dictionary = _main.build_battle_team_a(
				{}, {"slot2": "chi-le", "slot3": "ban-3"}, 1)
			_check("doi A: Chi Le o C1 ve Ban Than",
				String(((team_le_c1.get("fighters", []) as Array)[1] as Dictionary).get("name", "")) == "Bạn Thân")
			var team_hai: Dictionary = _main.build_battle_team_a(
				{}, {"slot2": "ban-2", "slot3": "anh-hai"}, 2)
			var fd_hai: Array = team_hai.get("fighters", [])
			_check("doi A: slot3 Anh Hai o C2",
				String((fd_hai[2] as Dictionary).get("name", "")) == "Anh Hải"
				and String((fd_hai[2] as Dictionary).get("role", "")) == "Do"
				and String((fd_hai[2] as Dictionary).get("weapon", "")) == "Chao")
			_phase = 1
		1:
			if _frame >= 3:
				_check("main chay duoc", _main.current_map_id == 1)
				_main._on_start_pressed()
				_main.story.chapter = 1
				_key_b()
				_phase = 2
		2:
			if _frame >= 6:
				_check("phim B mo man chuan bi", bool(_main._battle_prep_open))
				_check("man chuan bi co 8 nut thanh vien slot2",
					(_main._battle_prep_member_buttons["slot2"] as Dictionary).size() == 8)
				_check("man chuan bi co 8 nut thanh vien slot3",
					(_main._battle_prep_member_buttons["slot3"] as Dictionary).size() == 8)
				var b_le: Button = _main._battle_prep_member_buttons["slot2"]["chi-le"]
				_check("C1: Chi Le khoa (khong bam duoc)", b_le.disabled)
				_check("C1: Chi Le ghi khoa C2", String(b_le.text).contains("(C2)"))
				var b_bt: Button = _main._battle_prep_member_buttons["slot2"]["ban-2"]
				_check("C1: Ban Than dang chon o slot2", String(b_bt.text).begins_with("✓"))
				# Bam khoa / bam id la khong doi picks.
				_main._on_battle_prep_member_pressed("slot2", "chi-le")
				_main._on_battle_prep_member_pressed("slot2", "nguoi-la")
				_main._on_battle_prep_member_pressed("slot1", "chi-le")
				_check("bam khoa/la khong doi picks",
					String(_main.battle_team_picks.get("slot2", "")) == "ban-2")
				_key_b()
				_phase = 3
		3:
			if _frame >= 9:
				_check("phim B dong man chuan bi", not _main._battle_prep_open)
				_main.story.chapter = 2
				_key_b()
				_phase = 4
		4:
			if _frame >= 12:
				_check("C2 mo lai man chuan bi", bool(_main._battle_prep_open))
				var b_le2: Button = _main._battle_prep_member_buttons["slot2"]["chi-le"]
				_check("C2: Chi Le mo khoa (bam duoc)", not b_le2.disabled)
				_main._on_battle_prep_member_pressed("slot2", "chi-le")
				_check("doi slot2 sang Chi Le",
					String(_main.battle_team_picks.get("slot2", "")) == "chi-le")
				_check("nhan slot2 doi theo Chi Le",
					String((_main._battle_prep_fighter_labels["slot2"] as Label).text).contains("Chị Lệ"))
				_check("tom tat doi theo Chi Le",
					String(_main._battle_prep_summary.text).contains("Chị Lệ — Cá khô"))
				var b_le3: Button = _main._battle_prep_member_buttons["slot3"]["chi-le"]
				_check("Chi Le o slot3 thanh da chon", b_le3.disabled
					and String(b_le3.text).contains("đã chọn"))
				_main._on_battle_prep_member_pressed("slot3", "chi-le")
				_check("bam trung vi tri khong doi picks",
					String(_main.battle_team_picks.get("slot3", "")) == "ban-3")
				_phase = 5
		5:
			if _frame >= 15:
				# Vao tran voi Chi Le o slot2.
				_main._on_battle_prep_start_pressed()
				_check("nut Vao tran mo tran", _main.battle_open)
				var f_le: Dictionary = _fighter(_main.battle_scene.battle, "chi-le")
				_check("tran co Chi Le o doi Ban",
					String(f_le.get("name", "")) == "Chị Lệ"
					and String(f_le.get("role", "")) == "Vang"
					and String(f_le.get("weapon", "")) == "CaKho")
				_check("tran giu Co Tu o slot3",
					String(_fighter(_main.battle_scene.battle, "ban-3").get("name", "")) == "Cô Tư")
				_key_b()
				_phase = 6
		6:
			if _frame >= 18:
				_check("phim B dong tran", not _main.battle_open)
				# Save/load giu picks + chuong.
				var sres: Dictionary = _main.save_game(1)
				_check("luu slot 1 ok", bool(sres.get("ok", false)), str(sres))
				_main.battle_team_picks = {}
				var lres: Dictionary = _main.load_game(1)
				_check("tai slot 1 ok", bool(lres.get("ok", false)), str(lres))
				_check("save/load giu slot2 Chi Le",
					String(_main.battle_team_picks.get("slot2", "")) == "chi-le")
				_check("save/load giu chuong 2", int(_main.story.chapter) == 2)
				# Ve chuong 1 roi mo lai man chuan bi: picks khoa phai ve mac dinh.
				_main.story.chapter = 1
				_key_b()
				_phase = 7
		7:
			if _frame >= 22:
				_check("C1 mo lai man chuan bi", bool(_main._battle_prep_open))
				_check("C1: slot2 ve Ban Than sau khi khoa lai",
					String(_main.battle_team_picks.get("slot2", "")) == "ban-2")
				_check("C1: nhan slot2 ve Ban Than",
					String((_main._battle_prep_fighter_labels["slot2"] as Label).text).contains("Bạn Thân"))
				_key_b()
				_phase = 8
		8:
			if _frame >= 25:
				_check("phim B dong man chuan bi", not _main._battle_prep_open)
				_check("dong man chuan bi mo lai input", not _main.player.input_blocked)
				_check("dong man chuan bi hien lai HUD", _main._ui_layer.visible)
				_check("dong man chuan bi khong mo tran", not _main.battle_open)
				_finish()
