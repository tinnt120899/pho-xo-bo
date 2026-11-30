extends SceneTree
## G4 R81 SERVER DAY TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r81_server_day_test.gd
## Kiem tra vong 80 (G4 §102.5 muc 3 — ngay do server lam chu thay
## vi tin ngay client bao): server giu ngay cua rieng minh (bat dau
## ngay 1 luc mo cong, 1 ngay = 30 phut that, khop GDD /
## PxbBalance.GAME_DAY_MINUTES); welcome + day_sync_ack + moi ack
## mua/ban/sync deu kem server_day; shop_buy / stall_hold_sync kem
## game_day khac ngay server thi bi tu choi "ngay-server-khong-khop"
## (khong tru tien / khong ghi hold); ledger_sync kem ngay lech
## van ack ok (so cai khong phu thuoc ngay) nhung ack tra server_day
## de client dong bo; client lay ws_server_day lam chuan (uu tien
## hon ngay local), phat signal khi ngay doi; Main dong bo lai hold
## khi ngay server doi (con han thi ok, het han thi toast tieng
## Viet); ngay tu tang theo dong ho that (day_length_ms nho de cho
## sang ngay that). Socket that, server PxbServer that qua loopback
## cong 18781, client A + B tho + scene Main that. In
## "G4 R81 SERVER DAY TEST: n/n PASS".

const TEST_PORT := 18781
const PHASE_TIMEOUT_MS := 20000
const GLOBAL_TIMEOUT_MS := 150000

var _pass := 0
var _fail := 0
var _frame := 0
var _started_ms := 0
var _phase := 0
var _step := 0
var _phase_deadline_ms := 0
var _finished := false
var _server: PxbServer = null
var _main: Node = null
var _ca: PxbOnline = null
var _cb: PxbOnline = null
var _inv_a: PxbInventory = null
var _eco_a: PxbEconomy = null
var _inv_b: PxbInventory = null
var _eco_b: PxbEconomy = null
var _hold_acks_a := 0
var _last_a_hold_ack := {}
var _shop_acks_a := 0
var _last_a_shop_ack := {}
var _shop_acks_b := 0
var _last_b_shop_ack := {}
var _ledger_acks_a := 0
var _ledger_acks_target := 0
var _last_a_ledger_ack := {}
var _hold_acks_main := 0
var _last_main_hold_ack := {}
var _day_sig_a := 0
var _day_sig_b := 0
var _day_sig_main := 0
var _unit_day_sig := 0
var _mbs: Array = []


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
	for mb in _mbs:
		if is_instance_valid(mb):
			mb.queue_free()
	print("G4 R81 SERVER DAY TEST: %d/%d PASS" % [_pass, _pass + _fail])
	quit(0 if _fail == 0 else 1)


func _on_ca_hold_ack(ack: Dictionary) -> void:
	_hold_acks_a += 1
	_last_a_hold_ack = ack


func _on_ca_shop_ack(ack: Dictionary) -> void:
	_shop_acks_a += 1
	_last_a_shop_ack = ack


func _on_cb_shop_ack(ack: Dictionary) -> void:
	_shop_acks_b += 1
	_last_b_shop_ack = ack


func _on_ca_ledger_ack(ack: Dictionary) -> void:
	_ledger_acks_a += 1
	_last_a_ledger_ack = ack


func _on_main_hold_ack(ack: Dictionary) -> void:
	_hold_acks_main += 1
	_last_main_hold_ack = ack


func _on_ca_day_changed(_day: int) -> void:
	_day_sig_a += 1


func _on_cb_day_changed(_day: int) -> void:
	_day_sig_b += 1


func _on_main_day_changed(_day: int) -> void:
	_day_sig_main += 1


