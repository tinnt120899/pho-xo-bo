extends SceneTree
## G4 R82 SERVER PERSISTENCE TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r82_server_persistence_test.gd
## Kiem tra vong 82 (G4 §104 — persistence ngay + ledger + holds
## qua restart): server luu ngay/ledger/holds xuong file JSON
## (mac dinh user://pxb_server_state.json; test dung /tmp), nap
## lai khi start_server; stop_server luu truoc khi xoa; autosave
## 5 giay khi co thay doi; file hong/thieu thi khoi dong moi tu
## ngay 1, khong crash; entry sai thi bo entry do, giu phan dung.
## Socket that, server PxbServer that qua loopback, client A tho.
## In "G4 R82 SERVER PERSISTENCE TEST: n/n PASS".

const TEST_PORT := 18782
const STATE_PATH := "/tmp/pxb-r82-state.json"
const PHASE_TIMEOUT_MS := 20000
const GLOBAL_TIMEOUT_MS := 180000

var _pass := 0
var _fail := 0
var _frame := 0
var _started_ms := 0
var _phase := 0
var _step := 0
var _phase_deadline_ms := 0
var _finished := false
var _server: PxbServer = null
var _port := TEST_PORT
var _ca: PxbOnline = null
var _inv_a: PxbInventory = null
var _eco_a: PxbEconomy = null
var _hold_acks_a := 0
var _last_a_hold_ack := {}
var _shop_acks_a := 0
var _shop_target := 0
var _last_a_shop_ack := {}
var _ledger_acks_a := 0
var _ledger_target := 0
var _last_a_ledger_ack := {}
var _expected_money_a := 0
var _autosave_check_at := 0
var _autosave_money := 0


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
	if _ca != null and is_instance_valid(_ca):
		_ca.queue_free()
	if _server != null and is_instance_valid(_server):
		if _server.running:
			_server.stop_server()
		_server.queue_free()
	print("G4 R82 SERVER PERSISTENCE TEST: %d/%d PASS" % [_pass, _pass + _fail])
	quit(0 if _fail == 0 else 1)


func _on_ca_hold_ack(ack: Dictionary) -> void:
	_hold_acks_a += 1
	_last_a_hold_ack = ack


func _on_ca_shop_ack(ack: Dictionary) -> void:
	_shop_acks_a += 1
	_last_a_shop_ack = ack


func _on_ca_ledger_ack(ack: Dictionary) -> void:
	_ledger_acks_a += 1
	_last_a_ledger_ack = ack


func _send_raw(c: PxbOnline, payload: Dictionary) -> bool:
	if c.ws_peer == null:
		return false
	return c.ws_peer.put_packet(JSON.stringify(payload).to_utf8_buffer()) == OK


func _ledger_of(player_id: String) -> Dictionary:
	var e: Variant = _server.ledger.get(player_id, {})
	if e is Dictionary:
		return e
	return {}


func _ledger_money(player_id: String) -> int:
	return int((_ledger_of(player_id)).get("money", -1))


func _hold_of(player_id: String) -> Dictionary:
	var h: Variant = _server.holds.get(player_id, {})
	if h is Dictionary:
		return h
	return {}


func _delete_state_file() -> void:
	if FileAccess.file_exists(STATE_PATH):
		DirAccess.remove_absolute(STATE_PATH)


