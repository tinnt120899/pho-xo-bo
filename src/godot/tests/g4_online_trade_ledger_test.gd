extends SceneTree
## G4 ONLINE TRADE LEDGER selftest — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_online_trade_ledger_test.gd
## Kiem tra: so cai server cho trade (G4 buoc 13, vong 73) —
## PxbServer giu ledger {money, items, reserved} qua ledger_sync +
## validate du tien/moi khi gui de nghi + quyet toan nguyen tu khi
## chap nhan (_settle_trade: du thi chuyen ca 2 chieu trong ledger,
## thieu TIEN thi HUY giao dich, khong ben nao mat gi; thieu MON thi
## server GIU mon trong ledger (kep mon, vong 76) nen giao dich van chot
## du, ben thieu mon o local ap tung phan); PxbOnline dong
## bo vi + tui truoc khi gui/chap nhan (send_ws_ledger_sync) + ap
## dung so server da quyet toan trong khoi "ledger" cua
## trade_completed (apply_trade_completed). Socket la that (khong
## stub), server la PxbServer that qua loopback 127.0.0.1, 3 client
## (A + B da dong bo, C CHUA dong bo — khong noi tui/vi — de kiem
## duong cu). Kiem tra: chan gui de nghi vuot kha nang o server
## (khong-du-tien-cho / khong-du-do-cho, goi tho qua mat chan
## client); quyet toan thanh cong — tien/mon 2 ben + ledger server
## khop nhau; race tien (A tieu mat tien sau khi gui) -> HUY, ly
## do thieu-tien-nguoi-gui, khong ben nao doi; race mon (B dung
## mat mon cho sau khi gui) -> server GIU mon trong ledger (kep
## mon, vong 76), giao dich van chot du, B ap tung phan o local; ben
## chua dong bo (C) thi duong cu — ben da dong bo van quyet toan
## dung, ben kia tu ap; ap trung trade_id thi bo lan 2; data()/
## from_data() giu khoi ledger, khoi ledger ban thi bo khoi, giu
## giao dich; reset_state xoa log + moc sync.
## In "G4 ONLINE TRADE LEDGER TEST: n/n PASS".

const TEST_PORT := 18773
const PHASE_TIMEOUT_MS := 8000
const GLOBAL_TIMEOUT_MS := 150000

var _pass := 0
var _fail := 0
var _server: PxbServer = null
var _ca: PxbOnline = null
var _cb: PxbOnline = null
var _cc: PxbOnline = null
var _inv_a: PxbInventory = null
var _inv_b: PxbInventory = null
var _inv_c: PxbInventory = null
var _eco_a: PxbEconomy = null
var _eco_b: PxbEconomy = null
var _eco_c: PxbEconomy = null
var _phase := 0
var _step := 0
var _phase_deadline_ms := 0
var _wait_until_ms := 0
var _started_ms := 0
var _finished := false
var _trade1_id := ""
var _trade2_id := ""
var _trade3_id := ""
var _trade4_id := ""
var _mark_dropped := 0


