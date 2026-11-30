extends SceneTree
## G4 R80 STALL HOLD SERVER TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r80_stall_hold_server_test.gd
## Kiem tra vong 80 (G4 §101.5 muc 3 — dong bo giu sap len server de
## validate discount gia si that thay vi tin so client khai): server
## giu so holds (1 nguoi toi da 1 sap, toi da 7 ngay, khong giu tu
## tuong lai, het han thi het giam) + ngay game chi tang; shop_buy
## ap discount 10% CHI khi dang giu sap con han (khai 50% cung chi
## duoc 10%, khong giu thi 0%, phong-tro khong bao gio giam) + tra
## discount_applied/discount_claimed trong ack; quyet toan dau gia
## phi 4% (nhan 96%) khi nguoi ban dang giu sap; client gui
## stall_hold_sync (sau khi thang tran + khi (re)connect) + ap ack;
## Main dong bo hold sau khi thang tran tranh sap. Socket that,
## server PxbServer that qua loopback cong 18780, client A + B tho
## + scene Main that. In "G4 R80 STALL HOLD SERVER TEST: n/n PASS".

const TEST_PORT := 18780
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
var _hold_acks_b := 0
var _last_b_hold_ack := {}
var _hold_acks_main := 0
var _last_main_hold_ack := {}
var _shop_acks_a := 0
var _last_a_shop_ack := {}
var _shop_acks_b := 0
var _last_b_shop_ack := {}
var _ledger_acks_a := 0
var _ledger_acks_target := 0 # so ack ledger A can doi o phase 5/7 (tranh race: ack khoi tao o phase 0 da dem truoc)
var _dropped_before := 0 # dropped_packets truoc khi gui goi tho o phase 6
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
	print("G4 R80 STALL HOLD SERVER TEST: %d/%d PASS" % [_pass, _pass + _fail])
	quit(0 if _fail == 0 else 1)


func _on_ca_hold_ack(ack: Dictionary) -> void:
	_hold_acks_a += 1
	_last_a_hold_ack = ack


func _on_cb_hold_ack(ack: Dictionary) -> void:
	_hold_acks_b += 1
	_last_b_hold_ack = ack


func _on_main_hold_ack(ack: Dictionary) -> void:
	_hold_acks_main += 1
	_last_main_hold_ack = ack


func _on_ca_shop_ack(ack: Dictionary) -> void:
	_shop_acks_a += 1
	_last_a_shop_ack = ack


func _on_cb_shop_ack(ack: Dictionary) -> void:
	_shop_acks_b += 1
	_last_b_shop_ack = ack


