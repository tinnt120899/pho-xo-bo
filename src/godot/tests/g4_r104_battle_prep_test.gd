extends SceneTree
## G4 R104 BATTLE PREP TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r104_battle_prep_test.gd
## Kiem tra man chuan bi tran truoc tran (vong 104, G4 §125):
## phim B mo man chuan bi thay vi vao thang tran demo; moi dau si
## chon 1 trong 4 vu khi; "Vao tran" moi mo tran voi vu khi da
## chon; picks di theo save slot; save cu khong co picks thi ve
## mac dinh. Khong can server.
## Vong 107: nut vu khi theo SLOT (slot1/2/3), picks van theo
## fighter id — cac assert doi "ban-1" -> "slot1" tuong ung.
## In "G4 R104 BATTLE PREP TEST: n/n PASS".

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
	print("G4 R104 BATTLE PREP TEST: %d/%d PASS" % [_pass, _pass + _fail])
	quit(0 if _fail == 0 else 1)


func _key_b() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_B
	ev.pressed = true
	ev.echo = false
	_main._unhandled_input(ev)


func _fighter_weapon(battle: Dictionary, fid: String) -> String:
	for f in (battle.get("teamA", {}) as Dictionary).get("fighters", []):
		var fd: Dictionary = f
		if String(fd.get("id", "")) == fid:
			return String(fd.get("weapon", ""))
	return ""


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
		print("G4 R104 BATTLE PREP TEST: TIMEOUT")
		quit(1)
		return
	match _phase:
		0:
			# Helper tinh (khong can Main chay): mac dinh + loc.
			var defs: Dictionary = _main.battle_prep_default_picks()
			_check("mac dinh: ban-1 Chao", String(defs.get("ban-1", "")) == "Chao")
			_check("mac dinh: ban-2 CaKho", String(defs.get("ban-2", "")) == "CaKho")
			_check("mac dinh: ban-3 Loa", String(defs.get("ban-3", "")) == "Loa")
			_check("mac dinh: dung 3 dau si", defs.size() == 3)
			_check("loc: dict rong ve mac dinh",
				_main.clean_battle_weapon_picks({}) == defs)
			_check("loc: null ve mac dinh",
				_main.clean_battle_weapon_picks(null) == defs)
			_check("loc: kieu la ve mac dinh",
				_main.clean_battle_weapon_picks("xau") == defs)
			var mixed: Dictionary = _main.clean_battle_weapon_picks(
				{"ban-1": "GheNhua", "ban-2": "Xau", "ban-9": "Loa", "ban-3": "Loa"})
			_check("loc: vu khi hop le giu lai", String(mixed.get("ban-1", "")) == "GheNhua")
			_check("loc: vu khi la ve mac dinh", String(mixed.get("ban-2", "")) == "CaKho")
			_check("loc: fighter la bi bo", not mixed.has("ban-9") and mixed.size() == 3)
			# Dung doi A tu picks.
			var team: Dictionary = _main.build_battle_team_a(
				{"ban-1": "Loa", "ban-2": "Loa", "ban-3": "GheNhua"})
			_check("doi A: id doi-ban", String(team.get("id", "")) == "doi-ban")
			var fighters: Array = team.get("fighters", [])
			_check("doi A: 3 dau si", fighters.size() == 3)
			_check("doi A: ban-1 Loa", String((fighters[0] as Dictionary).get("weapon", "")) == "Loa")
			_check("doi A: ban-2 Loa", String((fighters[1] as Dictionary).get("weapon", "")) == "Loa")
			_check("doi A: ban-3 GheNhua", String((fighters[2] as Dictionary).get("weapon", "")) == "GheNhua")
			_check("doi A: ten/vai tro nguyen", String((fighters[0] as Dictionary).get("name", "")) == "Bạn"
				and String((fighters[0] as Dictionary).get("role", "")) == "Do"
				and String((fighters[1] as Dictionary).get("name", "")) == "Bạn Thân"
				and String((fighters[2] as Dictionary).get("name", "")) == "Cô Tư")
			_check("doi A: chi so nguyen", int(((fighters[0] as Dictionary).get("stats", {}) as Dictionary).get("the", 0)) == 80)
			var team_def: Dictionary = _main.build_battle_team_a({})
			_check("doi A: picks rong ve mac dinh",
				String(((team_def.get("fighters", []) as Array)[0] as Dictionary).get("weapon", "")) == "Chao"
				and String(((team_def.get("fighters", []) as Array)[1] as Dictionary).get("weapon", "")) == "CaKho")
			_phase = 1
		1:
			if _frame >= 3:
				_check("main chay duoc", _main.current_map_id == 1)
				_main._on_start_pressed()
				_key_b()
				_phase = 2
		2:
			if _frame >= 6:
				# Phim B mo man chuan bi, chua mo tran.
				_check("phim B mo man chuan bi", bool(_main._battle_prep_open))
				_check("man chuan bi chua mo tran", not _main.battle_open)
				_check("lop chuan bi hien len", _main._battle_prep_layer.visible)
				_check("input map bi khoa khi chuan bi", _main.player.input_blocked)
				_check("HUD an khi chuan bi", not _main._ui_layer.visible)
				_check("man chuan bi co 3 hang dau si (theo slot)", _main._battle_prep_buttons.size() == 3)
				var total_btns := 0
				for fid in _main._battle_prep_buttons:
					total_btns += (_main._battle_prep_buttons[fid] as Dictionary).size()
				_check("man chuan bi co 12 nut vu khi", total_btns == 12)
				var b_chao: Button = _main._battle_prep_buttons["slot1"]["Chao"]
				var b_ghe: Button = _main._battle_prep_buttons["slot1"]["GheNhua"]
				_check("mac dinh: nut Chao cua slot1 dang chon", String(b_chao.text).begins_with("✓"))
				_check("mac dinh: nut GheNhua cua slot1 chua chon", not String(b_ghe.text).begins_with("✓"))
				_check("tom tat hien lua chon mac dinh",
					String(_main._battle_prep_summary.text).contains("Bạn — Chảo"))
				# Doi vu khi ban-1 sang GheNhua.
				_main._on_battle_prep_weapon_pressed("slot1", "GheNhua")
				_check("doi vu khi: picks ban-1 GheNhua",
					String(_main.battle_weapon_picks.get("ban-1", "")) == "GheNhua")
				_check("doi vu khi: nut GheNhua co dau chon", String(b_ghe.text).begins_with("✓"))
				_check("doi vu khi: nut Chao mat dau chon", not String(b_chao.text).begins_with("✓"))
				_check("doi vu khi: tom tat doi theo",
					String(_main._battle_prep_summary.text).contains("Bạn — Ghế nhựa"))
				# Vu khi la / fighter la khong doi picks.
				_main._on_battle_prep_weapon_pressed("slot1", "Xau")
				_main._on_battle_prep_weapon_pressed("slot9", "Loa")
				_check("vu khi la / slot la khong doi picks",
					String(_main.battle_weapon_picks.get("ban-1", "")) == "GheNhua")
				_phase = 3
		3:
			# Vao tran voi vu khi da chon (ban-1 GheNhua).
			_main._on_battle_prep_start_pressed()
			_check("nut Vao tran mo tran", _main.battle_open)
			_check("man chuan bi da dong", not _main._battle_prep_open)
			_check("tran dung vu khi da chon",
				_fighter_weapon(_main.battle_scene.battle, "ban-1") == "GheNhua")
			_check("tran giu vu khi mac dinh con lai",
				_fighter_weapon(_main.battle_scene.battle, "ban-2") == "CaKho"
				and _fighter_weapon(_main.battle_scene.battle, "ban-3") == "Loa")
			_key_b()
			_phase = 4
		4:
			if _frame >= 12:
				_check("phim B dong tran", not _main.battle_open)
				# Save/load giu picks: doi ban-2 sang GheNhua roi luu.
				_main.battle_weapon_picks = {"ban-1": "Loa", "ban-2": "GheNhua", "ban-3": "Chao"}
				var sres: Dictionary = _main.save_game(1)
				_check("luu slot 1 ok", bool(sres.get("ok", false)), str(sres))
				_main.battle_weapon_picks = {}
				var lres: Dictionary = _main.load_game(1)
				_check("tai slot 1 ok", bool(lres.get("ok", false)), str(lres))
				_check("save/load giu picks ban-1 Loa",
					String(_main.battle_weapon_picks.get("ban-1", "")) == "Loa")
				_check("save/load giu picks ban-2 GheNhua",
					String(_main.battle_weapon_picks.get("ban-2", "")) == "GheNhua")
				_check("save/load giu picks ban-3 Chao",
					String(_main.battle_weapon_picks.get("ban-3", "")) == "Chao")
				_phase = 5
		5:
			# Mo lai man chuan bi bang phim B roi dong bang phim B.
			_key_b()
			_phase = 6
		6:
			if _frame >= 16:
				_check("mo lai man chuan bi", bool(_main._battle_prep_open))
				_check("nut GheNhua slot2 van chon sau tai save",
					String((_main._battle_prep_buttons["slot2"]["GheNhua"] as Button).text).begins_with("✓"))
				_key_b()
				_phase = 7
		7:
			if _frame >= 19:
				_check("phim B dong man chuan bi", not _main._battle_prep_open)
				_check("dong man chuan bi mo lai input", not _main.player.input_blocked)
				_check("dong man chuan bi hien lai HUD", _main._ui_layer.visible)
				_check("dong man chuan bi khong mo tran", not _main.battle_open)
				_finish()