func _read_state_file() -> Dictionary:
	if not FileAccess.file_exists(STATE_PATH):
		return {}
	var f := FileAccess.open(STATE_PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		return parsed
	return {}


func _restart_server(new_port: int) -> Dictionary:
	if _server != null:
		if _server.running:
			_server.stop_server()
		_server.free()
		_server = null
	_port = new_port
	_server = PxbServer.new()
	_server.state_file_path = STATE_PATH
	root.add_child(_server)
	return _server.start_server(_port)


func _new_client_a() -> void:
	if _ca != null:
		_ca.free()
		_ca = null
	_ca = PxbOnline.new()
	root.add_child(_ca)
	_ca.trade_inventory = _inv_a
	_ca.trade_economy = _eco_a
	_ca.ws_ledger_auto_sync = false
	_ca.ws_stall_hold_synced.connect(_on_ca_hold_ack)
	_ca.ws_shop_buy_acked.connect(_on_ca_shop_ack)
	_ca.ws_ledger_sync_acked.connect(_on_ca_ledger_ack)


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	_delete_state_file()
	# Unit thuan (khong can mang): duong dan mac dinh, loc entry,
	# save/load vong tron, file hong / sai phien ban / thieu file.
	var probe := PxbServer.new()
	_check("state_file mac dinh user://", probe.state_file() == "user://pxb_server_state.json")
	probe.state_file_path = STATE_PATH
	_check("state_file tuy chinh /tmp", probe.state_file() == STATE_PATH)
	_check("load khi chua co file -> chua-co-file",
		String(probe.load_state().get("reason", "")) == "chua-co-file")
	var good_entry := probe._clean_ledger_entry({"money": 100, "items": {"com-tam": 2},
		"reserved": 50, "owned": {"ao-dai": 1}})
	_check("clean ledger entry hop le giu du",
		int(good_entry.get("money", -1)) == 100
		and int((good_entry.get("items", {}) as Dictionary).get("com-tam", -1)) == 2
		and int(good_entry.get("reserved", -1)) == 50
		and int((good_entry.get("owned", {}) as Dictionary).get("ao-dai", -1)) == 1,
		str(good_entry))
	_check("clean ledger entry tien am -> bo",
		probe._clean_ledger_entry({"money": -5, "items": {}, "reserved": 0, "owned": {}}).is_empty())
	_check("clean ledger entry thieu reserved -> bo",
		probe._clean_ledger_entry({"money": 100, "items": {}, "owned": {}}).is_empty())
	_check("clean ledger entry khong phai dict -> bo",
		probe._clean_ledger_entry("x").is_empty())
	var good_hold := probe._clean_hold_entry({"stall_id": "sap-x", "start_day": 5, "until_day": 12})
	_check("clean hold hop le giu du",
		String(good_hold.get("stall_id", "")) == "sap-x"
		and int(good_hold.get("start_day", -1)) == 5
		and int(good_hold.get("until_day", -1)) == 12, str(good_hold))
	_check("clean hold sap rong -> bo",
		probe._clean_hold_entry({"stall_id": "", "start_day": 5, "until_day": 12}).is_empty())
	_check("clean hold until <= start -> bo",
		probe._clean_hold_entry({"stall_id": "sap-x", "start_day": 12, "until_day": 5}).is_empty())
	probe.debug_set_server_day(7)
	probe.ledger = {"player-z": {"money": 123456, "items": {"com-tam": 2},
		"reserved": 0, "owned": {"ao-dai": 1}}}
	probe.holds = {"player-z": {"stall_id": "sap-cho-dau-moi", "start_day": 7,
		"until_day": 14, "synced_at_ms": 111}}
	var saved: Dictionary = probe.save_state()
	_check("save_state ok", bool(saved.get("ok", false)), str(saved))
	_check("save_state xoa dirty", not probe.data().get("state_dirty", true))
	var probe2 := PxbServer.new()
	probe2.state_file_path = STATE_PATH
	var loaded: Dictionary = probe2.load_state()
	_check("load_state ok", bool(loaded.get("ok", false)), str(loaded))
	_check("load: ngay 7 duoc nap lai", probe2.server_day() == 7)
	_check("load: ledger tien 123456 duoc nap lai",
		int((probe2.ledger.get("player-z", {}) as Dictionary).get("money", -1)) == 123456)
	_check("load: hold until 14 duoc nap lai",
		int((probe2.holds.get("player-z", {}) as Dictionary).get("until_day", -1)) == 14)
	probe.free()
	probe2.free()
	# File hong: ghi rac roi load phai bao file-hong, khong crash.
	var wf := FileAccess.open(STATE_PATH, FileAccess.WRITE)
	wf.store_string("khong-phai-json{{{")
	wf.close()
	var probe3 := PxbServer.new()
	probe3.state_file_path = STATE_PATH
	var bad: Dictionary = probe3.load_state()
	_check("load file hong -> file-hong, khong crash",
		not bool(bad.get("ok", true)) and String(bad.get("reason", "")) == "file-hong", str(bad))
	_check("load file hong khong doi ngay (van 1)", probe3.server_day() == 1)
	probe3.free()
	# Phien ban la: doi version roi load phai tu choi.
	var raw_state := _read_state_file()
	var wf2 := FileAccess.open(STATE_PATH, FileAccess.WRITE)
	raw_state["version"] = 99
	wf2.store_string(JSON.stringify({"version": 99, "server_day_base": 7,
		"server_day_started_ms": 1000, "day_length_ms": 1800000,
		"ledger": {}, "holds": {}}))
	wf2.close()
	var probe4 := PxbServer.new()
	probe4.state_file_path = STATE_PATH
	var bad2: Dictionary = probe4.load_state()
	_check("load sai phien ban -> phien-ban-la",
		not bool(bad2.get("ok", true)) and String(bad2.get("reason", "")) == "phien-ban-la", str(bad2))
	probe4.free()
	_delete_state_file()
	# Server that + client A (socket loopback).
	_server = PxbServer.new()
	_server.state_file_path = STATE_PATH
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18782", bool(r.get("ok", false)), str(r))
	_inv_a = PxbInventory.new()
	_eco_a = PxbEconomy.new()
	_new_client_a()
	_phase_deadline_ms = Time.get_ticks_msec() + PHASE_TIMEOUT_MS
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _finished:
		return
	_frame += 1
	if _server != null:
		_server.poll()
	if _ca != null:
		_ca.poll_ws()
	var now := Time.get_ticks_msec()
	if now > _started_ms + GLOBAL_TIMEOUT_MS:
		_check("global timeout 180s (khong treo)", false, "phase=%d step=%d" % [_phase, _step])
		_finish()
		return
	if _frame > 3 and now > _phase_deadline_ms and _phase_deadline_ms > 0:
		_check("phase %d xong truoc deadline" % _phase, false, "step=%d" % _step)
		_finish()
		return
	match _phase:
		0:
			_phase0(now)
		1:
			_phase1(now)
		2:
			_phase2(now)
		3:
			_phase3(now)
		4:
			_phase4(now)
		5:
			_phase5(now)
		6:
			_phase6(now)


# (0) Noi client A, dat ngay 5, sync ledger 5 trieu, giu sap 5->12, mua ao-dai.
func _phase0(now: int) -> void:
	if _frame < 3:
		return
	match _step:
		0:
			_check("seed tui A: com-tam x3", _inv_a.add("com-tam", 3))
			_eco_a.money = 5000000
			var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-a", "An", "mat-khau-test")
			_check("client A noi WS cong 18782", bool(ra.get("ok", false)), str(ra))
			_step = 1
		1:
			if not _ca.is_ws_connected() or _ca.ws_players.size() < 1:
				return
			_server.debug_set_server_day(5)
			var res: Dictionary = _ca.send_ws_day_sync()
			_check("A gui day_sync -> ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _ca.ws_server_day != 5:
				return
			var res2: Dictionary = _ca.send_ws_ledger_sync()
			_check("A gui ledger_sync -> ok", bool(res2.get("ok", false)), str(res2))
			_step = 3
		3:
			if _ledger_money("player-a") != 5000000:
				return
			if int(_last_a_ledger_ack.get("server_day", -1)) != 5:
				return
			_check("ledger A 5 trieu sau sync", _ledger_money("player-a") == 5000000)
			_check("ledger ack kem server_day 5", int(_last_a_ledger_ack.get("server_day", -1)) == 5, str(_last_a_ledger_ack))
			_check("ledger ack khong stale", not bool(_last_a_ledger_ack.get("stale", true)))
			var res3: Dictionary = _ca.send_ws_stall_hold_sync("sap-cho-dau-moi", 5, 12)
			_check("A gui hold sync 5->12 -> ok", bool(res3.get("ok", false)), str(res3))
			_step = 4
		4:
			if _hold_acks_a < 1:
				return
			_check("hold ack ok", bool(_last_a_hold_ack.get("ok", false)), str(_last_a_hold_ack))
			_check("server ghi hold 5->12", int(_hold_of("player-a").get("until_day", -1)) == 12)
			_shop_target = _shop_acks_a + 1
			var res4: Dictionary = _ca.send_ws_shop_buy("ao-dai", 0)
			_check("A gui shop_buy ao-dai -> ok", bool(res4.get("ok", false)), str(res4))
			_step = 5
		5:
			if _shop_acks_a < _shop_target:
				return
			_check("shop ack ok", bool(_last_a_shop_ack.get("ok", false)), str(_last_a_shop_ack))
			_check("shop ack: discount server tinh 10 (dang giu sap)",
				int(_last_a_shop_ack.get("discount_applied", -1)) == 10, str(_last_a_shop_ack))
			_check("shop ack: owned ao-dai 1",
				int((_last_a_shop_ack.get("owned", {}) as Dictionary).get("ao-dai", -1)) == 1)
			_expected_money_a = int(_last_a_shop_ack.get("money", -1))
			_check("ledger A tru tien mua dung so ack", _ledger_money("player-a") == _expected_money_a and _expected_money_a > 0 and _expected_money_a < 5000000)
			_phase = 1
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (1) stop_server luu file: doc JSON kiem ngay/ledger/hold.
func _phase1(now: int) -> void:
	if _step == 0:
		_server.stop_server()
		var st := _read_state_file()
		_check("state file ton tai sau stop", not st.is_empty())
		_check("state file version 1", int(st.get("version", -1)) == 1, str(st))
		_check("state file luu ngay goc 5", int(st.get("server_day_base", -1)) == 5)
		var led: Dictionary = (st.get("ledger", {}) as Dictionary).get("player-a", {})
		_check("state file luu ledger tien dung", int(led.get("money", -1)) == _expected_money_a, str(led))
		_check("state file luu owned ao-dai 1",
			int((led.get("owned", {}) as Dictionary).get("ao-dai", -1)) == 1)
		var h: Dictionary = (st.get("holds", {}) as Dictionary).get("player-a", {})
		_check("state file luu hold 5->12",
			int(h.get("start_day", -1)) == 5 and int(h.get("until_day", -1)) == 12, str(h))
		_check("data() state_dirty false sau stop",
			not bool(_server.data().get("state_dirty", true)))
		_ca.free()
		_ca = null
		_phase = 2
		_step = 0
		_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (2) Restart server: ngay/ledger/hold duoc nap lai (khong ve 1).
func _phase2(now: int) -> void:
	if _step == 0:
		var r: Dictionary = _restart_server(18783)
		_check("server restart mo cong 18783", bool(r.get("ok", false)), str(r))
		_check("restart: ngay van 5 (khong ve 1)", _server.server_day() == 5)
		_check("restart: ledger tien van dung", _ledger_money("player-a") == _expected_money_a)
		_check("restart: hold 5->12 van con", int(_hold_of("player-a").get("until_day", -1)) == 12)
		_check("restart: data() state_dirty false", not bool(_server.data().get("state_dirty", true)))
		_new_client_a()
		var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % _port, "player-a", "An", "mat-khau-test")
		_check("client A noi lai cong 18783", bool(ra.get("ok", false)), str(ra))
		_ledger_target = _ledger_acks_a + 1
		_step = 1
		return
	# (2b) Client moi noi lai: welcome kem ngay 5, auto-sync khong stale.
	if _step == 1:
		if not _ca.is_ws_connected() or _ca.ws_players.size() < 1:
			return
		if _ledger_acks_a < _ledger_target:
			return
		_check("welcome sau restart: A biet ngay 5", _ca.ws_server_day == 5)
		_check("auto-sync sau restart: tien dung, khong stale",
			int(_last_a_ledger_ack.get("money", -1)) == _expected_money_a
			and not bool(_last_a_ledger_ack.get("stale", true)), str(_last_a_ledger_ack))
		_ledger_target = _ledger_acks_a + 1
		var res: Dictionary = _ca.send_ws_ledger_sync()
		_check("A gui lai ledger_sync -> ok", bool(res.get("ok", false)), str(res))
		_step = 2
		return
	if _step == 2:
		if _ledger_acks_a < _ledger_target:
			return
		_check("sync lai sau restart: khong stale", not bool(_last_a_ledger_ack.get("stale", true)))
		_check("sync lai sau restart: tien dung",
			int(_last_a_ledger_ack.get("money", -1)) == _expected_money_a)
		_shop_target = _shop_acks_a + 1
		var res2: Dictionary = _ca.send_ws_shop_buy("ao-dai", 0)
		_check("A mua ao-dai lan 2 (ngay 5) -> ok", bool(res2.get("ok", false)), str(res2))
		_step = 3
		return
	if _step == 3:
		if _shop_acks_a < _shop_target:
			return
		_check("mua lan 2 ack ok (ngay lien tuc de validate)",
			bool(_last_a_shop_ack.get("ok", false)), str(_last_a_shop_ack))
		_check("mua lan 2: owned ao-dai 2",
			int((_last_a_shop_ack.get("owned", {}) as Dictionary).get("ao-dai", -1)) == 2)
		_expected_money_a = int(_last_a_shop_ack.get("money", -1))
		_check("ledger A sau mua lan 2 dung so ack", _ledger_money("player-a") == _expected_money_a)
		_phase = 3
		_step = 0
		_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (3) Autosave: doi tien qua goi tho, KHONG stop — sau 6s file phai co so moi.
func _phase3(now: int) -> void:
	match _step:
		0:
			_autosave_money = _expected_money_a - 100000
			_check("gui tho ledger_sync doi tien",
				_send_raw(_ca, {"type": "ledger_sync", "money": _autosave_money,
					"items": {"com-tam": 3}, "base_money": _expected_money_a,
					"owned": {"ao-dai": 2}}))
			_step = 1
		1:
			if _ledger_money("player-a") != _autosave_money:
				return
			_check("server ghi tien moi truoc autosave", _ledger_money("player-a") == _autosave_money)
			_autosave_check_at = now + 6000
			_step = 2
		2:
			if now < _autosave_check_at:
				return
			var st := _read_state_file()
			var led: Dictionary = (st.get("ledger", {}) as Dictionary).get("player-a", {})
			_check("autosave: file co tien moi ma khong can stop",
				int(led.get("money", -1)) == _autosave_money, str(led))
			_check("autosave: data() state_dirty false",
				not bool(_server.data().get("state_dirty", true)))
			_expected_money_a = _autosave_money
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (4) Doi ngay roi restart: ngay 9 van giu qua restart.
func _phase4(now: int) -> void:
	if _step == 0:
		var r: Dictionary = _restart_server(18784)
		_check("server restart mo cong 18784", bool(r.get("ok", false)), str(r))
		_check("restart truoc khi doi ngay: van ngay 5", _server.server_day() == 5)
		_server.debug_set_server_day(9)
		_check("debug_set_server_day(9) -> ngay 9", _server.server_day() == 9)
		_step = 1
		return
	if _step == 1:
		var r2: Dictionary = _restart_server(18785)
		_check("server restart mo cong 18785", bool(r2.get("ok", false)), str(r2))
		_check("restart sau khi doi ngay: ngay 9 (khong ve 1)", _server.server_day() == 9)
		_check("restart ngay 9: ledger tien van dung", _ledger_money("player-a") == _expected_money_a)
		_check("restart ngay 9: hold 5->12 van trong so",
			int(_hold_of("player-a").get("until_day", -1)) == 12)
		_phase = 5
		_step = 0
		_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (5) File hong -> khoi dong moi ngay 1, khong crash; file thieu -> ngay 1.
func _phase5(now: int) -> void:
	if _step == 0:
		_server.stop_server()
		var wf := FileAccess.open(STATE_PATH, FileAccess.WRITE)
		wf.store_string("khong-phai-json{{{")
		wf.close()
		var probe := PxbServer.new()
		probe.state_file_path = STATE_PATH
		var bad: Dictionary = probe.load_state()
		_check("load file hong -> file-hong",
			not bool(bad.get("ok", true)) and String(bad.get("reason", "")) == "file-hong", str(bad))
		probe.free()
		var r: Dictionary = _restart_server(18786)
		_check("server khoi dong voi file hong -> ok", bool(r.get("ok", false)), str(r))
		_check("file hong: ngay ve 1", _server.server_day() == 1)
		_check("file hong: ledger trong", _server.ledger.is_empty())
		_check("file hong: holds trong", _server.holds.is_empty())
		_step = 1
		return
	if _step == 1:
		_server.stop_server()
		_delete_state_file()
		var probe2 := PxbServer.new()
		probe2.state_file_path = STATE_PATH
		var miss: Dictionary = probe2.load_state()
		_check("load khi thieu file -> chua-co-file",
			not bool(miss.get("ok", true)) and String(miss.get("reason", "")) == "chua-co-file", str(miss))
		probe2.free()
		var r2: Dictionary = _restart_server(18787)
		_check("server khoi dong khi thieu file -> ok", bool(r2.get("ok", false)), str(r2))
		_check("thieu file: ngay 1", _server.server_day() == 1)
		_check("thieu file: ledger trong", _server.ledger.is_empty())
		_phase = 6
		_step = 0
		_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (6) Ket thuc.
func _phase6(now: int) -> void:
	_check("hoan tat vong 82", true)
	_finish()