func _on_ca_ledger_ack(_ack: Dictionary) -> void:
	_ledger_acks_a += 1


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
	# Unit thuan (khong can mang): gui khi chua noi + lam sach ack.
	var fresh := PxbOnline.new()
	_check("gui stall_hold_sync khi chua noi -> chua-ket-noi-ws",
		String(fresh.send_ws_stall_hold_sync("sap-cho-dau-moi", 3, 10, 3).get("reason", "")) == "chua-ket-noi-ws")
	_check("gui shop_buy kem game_day khi chua noi -> chua-ket-noi-ws",
		String(fresh.send_ws_shop_buy("ao-dai", 10, 3).get("reason", "")) == "chua-ket-noi-ws")
	_check("clean hold ack: req_id 0 -> bo goi",
		PxbOnline._clean_stall_hold_sync_ack({"req_id": 0, "ok": true,
			"stall_id": "sap-cho-dau-moi", "start_day": 3, "until_day": 10,
			"discount_percent": 10, "holding_stall_id": "", "reason": ""}).is_empty())
	_check("clean hold ack: ok khong phai bool -> bo goi",
		PxbOnline._clean_stall_hold_sync_ack({"req_id": 1, "ok": "yes",
			"stall_id": "sap-cho-dau-moi", "start_day": 3, "until_day": 10,
			"discount_percent": 10, "holding_stall_id": "", "reason": ""}).is_empty())
	_check("clean hold ack: discount 99 -> bo goi",
		PxbOnline._clean_stall_hold_sync_ack({"req_id": 1, "ok": true,
			"stall_id": "sap-cho-dau-moi", "start_day": 3, "until_day": 10,
			"discount_percent": 99, "holding_stall_id": "", "reason": ""}).is_empty())
	_check("clean hold ack: start_day am -> bo goi",
		PxbOnline._clean_stall_hold_sync_ack({"req_id": 1, "ok": true,
			"stall_id": "sap-cho-dau-moi", "start_day": -1, "until_day": 10,
			"discount_percent": 10, "holding_stall_id": "", "reason": ""}).is_empty())
	var clean_hold := PxbOnline._clean_stall_hold_sync_ack({"req_id": 7,
		"ok": true, "stall_id": "sap-cho-dau-moi", "start_day": 3,
		"until_day": 10, "discount_percent": 10, "holding_stall_id": "",
		"reason": ""})
	_check("clean hold ack: giu du truong",
		int(clean_hold.get("req_id", -1)) == 7 and bool(clean_hold.get("ok", false))
		and String(clean_hold.get("stall_id", "")) == "sap-cho-dau-moi"
		and int(clean_hold.get("start_day", -1)) == 3
		and int(clean_hold.get("until_day", -1)) == 10
		and int(clean_hold.get("discount_percent", -1)) == 10)
	_check("clean shop ack: discount_applied/claimed giu du",
		int(PxbOnline._clean_shop_buy_ack({"req_id": 7, "ok": true,
			"item_id": "ao-dai", "price_paid": 1800000, "fame_gained": 0,
			"money": 3200000, "reserved": 0, "reason": "",
			"discount_applied": 10, "discount_claimed": 10}).get("discount_applied", -1)) == 10
		and int(PxbOnline._clean_shop_buy_ack({"req_id": 7, "ok": true,
			"item_id": "ao-dai", "price_paid": 1800000, "fame_gained": 0,
			"money": 3200000, "reserved": 0, "reason": "",
			"discount_applied": 10, "discount_claimed": 50}).get("discount_claimed", -1)) == 50)
	_check("clean shop ack: discount_applied 51 -> bo goi",
		PxbOnline._clean_shop_buy_ack({"req_id": 7, "ok": true,
			"item_id": "ao-dai", "price_paid": 1800000, "fame_gained": 0,
			"money": 3200000, "reserved": 0, "reason": "",
			"discount_applied": 51, "discount_claimed": 10}).is_empty())
	_check("clean shop ack: thieu discount -> -1 (server cu)",
		int(PxbOnline._clean_shop_buy_ack({"req_id": 7, "ok": true,
			"item_id": "ao-dai", "price_paid": 2000000, "fame_gained": 0,
			"money": 3000000, "reserved": 0, "reason": ""}).get("discount_applied", -2)) == -1)
	fresh.free()
	_server = PxbServer.new()
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18780", bool(r.get("ok", false)), str(r))
	# Vong 81: ngay server phai = 3 vi cac phase dung game_day 3
	# (server moi mo thi ngay 1 — chua tung co client nao bao ngay).
	_server.debug_set_server_day(3)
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
	_cb.ws_stall_hold_synced.connect(_on_cb_hold_ack)
	_ca.ws_shop_buy_acked.connect(_on_ca_shop_ack)
	_cb.ws_shop_buy_acked.connect(_on_cb_shop_ack)
	_ca.ws_ledger_sync_acked.connect(_on_ca_ledger_ack)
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