func _check(test_name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", test_name)
	else:
		_fail += 1
		print("  FAIL ", test_name, " ", detail)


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


func _ledger_items(player_id: String) -> Dictionary:
	var e := _ledger_of(player_id)
	var items: Variant = e.get("items", {})
	if items is Dictionary:
		return items
	return {}


func _find_completed(list: Array, tid: String) -> Dictionary:
	for item in list:
		if item is Dictionary and String(item.get("trade_id", "")) == tid:
			return item
	return {}


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	# Unit: hang so so cai + gioi han trade (da chot).
	_check("server: LEDGER_MAX_ITEMS 512", PxbServer.LEDGER_MAX_ITEMS == 512)
	_check("server: LEDGER_MAX_PLAYERS 256", PxbServer.LEDGER_MAX_PLAYERS == 256)
	_check("client: debounce sync 500ms", PxbOnline.WS_LEDGER_SYNC_DEBOUNCE_MS == 500)
	_check("client: tien trade toi da 100 ti", PxbOnline.WS_MAX_TRADE_MONEY_VND == 100000000000)
	_server = PxbServer.new()
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18773", bool(r.get("ok", false)), str(r))
	_ca = PxbOnline.new()
	root.add_child(_ca)
	_cb = PxbOnline.new()
	root.add_child(_cb)
	_cc = PxbOnline.new()
	root.add_child(_cc)
	_inv_a = PxbInventory.new()
	_inv_b = PxbInventory.new()
	_inv_c = PxbInventory.new()
	_eco_a = PxbEconomy.new()
	_eco_b = PxbEconomy.new()
	_eco_c = PxbEconomy.new()
	_ca.trade_inventory = _inv_a
	_ca.trade_economy = _eco_a
	_cb.trade_inventory = _inv_b
	_cb.trade_economy = _eco_b
	# C KHONG noi tui/vi -> khong bao gio dong bo ledger (duong cu).
	# A: com-tam x2 + 5 trieu; B: ca-phe x1 + 2 trieu; C: sach x1 + 3 trieu.
	_inv_a.add("com-tam", 2)
	_eco_a.money = 5000000
	_inv_b.add("ca-phe", 1)
	_eco_b.money = 2000000
	_inv_c.add("sach", 1)
	_eco_c.money = 3000000
	_check("A co 2 com-tam luc dau", _inv_a.count("com-tam") == 2)
	_check("B co 1 ca-phe luc dau", _inv_b.count("ca-phe") == 1)
	_check("C co 1 sach luc dau", _inv_c.count("sach") == 1)
	var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-a", "An", "mat-khau-test")
	_check("client A connect_ws tao socket", bool(ra.get("ok", false)), str(ra))
	var rb: Dictionary = _cb.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-b", "Bình", "mat-khau-test")
	_check("client B connect_ws tao socket", bool(rb.get("ok", false)), str(rb))
	var rc: Dictionary = _cc.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-c", "Chi", "mat-khau-test")
	_check("client C connect_ws tao socket", bool(rc.get("ok", false)), str(rc))
	_phase = 0
	_phase_deadline_ms = _started_ms + PHASE_TIMEOUT_MS


func _process(_delta: float) -> bool:
	if _finished:
		return true
	_server.poll()
	_ca.poll_ws()
	_cb.poll_ws()
	_cc.poll_ws()
	var now := Time.get_ticks_msec()
	if now > _started_ms + GLOBAL_TIMEOUT_MS:
		_check("global timeout 150s (khong treo)", false,
			"phase=%d step=%d" % [_phase, _step])
		_finish()
		return true
	if now > _phase_deadline_ms:
		_check("phase %d xong truoc deadline" % _phase, false,
			"step=%d" % _step)
		_finish()
		return true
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
			_finish()
	return false


func _phase0(now: int) -> void:
	match _step:
		0:
			if not (_ca.is_ws_connected() and _cb.is_ws_connected() and _cc.is_ws_connected()):
				return
			_check("3 client deu da hello + welcome", _ca.ws_players.size() == 3 and _cb.ws_players.size() == 3 and _cc.ws_players.size() == 3)
			_step = 1
		1:
			# Cho auto-sync len server (welcome + _process) — chi
			# A + B dong bo; C khong noi tui/vi nen khong co entry.
			if _server.ledger.size() < 2:
				return
			_check("server ledger co 2 nguoi choi (A + B)", _server.ledger.size() == 2)
			_check("ledger A: 5 trieu + com-tam 2", _ledger_money("player-a") == 5000000 and int(_ledger_items("player-a").get("com-tam", -1)) == 2)
			_check("ledger B: 2 trieu + ca-phe 1", _ledger_money("player-b") == 2000000 and int(_ledger_items("player-b").get("ca-phe", -1)) == 1)
			_check("C chua dong bo nen khong co ledger", _ledger_of("player-c").is_empty())
			_phase = 1
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	match _step:
		0:
			# Server chan gui de nghi vuot kha nang (goi tho, qua
			# mat chan client): A cho 6 trieu trong khi ledger
			# chi co 5 trieu.
			_mark_dropped = int(_server.dropped_packets)
			_ca.ws_last_trade_error = ""
			_check("gui goi tho: A cho 6 trieu", _send_raw(_ca, {"type": "trade_offer", "to_player_id": "player-b", "give_item_id": "", "give_money": 6000000, "want_item_id": "ca-phe", "want_money": 0}))
			_step = 1
			_wait_until_ms = now + 1500
		1:
			if _ca.ws_last_trade_error.is_empty() and now < _wait_until_ms:
				return
			_check("server chan gui de nghi vuot tien ledger", _ca.ws_last_trade_error == "khong-du-tien-cho", _ca.ws_last_trade_error)
			_check("goi bi chan dem dropped +1", int(_server.dropped_packets) == _mark_dropped + 1)
			_check("khong co de nghi nao duoc tao", _server.trades.is_empty() and _cb.ws_trade_offers.is_empty())
			_mark_dropped = int(_server.dropped_packets)
			_ca.ws_last_trade_error = ""
			_check("gui goi tho: A cho ao-mua (khong co)", _send_raw(_ca, {"type": "trade_offer", "to_player_id": "player-b", "give_item_id": "ao-mua", "give_money": 0, "want_item_id": "ca-phe", "want_money": 0}))
			_step = 2
			_wait_until_ms = now + 1500
		2:
			if _ca.ws_last_trade_error.is_empty() and now < _wait_until_ms:
				return
			_check("server chan gui de nghi thieu mon ledger", _ca.ws_last_trade_error == "khong-du-do-cho", _ca.ws_last_trade_error)
			_check("goi bi chan dem dropped +1", int(_server.dropped_packets) == _mark_dropped + 1)
			_check("van khong co de nghi nao", _server.trades.is_empty() and _cb.ws_trade_offers.is_empty())
			# De nghi hop le: A cho com-tam + 1 trieu, muon ca-phe + 500k.
			var res: Dictionary = _ca.send_ws_trade_offer("player-b", "com-tam", 1000000, "ca-phe", 500000)
			_check("A gui de nghi hop le ok", bool(res.get("ok", false)), str(res))
			_step = 3
		3:
			if _cb.ws_trade_offers.is_empty() or _ca.ws_my_offers.is_empty():
				return
			_trade1_id = String((_cb.ws_trade_offers[0] as Dictionary).get("trade_id", ""))
			_check("de nghi 1 co trade_id", not _trade1_id.is_empty())
			_check("server giu 1 de nghi cho", _server.trades.size() == 1)
			_check("A thay de nghi minh da gui", _ca.ws_my_offers.size() == 1)
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	match _step:
		0:
			# B chap nhan de nghi 1 — server quyet toan tu ledger.
			var res: Dictionary = _cb.send_ws_trade_accept(_trade1_id)
			_check("B chap nhan de nghi 1 ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_trades_completed.is_empty() or _cb.ws_trades_completed.is_empty():
				return
			var done_a := _find_completed(_ca.ws_trades_completed, _trade1_id)
			var done_b := _find_completed(_cb.ws_trades_completed, _trade1_id)
			_check("A + B deu nhan trade_completed 1", not done_a.is_empty() and not done_b.is_empty())
			var led: Dictionary = done_a.get("ledger", {})
			_check("trade 1 kem khoi ledger", not led.is_empty())
			_check("trade 1: khong voided", not bool(led.get("voided", true)))
			_check("trade 1: A tra 1 trieu", int(led.get("sender_paid", -1)) == 1000000)
			_check("trade 1: B tra 500k", int(led.get("receiver_paid", -1)) == 500000)
			_check("trade 1: chuyen mon ca 2 chieu", bool(led.get("sender_item_transferred", false)) and bool(led.get("receiver_item_transferred", false)))
			_check("trade 1: khong thieu tien/mon", int(led.get("sender_money_short", -1)) == 0 and int(led.get("receiver_money_short", -1)) == 0 and not bool(led.get("sender_missing_item", true)) and not bool(led.get("receiver_missing_item", true)))
			var apply_a: Dictionary = done_a.get("apply", {})
			var apply_b: Dictionary = done_b.get("apply", {})
			_check("A ap trade 1 thanh cong, vai sender", bool(apply_a.get("applied", false)) and String(apply_a.get("role", "")) == "sender")
			_check("A ap trade 1: cho 1 trieu, nhan 500k", int(apply_a.get("money_given", -1)) == 1000000 and int(apply_a.get("money_received", -1)) == 500000)
			_check("A ap trade 1 dung khoi ledger", bool(apply_a.get("ledger", false)) and not bool(apply_a.get("voided", true)))
			_check("B ap trade 1 thanh cong, vai receiver", bool(apply_b.get("applied", false)) and String(apply_b.get("role", "")) == "receiver")
			_check("B ap trade 1: cho 500k, nhan 1 trieu", int(apply_b.get("money_given", -1)) == 500000 and int(apply_b.get("money_received", -1)) == 1000000)
			_check("A con 1 com-tam + 1 ca-phe, 4,5 trieu", _inv_a.count("com-tam") == 1 and _inv_a.count("ca-phe") == 1 and _eco_a.money == 4500000)
			_check("B het ca-phe + 1 com-tam, 2,5 trieu", _inv_b.count("ca-phe") == 0 and _inv_b.count("com-tam") == 1 and _eco_b.money == 2500000)
			_check("server ledger A: 4,5 trieu + com-tam 1 + ca-phe 1", _ledger_money("player-a") == 4500000 and int(_ledger_items("player-a").get("com-tam", -1)) == 1 and int(_ledger_items("player-a").get("ca-phe", -1)) == 1)
			_check("server ledger B: 2,5 trieu + com-tam 1, het ca-phe", _ledger_money("player-b") == 2500000 and int(_ledger_items("player-b").get("com-tam", -1)) == 1 and int(_ledger_items("player-b").get("ca-phe", -1)) == 0)
			_check("server dem 1 giao dich da chot", int(_server.data().get("trade_completed_count", -1)) == 1)
			_check("de nghi 1 da roi khoi danh sach cho", _server.trades.is_empty() and _cb.ws_trade_offers.is_empty() and _ca.ws_my_offers.is_empty())
			# Ap trung trade_id thi bo lan 2 (goi truc tiep).
			var dup: Dictionary = _ca.apply_trade_completed(done_a)
			_check("ap trung trade 1 thi bo lan 2", not bool(dup.get("applied", true)) and bool(dup.get("duplicate", false)))
			_check("ap trung khong doi vi/tui A", _eco_a.money == 4500000 and _inv_a.count("com-tam") == 1)
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase3(now: int) -> void:
	match _step:
		0:
			# RACE TIEN: A gui de nghi cho ca-phe + 4 trieu, muon
			# com-tam — luc gui A du kha nang (4,5 trieu), sau do
			# A tieu mat chi con 500k roi moi chap nhan.
			var res: Dictionary = _ca.send_ws_trade_offer("player-b", "ca-phe", 4000000, "com-tam", 0)
			_check("A gui de nghi 2 (ca-phe + 4 trieu) ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _cb.ws_trade_offers.is_empty():
				return
			_trade2_id = String((_cb.ws_trade_offers[0] as Dictionary).get("trade_id", ""))
			_check("de nghi 2 co trade_id", not _trade2_id.is_empty())
			_eco_a.money = 500000
			_step = 2
		2:
			if _ledger_money("player-a") != 500000:
				return
			_check("server nhan sync moi: A con 500k", _ledger_money("player-a") == 500000)
			var res: Dictionary = _cb.send_ws_trade_accept(_trade2_id)
			_check("B chap nhan de nghi 2 ok (gui duoc)", bool(res.get("ok", false)), str(res))
			_step = 3
		3:
			if _ca.ws_trades_completed.size() < 2 or _cb.ws_trades_completed.size() < 2:
				return
			var done_a := _find_completed(_ca.ws_trades_completed, _trade2_id)
			var done_b := _find_completed(_cb.ws_trades_completed, _trade2_id)
			_check("A + B deu nhan trade_completed 2", not done_a.is_empty() and not done_b.is_empty())
			var led: Dictionary = done_a.get("ledger", {})
			_check("trade 2 kem khoi ledger", not led.is_empty())
			_check("trade 2: HUY — voided true", bool(led.get("voided", false)))
			_check("trade 2: ly do thieu-tien-nguoi-gui", String(led.get("reason", "")) == "thieu-tien-nguoi-gui")
			_check("trade 2: khong ai tra gi", int(led.get("sender_paid", -1)) == 0 and int(led.get("receiver_paid", -1)) == 0)
			_check("trade 2: thieu 3,5 trieu, ghi short", int(led.get("sender_money_short", -1)) == 3500000)
			_check("trade 2: khong chuyen mon", not bool(led.get("sender_item_transferred", true)) and not bool(led.get("receiver_item_transferred", true)))
			var apply_a: Dictionary = done_a.get("apply", {})
			var apply_b: Dictionary = done_b.get("apply", {})
			_check("A ap trade 2: huy, ly do thieu-tien-nguoi-gui", not bool(apply_a.get("applied", true)) and String(apply_a.get("reason", "")) == "thieu-tien-nguoi-gui" and bool(apply_a.get("voided", false)))
			_check("A ap trade 2: thieu 3,5 trieu", int(apply_a.get("short_money", -1)) == 3500000)
			_check("B ap trade 2: huy, cung ly do", not bool(apply_b.get("applied", true)) and String(apply_b.get("reason", "")) == "thieu-tien-nguoi-gui" and bool(apply_b.get("voided", false)))
			_check("A khong doi sau khi huy (ca-phe 1, 500k)", _inv_a.count("ca-phe") == 1 and _eco_a.money == 500000)
			_check("B khong doi sau khi huy (com-tam 1, 2,5 trieu)", _inv_b.count("com-tam") == 1 and _eco_b.money == 2500000)
			_check("server ledger A khong doi (500k + ca-phe 1)", _ledger_money("player-a") == 500000 and int(_ledger_items("player-a").get("ca-phe", -1)) == 1)
			_check("server ledger B khong doi (2,5 trieu + com-tam 1)", _ledger_money("player-b") == 2500000 and int(_ledger_items("player-b").get("com-tam", -1)) == 1)
			_check("server dem 2 giao dich da chot (ke ca huy)", int(_server.data().get("trade_completed_count", -1)) == 2)
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase4(now: int) -> void:
	match _step:
		0:
			# RACE MON: B gui de nghi cho com-tam, muon ca-phe —
			# luc gui B co com-tam, sau do B dung mat mon roi moi
			# chap nhan.
			var res: Dictionary = _cb.send_ws_trade_offer("player-a", "com-tam", 0, "ca-phe", 0)
			_check("B gui de nghi 3 (com-tam doi ca-phe) ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_trade_offers.is_empty():
				return
			_trade3_id = String((_ca.ws_trade_offers[0] as Dictionary).get("trade_id", ""))
			_check("de nghi 3 co trade_id", not _trade3_id.is_empty())
			_check("B dung mat com-tam truoc khi chot", _inv_b.remove("com-tam", 1))
			_step = 2
		2:
			# Vong 76: kep mon — B dung mat com-tam o local nhung
			# de nghi dang mo nen server GIU com-tam trong ledger
			# (khong ve 0 nhu v73) -> giao dich KHONG huy nua,
			# chot du; B ap tung phan o local (thieu mon) nhung
			# van nhan ca-phe.
			var ack_b: Dictionary = _cb.ws_last_ledger_ack
			if int((ack_b.get("clamped_items", {}) as Dictionary).get("com-tam", -1)) != 1:
				return
			_check("server giu com-tam trong ledger B (kep mon, khong ve 0)", int(_ledger_items("player-b").get("com-tam", -1)) == 1)
			_check("ack kep mon com-tam = 1", int((ack_b.get("clamped_items", {}) as Dictionary).get("com-tam", -1)) == 1)
			var res: Dictionary = _ca.send_ws_trade_accept(_trade3_id)
			_check("A chap nhan de nghi 3 ok (gui duoc)", bool(res.get("ok", false)), str(res))
			_step = 3
		3:
			if _ca.ws_trades_completed.size() < 3 or _cb.ws_trades_completed.size() < 3:
				return
			var done_a := _find_completed(_ca.ws_trades_completed, _trade3_id)
			var done_b := _find_completed(_cb.ws_trades_completed, _trade3_id)
			_check("A + B deu nhan trade_completed 3", not done_a.is_empty() and not done_b.is_empty())
			var led: Dictionary = done_a.get("ledger", {})
			_check("trade 3 kem khoi ledger", not led.is_empty())
			_check("trade 3: KHONG huy — voided false", not bool(led.get("voided", true)))
			_check("trade 3: chuyen mon ca 2 chieu", bool(led.get("sender_item_transferred", false)) and bool(led.get("receiver_item_transferred", false)))
			_check("trade 3: khong ai tra tien, khong thieu", int(led.get("sender_paid", -1)) == 0 and int(led.get("receiver_paid", -1)) == 0 and int(led.get("sender_money_short", -1)) == 0)
			var apply_a: Dictionary = done_a.get("apply", {})
			var apply_b: Dictionary = done_b.get("apply", {})
			_check("A ap trade 3: nhan com-tam, cho ca-phe ok", bool(apply_a.get("applied", false)) and bool(apply_a.get("give_item_ok", false)) and bool(apply_a.get("want_item_ok", false)))
			_check("B ap trade 3: thieu com-tam o local nhung van nhan ca-phe", bool(apply_b.get("applied", false)) and bool(apply_b.get("missing_item", false)) and not bool(apply_b.get("give_item_ok", true)) and bool(apply_b.get("want_item_ok", false)))
			_check("A doi xong (het ca-phe, co com-tam 2, 500k)", _inv_a.count("ca-phe") == 0 and _inv_a.count("com-tam") == 2 and _eco_a.money == 500000)
			_check("B doi xong (het com-tam, co ca-phe 1, 2,5 trieu)", _inv_b.count("com-tam") == 0 and _inv_b.count("ca-phe") == 1 and _eco_b.money == 2500000)
			_check("server ledger A: het ca-phe, co com-tam 2", int(_ledger_items("player-a").get("ca-phe", -1)) == 0 and int(_ledger_items("player-a").get("com-tam", -1)) == 2)
			_check("server ledger B: het com-tam, co ca-phe 1", int(_ledger_items("player-b").get("com-tam", -1)) == 0 and int(_ledger_items("player-b").get("ca-phe", -1)) == 1)
			_check("server dem 3 giao dich da chot", int(_server.data().get("trade_completed_count", -1)) == 3)
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase5(now: int) -> void:
	match _step:
		0:
			# BEN CHUA DONG BO (C): A cho com-tam, muon sach — C
			# khong co ledger nen server coi nhu du, chi quyet
			# toan phia A; C tu ap (o day C chua noi tui/vi nen
			# ap tra chua-noi-tui-vi).
			var res: Dictionary = _ca.send_ws_trade_offer("player-c", "com-tam", 0, "sach", 0)
			_check("A gui de nghi 4 cho C (com-tam doi sach) ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _cc.ws_trade_offers.is_empty():
				return
			_trade4_id = String((_cc.ws_trade_offers[0] as Dictionary).get("trade_id", ""))
			_check("de nghi 4 co trade_id", not _trade4_id.is_empty())
			var res: Dictionary = _cc.send_ws_trade_accept(_trade4_id)
			_check("C chap nhan de nghi 4 ok (khong can noi tui/vi)", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _ca.ws_trades_completed.size() < 4 or _cc.ws_trades_completed.size() < 1:
				return
			var done_a := _find_completed(_ca.ws_trades_completed, _trade4_id)
			var done_c := _find_completed(_cc.ws_trades_completed, _trade4_id)
			_check("A + C deu nhan trade_completed 4", not done_a.is_empty() and not done_c.is_empty())
			var led: Dictionary = done_a.get("ledger", {})
			_check("trade 4 kem khoi ledger (A da dong bo)", not led.is_empty())
			_check("trade 4: khong voided", not bool(led.get("voided", true)))
			_check("trade 4: chuyen mon ca 2 chieu", bool(led.get("sender_item_transferred", false)) and bool(led.get("receiver_item_transferred", false)))
			var apply_a: Dictionary = done_a.get("apply", {})
			var apply_c: Dictionary = done_c.get("apply", {})
			_check("A ap trade 4 thanh cong", bool(apply_a.get("applied", false)) and String(apply_a.get("role", "")) == "sender")
			_check("A con 1 com-tam, nhan 1 sach", _inv_a.count("com-tam") == 1 and _inv_a.count("sach") == 1)
			_check("C ap trade 4: chua-noi-tui-vi (khong ap)", not bool(apply_c.get("applied", true)) and String(apply_c.get("reason", "")) == "chua-noi-tui-vi")
			_check("C local khong doi (sach 1, 3 trieu)", _inv_c.count("sach") == 1 and _eco_c.money == 3000000)
			_check("server ledger A: con com-tam 1, co sach 1", int(_ledger_items("player-a").get("com-tam", -1)) == 1 and int(_ledger_items("player-a").get("sach", -1)) == 1)
			_check("C van khong co ledger", _ledger_of("player-c").is_empty())
			_check("server dem 4 giao dich da chot", int(_server.data().get("trade_completed_count", -1)) == 4)
			_phase = 6
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase6(now: int) -> void:
	match _step:
		0:
			# data()/from_data(): giu log 4 giao dich + khoi ledger.
			var d := _ca.data()
			_check("data giu log 4 giao dich da chot", (d.get("ws_trades_completed", []) as Array).size() == 4)
			var d2 := PxbOnline.new()
			d2.from_data(d)
			_check("from_data khoi phuc log 4 giao dich", d2.ws_trades_completed.size() == 4)
			var led1: Dictionary = (d2.ws_trades_completed[0] as Dictionary).get("ledger", {})
			_check("from_data giu khoi ledger trade 1 (A tra 1 trieu)", int(led1.get("sender_paid", -1)) == 1000000 and not bool(led1.get("voided", true)))
			var led2: Dictionary = (d2.ws_trades_completed[1] as Dictionary).get("ledger", {})
			_check("from_data giu khoi ledger trade 2 (huy, thieu 3,5 trieu)", bool(led2.get("voided", false)) and String(led2.get("reason", "")) == "thieu-tien-nguoi-gui" and int(led2.get("sender_money_short", -1)) == 3500000)
			_check("log sau load khong giu ket qua ap", not (d2.ws_trades_completed[0] as Dictionary).has("apply"))
			# Khoi ledger ban (tra vuot tien thoa thuan) thi bo
			# khoi, giu giao dich.
			var dirty: Dictionary = d.duplicate(true)
			var dirty_log: Array = dirty.get("ws_trades_completed", [])
			dirty_log.append({
				"trade_id": "trade-ban", "from_player_id": "player-a",
				"to_player_id": "player-b", "give_item_id": "com-tam",
				"give_money": 100000, "want_item_id": "sach",
				"want_money": 0, "created_at_ms": 1,
				"completed_at_ms": 2,
				"ledger": {"voided": false, "reason": "",
					"sender_paid": 999999, "receiver_paid": 0,
					"sender_item_transferred": true,
					"receiver_item_transferred": true,
					"sender_money_short": 0, "receiver_money_short": 0,
					"sender_missing_item": false,
					"receiver_missing_item": false}})
			dirty["ws_trades_completed"] = dirty_log
			var d3 := PxbOnline.new()
			d3.from_data(dirty)
			_check("from_data giu giao dich co khoi ledger ban", d3.ws_trades_completed.size() == 5)
			_check("from_data bo khoi ledger ban, giu giao dich", not (d3.ws_trades_completed[4] as Dictionary).has("ledger"))
			d2.free()
			d3.free()
			_step = 1
			_wait_until_ms = now + 200
		1:
			if now < _wait_until_ms:
				return
			# reset_state xoa log + moc sync (client ngat WS).
			_ca.reset_state()
			_check("reset_state xoa log trade da chot", _ca.ws_trades_completed.is_empty())
			_check("reset_state xoa danh sach da ap", _ca.ws_trades_applied.is_empty())
			_check("reset_state xoa moc sync ledger", _ca._ws_ledger_last_money == -1)
			_check("reset_state ngat WS", not _ca.is_ws_connected())
			_phase = 7
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _finish() -> void:
	if _finished:
		return
	_finished = true
	print("G4 ONLINE TRADE LEDGER TEST: %d/%d PASS" % [_pass, _pass + _fail])
	_server.stop_server()
	quit()