func _on_unit_day_changed(_day: int) -> void:
	_unit_day_sig += 1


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


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	# Unit thuan (khong can mang): ngay server + cleaner ack + ap ngay client.
	var probe := PxbServer.new()
	_check("server chua mo: ngay 1", probe.server_day() == 1)
	_check("server chua mo: day_length 30 phut", probe.day_length_ms == 1800000)
	_check("server chua mo: day_ends_in_ms trong (0, 30 phut]",
		probe.day_ends_in_ms() > 0 and probe.day_ends_in_ms() <= 1800000)
	_check("server_day_info du khoa",
		int(probe.server_day_info().get("server_day", -1)) == 1
		and int(probe.server_day_info().get("day_length_ms", -1)) == 1800000
		and int(probe.server_day_info().get("day_ends_in_ms", -1)) > 0)
	probe.debug_set_server_day(5)
	_check("debug_set_server_day(5) -> ngay 5", probe.server_day() == 5)
	probe.debug_set_server_day(0)
	_check("debug_set_server_day(0) kep ve 1", probe.server_day() == 1)
	probe.debug_set_server_day(3)
	_check("debug_set_server_day(3) -> ngay 3", probe.server_day() == 3)
	_check("check_client_day: khong kem ngay -> ok",
		bool(probe._check_client_day({}).get("ok", false)))
	_check("check_client_day: game_day 3 = ngay server -> ok",
		bool(probe._check_client_day({"game_day": 3}).get("ok", false)))
	var bad_day: Dictionary = probe._check_client_day({"game_day": 99})
	_check("check_client_day: game_day 99 -> ngay-server-khong-khop",
		not bool(bad_day.get("ok", true))
		and String(bad_day.get("reason", "")) == "ngay-server-khong-khop"
		and int(bad_day.get("server_day", -1)) == 3, str(bad_day))
	_check("check_client_day: game_day chuoi -> bo qua (lenient)",
		bool(probe._check_client_day({"game_day": "3"}).get("ok", false)))
	_check("check_client_day: game_day 0 -> bo qua (lenient)",
		bool(probe._check_client_day({"game_day": 0}).get("ok", false)))
	_check("check_client_day: game_day 2.5 -> bo qua (lenient)",
		bool(probe._check_client_day({"game_day": 2.5}).get("ok", false)))
	probe.free()
	_check("clean shop ack: server_day 3 giu du",
		int(PxbOnline._clean_shop_buy_ack({"req_id": 7, "ok": true,
			"item_id": "ao-dai", "price_paid": 1800000, "fame_gained": 0,
			"money": 3200000, "reserved": 0, "reason": "",
			"discount_applied": 10, "discount_claimed": 10,
			"server_day": 3}).get("server_day", -1)) == 3)
	_check("clean shop ack: thieu server_day -> 0",
		int(PxbOnline._clean_shop_buy_ack({"req_id": 7, "ok": true,
			"item_id": "ao-dai", "price_paid": 1800000, "fame_gained": 0,
			"money": 3200000, "reserved": 0, "reason": "",
			"discount_applied": 10, "discount_claimed": 10}).get("server_day", -2)) == 0)
	_check("clean shop ack: server_day chuoi -> bo goi",
		PxbOnline._clean_shop_buy_ack({"req_id": 7, "ok": true,
			"item_id": "ao-dai", "price_paid": 1800000, "fame_gained": 0,
			"money": 3200000, "reserved": 0, "reason": "",
			"discount_applied": 10, "discount_claimed": 10,
			"server_day": "x"}).is_empty())
	_check("clean hold ack: server_day 3 giu du",
		int(PxbOnline._clean_stall_hold_sync_ack({"req_id": 7,
			"ok": true, "stall_id": "sap-cho-dau-moi", "start_day": 1,
			"until_day": 8, "discount_percent": 10, "holding_stall_id": "",
			"reason": "", "server_day": 3}).get("server_day", -1)) == 3)
	_check("clean ledger ack: server_day 3 giu du",
		int(PxbOnline._clean_ledger_sync_ack({"money": 5000000,
			"items": {}, "reserved": 0, "clamped_money": false,
			"stale": false, "clamped_items": {}, "server_day": 3}).get("server_day", -1)) == 3)
	var fresh := PxbOnline.new()
	_check("client moi: ws_server_day 0", fresh.ws_server_day == 0)
	_check("gui day_sync khi chua noi -> chua-ket-noi-ws",
		String(fresh.send_ws_day_sync().get("reason", "")) == "chua-ket-noi-ws")
	fresh.ws_server_day_changed.connect(_on_unit_day_changed)
	fresh._apply_server_day(3)
	_check("apply server_day 3 -> ws_server_day 3 + signal 1 lan",
		fresh.ws_server_day == 3 and _unit_day_sig == 1)
	fresh._apply_server_day(3)
	_check("apply lai ngay 3 -> khong phat signal nua", _unit_day_sig == 1)
	fresh._apply_server_day(0)
	_check("apply ngay 0 -> giu 3", fresh.ws_server_day == 3 and _unit_day_sig == 1)
	fresh._apply_server_day("x")
	_check("apply ngay chuoi -> giu 3", fresh.ws_server_day == 3 and _unit_day_sig == 1)
	fresh.reset_state()
	_check("reset_state: ws_server_day ve 0", fresh.ws_server_day == 0)
	_check("reset_state: day_ends_in_ms ve 0", fresh.ws_day_ends_in_ms == 0)
	fresh.free()
	_server = PxbServer.new()
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18781", bool(r.get("ok", false)), str(r))
	var ps: PackedScene = load("res://Main.tscn")
	_main = ps.instantiate()
	root.add_child(_main)
	_ca = PxbOnline.new()
	root.add_child(_ca)
	_cb = PxbOnline.new()
	root.add_child(_cb)
	_inv_a = PxbInventory.new()
	_eco_a = PxbEconomy.new()
	_inv_b = PxbInventory.new()
	_eco_b = PxbEconomy.new()
	_ca.trade_inventory = _inv_a
	_ca.trade_economy = _eco_a
	_cb.trade_inventory = _inv_b
	_cb.trade_economy = _eco_b
	_ca.ws_ledger_auto_sync = false
	_cb.ws_ledger_auto_sync = false
	_ca.ws_stall_hold_synced.connect(_on_ca_hold_ack)
	_ca.ws_shop_buy_acked.connect(_on_ca_shop_ack)
	_ca.ws_ledger_sync_acked.connect(_on_ca_ledger_ack)
	_cb.ws_shop_buy_acked.connect(_on_cb_shop_ack)
	_ca.ws_server_day_changed.connect(_on_ca_day_changed)
	_cb.ws_server_day_changed.connect(_on_cb_day_changed)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _finished:
		return
	_frame += 1
	_server.poll()
	_ca.poll_ws()
	_cb.poll_ws()
	var now := Time.get_ticks_msec()
	if now > _started_ms + GLOBAL_TIMEOUT_MS:
		_check("global timeout 150s (khong treo)", false, "phase=%d step=%d" % [_phase, _step])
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
		7:
			_phase7(now)
		8:
			_phase8(now)
		9:
			_phase9(now)
		10:
			_phase10(now)