func _phase0(now: int) -> void:
	if _frame < 3:
		return
	match _step:
		0:
			_main.online.ws_ledger_auto_sync = false
			_main.online.ws_stall_hold_synced.connect(_on_main_hold_ack)
			_check("seed tui A: com-tam x3", _inv_a.add("com-tam", 3))
			_eco_a.money = 5000000
			_eco_b.money = 5000000
			_main.jobs.gold = 1000000000
			_main.economy.money = 1000000000
			var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-a", "An", "mat-khau-test")
			_check("client A noi WS cong 18780", bool(ra.get("ok", false)), str(ra))
			var rb: Dictionary = _cb.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-b", "Binh", "mat-khau-test")
			_check("client B noi WS cong 18780", bool(rb.get("ok", false)), str(rb))
			var rm: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-main", "Mình", "mat-khau-test")
			_check("Main noi WS cong 18780", bool(rm.get("ok", false)), str(rm))
			_step = 1
		1:
			if not (_ca.is_ws_connected() and _cb.is_ws_connected() and _main.online.is_ws_connected()):
				return
			if _server.ledger.size() < 3:
				return
			_check("3 client deu hello + welcome", _ca.ws_players.size() == 3 and _cb.ws_players.size() == 3 and _main.online.ws_players.size() == 3)
			_check("ledger A: 5 trieu + com-tam 3", _ledger_money("player-a") == 5000000 and int((_ledger_of("player-a").get("items", {}) as Dictionary).get("com-tam", -1)) == 3)
			_check("ledger B: 5 trieu", _ledger_money("player-b") == 5000000)
			_check("ledger Main: 1 ti", _ledger_money("player-main") == 1000000000)
			_check("server chua co hold nao", _server.holds.is_empty())
			_phase = 1
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (1) A dong bo hold hop le: sap-cho-dau-moi, ngay 3 -> 10, ngay
# hien tai 3 — ack ok + discount 10, server ghi so + nho ngay 3.
func _phase1(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _ca.send_ws_stall_hold_sync("sap-cho-dau-moi", 3, 10, 3)
			_check("A dong bo hold -> gui ok req_id 1", bool(res.get("ok", false)) and int(res.get("req_id", -1)) == 1, str(res))
			_step = 1
		1:
			if _hold_acks_a < 1:
				return
			var ack := _last_a_hold_ack
			_check("ack hold ok + discount 10", bool(ack.get("ok", false))
				and int(ack.get("discount_percent", -1)) == 10
				and String(ack.get("stall_id", "")) == "sap-cho-dau-moi"
				and int(ack.get("start_day", -1)) == 3 and int(ack.get("until_day", -1)) == 10, str(ack))
			var h := _hold_of("player-a")
			_check("server ghi hold A: sap-cho-dau-moi 3->10",
				String(h.get("stall_id", "")) == "sap-cho-dau-moi"
				and int(h.get("start_day", -1)) == 3 and int(h.get("until_day", -1)) == 10, str(h))
			_check("server day = 3 (vong 81: ngay do server lam chu)", _server.server_day() == 3)
			_check("server data() holds_count 1", int(_server.data().get("holds_count", -1)) == 1)
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (2) A mua ao-dai khai giam 10% khi dang giu sap: server ap dung
# 10% (1,8 trieu), ack ghi ro applied/claimed.
func _phase2(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _ca.send_ws_shop_buy("ao-dai", 10, 3)
			_check("A mua ao-dai giam 10% -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _shop_acks_a < 1:
				return
			var ack := _last_a_shop_ack
			_check("ack ok ao-dai gia si 1,8 trieu", bool(ack.get("ok", false)) and int(ack.get("price_paid", -1)) == 1800000, str(ack))
			_check("ack discount_applied 10 + claimed 10",
				int(ack.get("discount_applied", -1)) == 10 and int(ack.get("discount_claimed", -1)) == 10, str(ack))
			_check("ledger A 5 trieu -> 3,2 trieu", _ledger_money("player-a") == 3200000)
			_check("vi A ap theo ack (3,2 trieu)", _eco_a.money == 3200000)
			_check("shop_log ghi discount_applied 10",
				int((_server.shop_log[_server.shop_log.size() - 1] as Dictionary).get("discount_applied", -1)) == 10)
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (3) A khai giam 50% khi dang giu sap: server kep ve 10%
# (van 1,8 trieu), khong tin so khai.
func _phase3(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _ca.send_ws_shop_buy("ao-dai", 50, 3)
			_check("A mua ao-dai khai 50% -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _shop_acks_a < 2:
				return
			var ack := _last_a_shop_ack
			_check("ack ok ao-dai van gia si 1,8 trieu (kep 10%)",
				bool(ack.get("ok", false)) and int(ack.get("price_paid", -1)) == 1800000, str(ack))
			_check("ack discount_applied 10 + claimed 50",
				int(ack.get("discount_applied", -1)) == 10 and int(ack.get("discount_claimed", -1)) == 50, str(ack))
			_check("ledger A 3,2 trieu -> 1,4 trieu", _ledger_money("player-a") == 1400000)
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (4) B khong giu sap ma khai giam 10%: server ap 0% (gia day
# 2 trieu), ack ghi ro bi sua.
func _phase4(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _cb.send_ws_shop_buy("ao-dai", 10, 3)
			_check("B mua ao-dai khai 10% (khong giu sap) -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _shop_acks_b < 1:
				return
			var ack := _last_b_shop_ack
			_check("ack ok ao-dai gia day 2 trieu", bool(ack.get("ok", false)) and int(ack.get("price_paid", -1)) == 2000000, str(ack))
			_check("ack discount_applied 0 + claimed 10",
				int(ack.get("discount_applied", -1)) == 0 and int(ack.get("discount_claimed", -1)) == 10, str(ack))
			_check("ledger B 5 trieu -> 3 trieu", _ledger_money("player-b") == 3000000)
			_check("server van chi co hold cua A", _server.holds.size() == 1 and _hold_of("player-a").has("stall_id"))
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (5) Phong-tro khong bao gio giam du dang giu sap: nap lai vi A
# 5 trieu (sync tay) roi mua phong-tro khai 10% -> van 2 trieu.
func _phase5(now: int) -> void:
	match _step:
		0:
			_eco_a.money = 5000000
			_ledger_acks_target = _ledger_acks_a + 1
			var res: Dictionary = _ca.send_ws_ledger_sync()
			_check("A sync lai vi 5 trieu", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ledger_acks_a < _ledger_acks_target:
				return
			_check("ledger A ve 5 trieu sau sync", _ledger_money("player-a") == 5000000)
			var res2: Dictionary = _ca.send_ws_shop_buy("phong-tro", 10, 3)
			_check("A mua phong-tro khai 10% -> gui ok", bool(res2.get("ok", false)), str(res2))
			_step = 2
		2:
			if _shop_acks_a < 3:
				return
			var ack := _last_a_shop_ack
			_check("ack ok phong-tro van gia day 2 trieu (thue khong giam)",
				bool(ack.get("ok", false)) and int(ack.get("price_paid", -1)) == 2000000, str(ack))
			_check("ack discount_applied 0 (phong-tro)", int(ack.get("discount_applied", -1)) == 0, str(ack))
			_check("ledger A 5 trieu -> 3 trieu", _ledger_money("player-a") == 3000000)
			_phase = 6
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (6) Tu choi dong bo sai luat: giu sap khac khi dang giu,
# giu qua 7 ngay, giu tu tuong lai, giu da het han, goi tho
# khong req_id; dong bo lai dung sap thi ok (luy thua); client
# tu chan truoc khi gui.
func _phase6(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _ca.send_ws_stall_hold_sync("sap-cho-dem", 3, 10, 3)
			_check("A dong bo sap khac khi dang giu -> gui ok (server moi tra loi)", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _hold_acks_a < 2:
				return
			var ack := _last_a_hold_ack
			_check("ack dang-giu-sap-khac + giu dung sap cu",
				not bool(ack.get("ok", true)) and String(ack.get("reason", "")) == "dang-giu-sap-khac"
				and String(ack.get("holding_stall_id", "")) == "sap-cho-dau-moi", str(ack))
			_check("server van giu hold cu cua A", String(_hold_of("player-a").get("stall_id", "")) == "sap-cho-dau-moi")
			var res2: Dictionary = _ca.send_ws_stall_hold_sync("sap-cho-dau-moi", 3, 10, 3)
			_check("A dong bo lai dung sap -> gui ok", bool(res2.get("ok", false)), str(res2))
			_step = 2
		2:
			if _hold_acks_a < 3:
				return
			_check("ack dong bo lai dung sap ok",
				bool(_last_a_hold_ack.get("ok", false)) and int(_last_a_hold_ack.get("discount_percent", -1)) == 10, str(_last_a_hold_ack))
			# Client tu chan giu 8 ngay truoc khi gui (khong tang
			# req_id, khong co ack) — muon server cung tu choi thi
			# gui tho, chen pending gia nhu vong 77.
			var req_before := _ca.ws_hold_req_id
			_check("client chan giu 8 ngay -> ngay-giu-sap-sai",
				String(_ca.send_ws_stall_hold_sync("sap-cho-dau-moi", 3, 11, 3).get("reason", "")) == "ngay-giu-sap-sai")
			_check("req_id khong tang khi client chan giu 8 ngay", _ca.ws_hold_req_id == req_before)
			_check("khong co ack moi khi client chan", _hold_acks_a == 3)
			_ca._ws_hold_pending[778] = {"stall_id": "sap-cho-dau-moi", "start_day": 3, "until_day": 11}
			_check("gui tho hold sync giu 8 ngay",
				_send_raw(_ca, {"type": "stall_hold_sync", "stall_id": "sap-cho-dau-moi",
					"start_day": 3, "until_day": 11, "game_day": 3, "req_id": 778}))
			_step = 3
		3:
			if _hold_acks_a < 4:
				return
			_check("ack ngay-giu-sap-sai (giu 8 ngay, req_id 778)",
				not bool(_last_a_hold_ack.get("ok", true)) and String(_last_a_hold_ack.get("reason", "")) == "ngay-giu-sap-sai"
				and int(_last_a_hold_ack.get("req_id", -1)) == 778, str(_last_a_hold_ack))
			var res: Dictionary = _ca.send_ws_stall_hold_sync("sap-cho-dau-moi", 5, 12, 3)
			_check("A dong bo giu tu tuong lai -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 4
		4:
			if _hold_acks_a < 5:
				return
			_check("ack ngay-giu-sap-sai (start 5 > ngay 3)",
				not bool(_last_a_hold_ack.get("ok", true)) and String(_last_a_hold_ack.get("reason", "")) == "ngay-giu-sap-sai", str(_last_a_hold_ack))
			var res: Dictionary = _ca.send_ws_stall_hold_sync("sap-cho-dau-moi", 1, 2, 3)
			_check("A dong bo hold da het han -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 5
		5:
			if _hold_acks_a < 6:
				return
			_check("ack het-han-giu-sap (until 2 <= ngay 3)",
				not bool(_last_a_hold_ack.get("ok", true)) and String(_last_a_hold_ack.get("reason", "")) == "het-han-giu-sap", str(_last_a_hold_ack))
			_dropped_before = _server.dropped_packets
			_check("gui tho hold sync khong req_id",
				_send_raw(_ca, {"type": "stall_hold_sync", "stall_id": "sap-cho-dau-moi",
					"start_day": 3, "until_day": 10, "game_day": 3}))
			_step = 6
		6:
			# Sang frame sau server moi poll xong goi tho (poll o
			# dau _on_frame) — kiem tra o day moi chac.
			_check("server dem dropped_packets tang (khong ack)",
				_server.dropped_packets == _dropped_before + 1)
			_check("khong co ack moi cho goi tho", _hold_acks_a == 6)
			# Client tu chan truoc khi gui (khong tang req_id).
			var req_before := _ca.ws_hold_req_id
			_check("client chan stall rong -> thieu-sap-id",
				String(_ca.send_ws_stall_hold_sync("", 3, 10, 3).get("reason", "")) == "thieu-sap-id")
			_check("client chan until <= start -> ngay-giu-sap-sai",
				String(_ca.send_ws_stall_hold_sync("sap-x", 5, 5, 3).get("reason", "")) == "ngay-giu-sap-sai")
			_check("client chan giu 8 ngay -> ngay-giu-sap-sai",
				String(_ca.send_ws_stall_hold_sync("sap-x", 3, 11, 3).get("reason", "")) == "ngay-giu-sap-sai")
			_check("req_id khong tang khi client chan", _ca.ws_hold_req_id == req_before)
			_phase = 7
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (7) Het han theo ngay: mua o ngay 10 (until = 10) thi het giam;
# ngay server chi tang — gui ngay 3 sau do van het giam.
func _phase7(now: int) -> void:
	match _step:
		0:
			_eco_a.money = 5000000
			_ledger_acks_target = _ledger_acks_a + 1
			var res: Dictionary = _ca.send_ws_ledger_sync()
			_check("A sync lai vi 5 trieu (truoc khi het han)", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ledger_acks_a < _ledger_acks_target:
				return
			_check("ledger A ve 5 trieu sau sync", _ledger_money("player-a") == 5000000)
			# Vong 81: ngay het han gio do SERVER quyet — client bao
			# ngay 10 khong con tua duoc ngay server nua; phai doi
			# server sang ngay 10 (debug) + client day_sync de biet.
			_server.debug_set_server_day(10)
			var res_sync: Dictionary = _ca.send_ws_day_sync()
			_check("A day_sync sang ngay 10 -> gui ok", bool(res_sync.get("ok", false)), str(res_sync))
			_step = 2
		2:
			if _ca.ws_server_day != 10:
				return
			_check("A biet ngay server 10", _ca.ws_server_day == 10)
			var res2: Dictionary = _ca.send_ws_shop_buy("ao-dai", 10, 10)
			_check("A mua ao-dai ngay 10 (until 10) -> gui ok", bool(res2.get("ok", false)), str(res2))
			_step = 3
		3:
			if _shop_acks_a < 4:
				return
			var ack := _last_a_shop_ack
			_check("ack ok ao-dai gia day 2 trieu (het han ngay 10)",
				bool(ack.get("ok", false)) and int(ack.get("price_paid", -1)) == 2000000, str(ack))
			_check("ack discount_applied 0 (het han)", int(ack.get("discount_applied", -1)) == 0, str(ack))
			_check("ledger A 5 trieu -> 3 trieu", _ledger_money("player-a") == 3000000)
			_check("server xoa hold het han cua A", _hold_of("player-a").is_empty())
			_check("server day = 10 (vong 81: ngay do server lam chu)", _server.server_day() == 10)
			# Client co gui ngay 3 (tua nguoc) thi client cung gui
			# ngay server 10 (ws_server_day thang) — server khong lui.
			var res3: Dictionary = _ca.send_ws_shop_buy("ao-dai", 10, 3)
			_check("A mua ao-dai gui ngay 3 (tua nguoc) -> gui ok", bool(res3.get("ok", false)), str(res3))
			_step = 4
		4:
			if _shop_acks_a < 5:
				return
			var ack2 := _last_a_shop_ack
			_check("ack ok ao-dai van gia day (ngay server khong lui)",
				bool(ack2.get("ok", false)) and int(ack2.get("price_paid", -1)) == 2000000, str(ack2))
			_check("ack discount_applied 0 (ngay 10)", int(ack2.get("discount_applied", -1)) == 0, str(ack2))
			_check("ledger A 3 trieu -> 1 trieu", _ledger_money("player-a") == 1000000)
			_check("server day van 10", _server.server_day() == 10)
			_phase = 8
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (8) Phi dau gia theo hold (white-box _settle_auction truc tiep
# tren server — khong cho het gio phien 30s): nguoi ban dang giu
# sap thi phi 4% (nhan 96%), khong giu thi 5% (nhan 95%), ca khi
# nguoi thang chua tung dong bo.
func _phase8(now: int) -> void:
	match _step:
		0:
			# Vong 81: B phai day_sync de biet ngay server 10 truoc
			# khi dong bo hold (gui ngay cu 3 se bi tu choi); hold
			# moi 10->17 moi con han o ngay 10.
			var rs: Dictionary = _cb.send_ws_day_sync()
			_check("B day_sync sang ngay 10 -> gui ok", bool(rs.get("ok", false)), str(rs))
			_step = 1
		1:
			if _cb.ws_server_day != 10:
				return
			var res: Dictionary = _cb.send_ws_stall_hold_sync("sap-cho-dem", 10, 17, -1)
			_check("B dong bo hold sap-cho-dem 10->17 -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _hold_acks_b < 1:
				return
			_check("ack hold B ok + discount 10", bool(_last_b_hold_ack.get("ok", false))
				and int(_last_b_hold_ack.get("discount_percent", -1)) == 10, str(_last_b_hold_ack))
			_server.ledger["player-a"] = {"money": 5000000, "items": {}, "reserved": 1000000, "owned": {}}
			_server.ledger["player-b"] = {"money": 1000000, "items": {"com-tam": 1}, "reserved": 0, "owned": {}}
			var settled: Dictionary = _server._settle_auction(
				{"seller_player_id": "player-b", "item_id": "com-tam"}, 1000000, "player-a")
			_check("quyet toan co hold: nguoi thang tra du 1 trieu",
				int(settled.get("winner_paid", -1)) == 1000000, str(settled))
			_check("quyet toan co hold: nguoi ban nhan 960k (phi 4%)",
				int(settled.get("seller_received", -1)) == 960000, str(settled))
			_check("quyet toan co hold: fee 40k + chuyen mon",
				int(settled.get("fee_vnd", -1)) == 40000 and bool(settled.get("item_transferred", false)), str(settled))
			_check("ledger A: 4 trieu + com-tam 1",
				_ledger_money("player-a") == 4000000
				and int((_ledger_of("player-a").get("items", {}) as Dictionary).get("com-tam", -1)) == 1)
			_check("ledger B: 1,96 trieu + het com-tam",
				_ledger_money("player-b") == 1960000
				and int((_ledger_of("player-b").get("items", {}) as Dictionary).get("com-tam", -1)) == 0)
			_server.holds.erase("player-b")
			_server.ledger["player-a"] = {"money": 5000000, "items": {}, "reserved": 1000000, "owned": {}}
			_server.ledger["player-b"] = {"money": 1000000, "items": {"com-tam": 1}, "reserved": 0, "owned": {}}
			var settled2: Dictionary = _server._settle_auction(
				{"seller_player_id": "player-b", "item_id": "com-tam"}, 1000000, "player-a")
			_check("quyet toan khong hold: nguoi ban nhan 950k (phi 5%)",
				int(settled2.get("seller_received", -1)) == 950000, str(settled2))
			_check("quyet toan khong hold: fee 50k",
				int(settled2.get("fee_vnd", -1)) == 50000, str(settled2))
			_step = 3
		3:
			var res: Dictionary = _cb.send_ws_stall_hold_sync("sap-cho-dem", 10, 17, -1)
			_check("B dong bo lai hold -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 4
		4:
			if _hold_acks_b < 2:
				return
			_check("ack hold B lan 2 ok", bool(_last_b_hold_ack.get("ok", false)), str(_last_b_hold_ack))
			_server.ledger["player-b"] = {"money": 1950000, "items": {"com-tam": 1}, "reserved": 0, "owned": {}}
			var settled3: Dictionary = _server._settle_auction(
				{"seller_player_id": "player-b", "item_id": "com-tam"}, 1000000, "player-z")
			_check("quyet toan nguoi thang chua sync + ban giu sap: nhan 960k",
				int(settled3.get("winner_paid", -1)) == 1000000
				and int(settled3.get("seller_received", -1)) == 960000
				and int(settled3.get("fee_vnd", -1)) == 40000
				and bool(settled3.get("item_transferred", false)), str(settled3))
			_check("ledger B khong doi khi nguoi thang chua sync (hanh vi cu v71)",
				_ledger_money("player-b") == 1950000)
			_phase = 9
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (9) Main thang tran tranh sap -> tu dong bo hold len server;
# (re)connect gui lai hold (white-box goi truc tiep handler).
func _phase9(now: int) -> void:
	match _step:
		0:
			# Vong 81: Main phai day_sync de biet ngay server 10
			# truoc khi dong bo hold; hold moi 10->17.
			var rs: Dictionary = _main.online.send_ws_day_sync()
			_check("Main day_sync sang ngay 10 -> gui ok", bool(rs.get("ok", false)), str(rs))
			_step = 1
		1:
			if _main.online.ws_server_day != 10:
				return
			_main.day = 10
			_main.online.ws_game_day = 10
			var mb := PxbMarketBattle.new()
			_mbs.append(mb)
			mb.from_data({"holds": {"sap-cho-dau-moi": {
				"stallId": "sap-cho-dau-moi", "teamId": "doi-ban", "teamName": "Đội Bạn",
				"startGameDay": 10, "untilGameDay": 17}}, "history": []})
			_main.battle_mb = mb
			_main._battle_saved = false
			var bs := BattleScene.new()
			bs.battle = {"result": {"rewards": {"teamA": {"famePerFighter": 50}}},
				"hold": {"stallId": "sap-cho-dau-moi", "teamId": "doi-ban",
					"teamName": "Đội Bạn", "startGameDay": 10, "untilGameDay": 17}}
			_main.battle_scene = bs
			_main._on_battle_finished("A")
			_check("Main battle_state co hold sau khi thang tran",
				String(((_main.battle_state.get("holds", {}) as Dictionary).get("sap-cho-dau-moi", {}) as Dictionary).get("stallId", "")) == "sap-cho-dau-moi")
			_check("Main fame +50 sau tran thang", _main.fame == 50)
			_check("Main toast bao giu sap den ngay 17",
				String(_main._toast.text).contains("Giữ sạp sap-cho-dau-moi đến ngày 17"))
			_step = 2
		2:
			if _hold_acks_main < 1:
				return
			var ack := _last_main_hold_ack
			_check("Main dong bo hold len server: ack ok + discount 10",
				bool(ack.get("ok", false)) and int(ack.get("discount_percent", -1)) == 10, str(ack))
			_check("server ghi hold Main: sap-cho-dau-moi 10->17",
				String(_hold_of("player-main").get("stall_id", "")) == "sap-cho-dau-moi"
				and int(_hold_of("player-main").get("until_day", -1)) == 17)
			_main._on_ws_status_changed(true)
			_step = 3
		3:
			if _hold_acks_main < 2:
				return
			_check("Main (re)connect gui lai hold: ack ok",
				bool(_last_main_hold_ack.get("ok", false)), str(_last_main_hold_ack))
			_check("server van giu hold Main sau gui lai",
				String(_hold_of("player-main").get("stall_id", "")) == "sap-cho-dau-moi")
			_phase = 10
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (10) reset_state xoa bien hold + dem req_id; xong.
func _phase10(now: int) -> void:
	match _step:
		0:
			_ca.reset_state()
			_check("reset_state A: hold pending rong", _ca._ws_hold_pending.is_empty())
			_check("reset_state A: hold req_id ve 0", _ca.ws_hold_req_id == 0)
			_check("reset_state A: last hold ack rong", _ca.ws_last_hold_ack.is_empty())
			_main.online.reset_state()
			_check("reset_state Main: hold pending rong", _main.online._ws_hold_pending.is_empty())
			_check("reset_state Main: hold req_id ve 0", _main.online.ws_hold_req_id == 0)
			_check("server data() holds_count 2 (B + Main)",
				int(_server.data().get("holds_count", -1)) == 2)
			_finish()