# (0) Noi 3 client: welcome kem server_day 1, client lay lam chuan.
func _phase0(now: int) -> void:
	if _frame < 3:
		return
	match _step:
		0:
			_main.online.ws_ledger_auto_sync = false
			_main.online.ws_stall_hold_synced.connect(_on_main_hold_ack)
			_main.online.ws_server_day_changed.connect(_on_main_day_changed)
			_check("seed tui A: com-tam x3", _inv_a.add("com-tam", 3))
			_eco_a.money = 5000000
			_eco_b.money = 5000000
			_main.jobs.gold = 1000000000
			_main.economy.money = 1000000000
			var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-a", "An", "mat-khau-test")
			_check("client A noi WS cong 18781", bool(ra.get("ok", false)), str(ra))
			var rb: Dictionary = _cb.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-b", "Binh", "mat-khau-test")
			_check("client B noi WS cong 18781", bool(rb.get("ok", false)), str(rb))
			var rm: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-main", "Mình", "mat-khau-test")
			_check("Main noi WS cong 18781", bool(rm.get("ok", false)), str(rm))
			_step = 1
		1:
			if not (_ca.is_ws_connected() and _cb.is_ws_connected() and _main.online.is_ws_connected()):
				return
			if _server.ledger.size() < 3:
				return
			_check("3 client deu hello + welcome", _ca.ws_players.size() == 3 and _cb.ws_players.size() == 3 and _main.online.ws_players.size() == 3)
			_check("welcome: A lay ngay server 1", _ca.ws_server_day == 1)
			_check("welcome: B lay ngay server 1", _cb.ws_server_day == 1)
			_check("welcome: Main lay ngay server 1", _main.online.ws_server_day == 1)
			_check("welcome: signal ngay doi 1 lan moi client", _day_sig_a == 1 and _day_sig_b == 1 and _day_sig_main == 1)
			_check("server_day() = 1", _server.server_day() == 1)
			_check("server data() server_day 1", int(_server.data().get("server_day", -1)) == 1)
			_check("ledger A: 5 trieu + com-tam 3", _ledger_money("player-a") == 5000000 and int((_ledger_of("player-a").get("items", {}) as Dictionary).get("com-tam", -1)) == 3)
			_phase = 1
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (1) day_sync: server sang ngay 2, A hoi thi biet ngay 2, B van ngay 1.
func _phase1(now: int) -> void:
	match _step:
		0:
			_server.debug_set_server_day(2)
			var res: Dictionary = _ca.send_ws_day_sync()
			_check("A gui day_sync -> ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_server_day != 2:
				return
			_check("day_sync_ack: A biet ngay 2", _ca.ws_server_day == 2)
			_check("day_sync_ack: signal A tang len 2", _day_sig_a == 2)
			_check("day_sync_ack: dem nguoc sang ngay trong (0, 30 phut]",
				_ca.ws_day_ends_in_ms > 0 and _ca.ws_day_ends_in_ms <= 1800000)
			_check("day_sync_ack chi tra cho nguoi hoi: B van ngay 1",
				_cb.ws_server_day == 1 and _day_sig_b == 1)
			_server.debug_set_server_day(1)
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (2) ledger_sync kem ngay lech (2) van ack ok, ack tra server_day 1 de A dong bo lai.
func _phase2(now: int) -> void:
	match _step:
		0:
			_ledger_acks_target = _ledger_acks_a + 1
			var res: Dictionary = _ca.send_ws_ledger_sync()
			_check("A sync ledger kem ngay 2 (lech) -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ledger_acks_a < _ledger_acks_target:
				return
			_check("ledger ack ok (ngay lech khong anh huong so cai)",
				not bool(_last_a_ledger_ack.get("stale", true)), str(_last_a_ledger_ack))
			_check("ledger ack kem server_day 1", int(_last_a_ledger_ack.get("server_day", -1)) == 1, str(_last_a_ledger_ack))
			_check("A dong bo lai ngay 1 theo ack", _ca.ws_server_day == 1)
			_check("signal A tang len 3 (2 -> 1)", _day_sig_a == 3)
			_check("ledger A van 5 trieu", _ledger_money("player-a") == 5000000)
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (3) shop_buy tho kem game_day 99 (tuong lai) -> tu choi, khong tru tien.
func _phase3(now: int) -> void:
	match _step:
		0:
			_ca._ws_shop_pending[901] = {"item_id": "ao-dai", "discount_percent": 10}
			_check("gui tho shop_buy game_day 99",
				_send_raw(_ca, {"type": "shop_buy", "item_id": "ao-dai",
					"discount_percent": 10, "game_day": 99, "req_id": 901}))
			_step = 1
		1:
			if _shop_acks_a < 1:
				return
			_check("ack shop_buy ngay lech: ok=false + ngay-server-khong-khop",
				not bool(_last_a_shop_ack.get("ok", true))
				and String(_last_a_shop_ack.get("reason", "")) == "ngay-server-khong-khop", str(_last_a_shop_ack))
			_check("ack shop_buy ngay lech kem server_day 1",
				int(_last_a_shop_ack.get("server_day", -1)) == 1, str(_last_a_shop_ack))
			_check("ledger A van 5 trieu (khong tru tien)", _ledger_money("player-a") == 5000000)
			_check("shop_log van rong", _server.shop_log.is_empty())
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (4) stall_hold_sync tho kem game_day 99 -> tu choi, khong ghi hold.
func _phase4(now: int) -> void:
	match _step:
		0:
			_ca._ws_hold_pending[902] = {"stall_id": "sap-cho-dau-moi", "start_day": 1, "until_day": 8}
			_check("gui tho hold sync game_day 99",
				_send_raw(_ca, {"type": "stall_hold_sync", "stall_id": "sap-cho-dau-moi",
					"start_day": 1, "until_day": 8, "game_day": 99, "req_id": 902}))
			_step = 1
		1:
			if _hold_acks_a < 1:
				return
			_check("ack hold sync ngay lech: ok=false + ngay-server-khong-khop",
				not bool(_last_a_hold_ack.get("ok", true))
				and String(_last_a_hold_ack.get("reason", "")) == "ngay-server-khong-khop", str(_last_a_hold_ack))
			_check("ack hold sync ngay lech kem server_day 1",
				int(_last_a_hold_ack.get("server_day", -1)) == 1, str(_last_a_hold_ack))
			_check("server chua co hold nao", _server.holds.is_empty())
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (5) A dong bo hold 1->8 qua API (ngay server thang) + mua ao-dai
# khong kem game_day -> van giam 10% theo hold con han.
func _phase5(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _ca.send_ws_stall_hold_sync("sap-cho-dau-moi", 1, 8, -1)
			_check("A dong bo hold 1->8 -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _hold_acks_a < 2:
				return
			_check("ack hold ok + discount 10 + server_day 1",
				bool(_last_a_hold_ack.get("ok", false))
				and int(_last_a_hold_ack.get("discount_percent", -1)) == 10
				and int(_last_a_hold_ack.get("server_day", -1)) == 1, str(_last_a_hold_ack))
			_check("server ghi hold A: sap-cho-dau-moi 1->8",
				String(_hold_of("player-a").get("stall_id", "")) == "sap-cho-dau-moi"
				and int(_hold_of("player-a").get("until_day", -1)) == 8, str(_hold_of("player-a")))
			_ca._ws_shop_pending[903] = {"item_id": "ao-dai", "discount_percent": 10}
			_check("gui tho shop_buy khong kem game_day",
				_send_raw(_ca, {"type": "shop_buy", "item_id": "ao-dai",
					"discount_percent": 10, "req_id": 903}))
			_step = 2
		2:
			if _shop_acks_a < 2:
				return
			_check("ack ok ao-dai gia si 1,8 trieu (khong kem ngay van mua duoc)",
				bool(_last_a_shop_ack.get("ok", false)) and int(_last_a_shop_ack.get("price_paid", -1)) == 1800000, str(_last_a_shop_ack))
			_check("ack discount_applied 10", int(_last_a_shop_ack.get("discount_applied", -1)) == 10, str(_last_a_shop_ack))
			_check("ledger A 5 trieu -> 3,2 trieu", _ledger_money("player-a") == 3200000)
			_phase = 6
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (6) shop_buy tho kem game_day chuoi "1" -> server bo qua, van mua duoc.
func _phase6(now: int) -> void:
	match _step:
		0:
			_ca._ws_shop_pending[904] = {"item_id": "ao-dai", "discount_percent": 10}
			_check("gui tho shop_buy game_day chuoi",
				_send_raw(_ca, {"type": "shop_buy", "item_id": "ao-dai",
					"discount_percent": 10, "game_day": "1", "req_id": 904}))
			_step = 1
		1:
			if _shop_acks_a < 3:
				return
			_check("ack ok (game_day sai kieu bi bo qua, khong phai ngay-server-khong-khop)",
				bool(_last_a_shop_ack.get("ok", false))
				and String(_last_a_shop_ack.get("reason", "")) != "ngay-server-khong-khop", str(_last_a_shop_ack))
			_check("ack van gia si 1,8 trieu", int(_last_a_shop_ack.get("price_paid", -1)) == 1800000, str(_last_a_shop_ack))
			_check("ledger A 3,2 trieu -> 1,4 trieu", _ledger_money("player-a") == 1400000)
			_phase = 7
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (7) Server sang ngay 8: hold 1->8 het han. A + B day_sync truoc
# roi moi gui — A dong bo lai hold thi het han, B mua thi gia day.
func _phase7(now: int) -> void:
	match _step:
		0:
			_server.debug_set_server_day(8)
			var r1: Dictionary = _ca.send_ws_day_sync()
			var r2: Dictionary = _cb.send_ws_day_sync()
			_check("A + B day_sync sang ngay 8", bool(r1.get("ok", false)) and bool(r2.get("ok", false)), str(r1) + str(r2))
			_step = 1
		1:
			if _ca.ws_server_day != 8 or _cb.ws_server_day != 8:
				return
			_check("A + B deu biet ngay 8", _ca.ws_server_day == 8 and _cb.ws_server_day == 8)
			var res: Dictionary = _ca.send_ws_stall_hold_sync("sap-cho-dau-moi", 1, 8, -1)
			_check("A dong bo lai hold 1->8 o ngay 8 -> gui ok", bool(res.get("ok", false)), str(res))
			var res2: Dictionary = _cb.send_ws_shop_buy("ao-dai", 10, -1)
			_check("B mua ao-dai o ngay 8 -> gui ok", bool(res2.get("ok", false)), str(res2))
			_step = 2
		2:
			if _hold_acks_a < 3 or _shop_acks_b < 1:
				return
			_check("ack hold het han o ngay 8",
				not bool(_last_a_hold_ack.get("ok", true))
				and String(_last_a_hold_ack.get("reason", "")) == "het-han-giu-sap", str(_last_a_hold_ack))
			_check("ack B mua gia day 2 trieu (khong giu sap)",
				bool(_last_b_shop_ack.get("ok", false)) and int(_last_b_shop_ack.get("price_paid", -1)) == 2000000, str(_last_b_shop_ack))
			_check("ack B discount_applied 0", int(_last_b_shop_ack.get("discount_applied", -1)) == 0, str(_last_b_shop_ack))
			_check("ledger B 5 trieu -> 3 trieu", _ledger_money("player-b") == 3000000)
			_phase = 8
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (8) Main thang tran giu sap 8->15 o ngay 8; ngay server doi -> Main
# tu dong bo lai hold (ngay 9 con han thi ok, ngay 15 thi het han + toast).
func _phase8(now: int) -> void:
	match _step:
		0:
			_main.day = 8
			_main.online.ws_game_day = 8
			var res: Dictionary = _main.online.send_ws_day_sync()
			_check("Main day_sync o ngay 8 -> ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _main.online.ws_server_day != 8:
				return
			_check("Main biet ngay 8", _main.online.ws_server_day == 8)
			var mb := PxbMarketBattle.new()
			_mbs.append(mb)
			mb.from_data({"holds": {"sap-cho-dau-moi": {
				"stallId": "sap-cho-dau-moi", "teamId": "doi-ban", "teamName": "Đội Bạn",
				"startGameDay": 8, "untilGameDay": 15}}, "history": []})
			_main.battle_mb = mb
			_main._battle_saved = false
			var bs := BattleScene.new()
			bs.battle = {"result": {"rewards": {"teamA": {"famePerFighter": 50}}},
				"hold": {"stallId": "sap-cho-dau-moi", "teamId": "doi-ban",
					"teamName": "Đội Bạn", "startGameDay": 8, "untilGameDay": 15}}
			_main.battle_scene = bs
			_main._on_battle_finished("A")
			_check("Main battle_state co hold sau khi thang tran",
				String(((_main.battle_state.get("holds", {}) as Dictionary).get("sap-cho-dau-moi", {}) as Dictionary).get("stallId", "")) == "sap-cho-dau-moi")
			_step = 2
		2:
			if _hold_acks_main < 1:
				return
			_check("Main dong bo hold 8->15: ack ok + discount 10",
				bool(_last_main_hold_ack.get("ok", false)) and int(_last_main_hold_ack.get("discount_percent", -1)) == 10, str(_last_main_hold_ack))
			_check("server ghi hold Main: sap-cho-dau-moi 8->15",
				String(_hold_of("player-main").get("stall_id", "")) == "sap-cho-dau-moi"
				and int(_hold_of("player-main").get("until_day", -1)) == 15)
			_server.debug_set_server_day(9)
			var res: Dictionary = _main.online.send_ws_day_sync()
			_check("Main day_sync sang ngay 9 -> ok", bool(res.get("ok", false)), str(res))
			_step = 3
		3:
			if _hold_acks_main < 2:
				return
			_check("Main tu dong bo lai hold khi ngay doi: ack ok (con han)",
				bool(_last_main_hold_ack.get("ok", false)), str(_last_main_hold_ack))
			_server.debug_set_server_day(15)
			var res2: Dictionary = _main.online.send_ws_day_sync()
			_check("Main day_sync sang ngay 15 -> ok", bool(res2.get("ok", false)), str(res2))
			_step = 4
		4:
			if _hold_acks_main < 3:
				return
			_check("Main tu dong bo lai hold het han: ack het-han-giu-sap",
				not bool(_last_main_hold_ack.get("ok", true))
				and String(_last_main_hold_ack.get("reason", "")) == "het-han-giu-sap", str(_last_main_hold_ack))
			_check("Main toast bao giu sap het han",
				String(_main._toast.text).contains("hết hạn"), str(_main._toast.text))
			_phase = 9
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (9) Ngay tu tang theo dong ho that: day_length 300ms, cho sang ngay that.
func _phase9(now: int) -> void:
	match _step:
		0:
			_server.day_length_ms = 300
			_server.debug_set_server_day(20)
			_check("dat day_length 300ms + ngay 20", _server.server_day() == 20)
			_step = 1
		1:
			if _server.server_day() < 21:
				return
			_check("ngay server tu tang len 21 theo dong ho that", _server.server_day() >= 21)
			_server.day_length_ms = 1800000
			_server.debug_set_server_day(21)
			var res: Dictionary = _ca.send_ws_day_sync()
			_check("A day_sync sau khi sang ngay -> ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _ca.ws_server_day != 21:
				return
			_check("day_sync_ack: A biet ngay 21", _ca.ws_server_day == 21)
			_check("day_sync_ack: dem nguoc trong (0, 30 phut]",
				_ca.ws_day_ends_in_ms > 0 and _ca.ws_day_ends_in_ms <= 1800000)
			_phase = 10
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (10) data() + reset_state xoa ngay server; xong.
func _phase10(now: int) -> void:
	match _step:
		0:
			_check("server data() server_day 21", int(_server.data().get("server_day", -1)) == 21)
			_ca.reset_state()
			_check("reset_state A: ws_server_day ve 0", _ca.ws_server_day == 0)
			_check("reset_state A: day_ends_in_ms ve 0", _ca.ws_day_ends_in_ms == 0)
			_finish()
