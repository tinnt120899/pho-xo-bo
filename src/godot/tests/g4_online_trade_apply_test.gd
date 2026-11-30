extends SceneTree
## G4 ONLINE TRADE APPLY selftest — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_online_trade_apply_test.gd
## Kiem tra: ap trade_completed vao tui + vi o client (G4 buoc 11) —
## PxbOnline.apply_trade_completed() qua server PxbServer that +
## socket that qua loopback 127.0.0.1. Doi do that (tru/cong tui),
## doi tien that (tru/cong vi), chong ap trung theo trade_id, ghi ro
## phan thieu (thieu mon / nhan trung do khong xep chong / thieu
## tien thi tru toi 0, khong am vi), chua noi tui/vi thi khong ap,
## chan de nghi minh khong du kha nang cho o luc gui/chap nhan
## (khong-du-do-cho / khong-du-tien-cho), mo phong race doi so du
## giua luc gui va luc chot (ghi short_money / missing_item vao
## log — khe ho v1, so cai server se dong), data()/from_data()
## giu log da chot, reset_state xoa danh sach da ap. Socket la that
## (khong stub), server la PxbServer that.
## In "G4 ONLINE TRADE APPLY TEST: n/n PASS".

const TEST_PORT := 18770
const PHASE_TIMEOUT_MS := 8000
const GLOBAL_TIMEOUT_MS := 90000

var _pass := 0
var _fail := 0
var _server: PxbServer = null
var _ca: PxbOnline = null
var _cb: PxbOnline = null
var _inv_a: PxbInventory = null
var _inv_b: PxbInventory = null
var _eco_a: PxbEconomy = null
var _eco_b: PxbEconomy = null
var _phase := 0
var _step := 0
var _phase_deadline_ms := 0
var _wait_until_ms := 0
var _started_ms := 0
var _finished := false
var _trade_id := ""
var _done_a: Dictionary = {}
var _done_b: Dictionary = {}


func _check(test_name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", test_name)
	else:
		_fail += 1
		print("  FAIL ", test_name, " ", detail)


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	# Unit: PxbInventory.remove() (khong buff, all-or-nothing).
	var inv := PxbInventory.new()
	_check("remove: them 2 com-tam ok", inv.add("com-tam", 2))
	_check("remove: bot 1 con 1", inv.remove("com-tam", 1) and inv.count("com-tam") == 1)
	_check("remove: bot qua so co thi loi, khong tru", not inv.remove("com-tam", 2) and inv.count("com-tam") == 1)
	_check("remove: mon khong co thi loi", not inv.remove("ca-phe", 1))
	_check("remove: id la thi loi", not inv.remove("mon-khong-co", 1))
	_check("remove: so luong 0 thi loi", not inv.remove("com-tam", 0))
	_check("remove: bot het ve 0 nhung giu entry", inv.remove("com-tam", 1) and inv.count("com-tam") == 0 and inv.items.has("com-tam"))
	_check("remove: khong buff nhu use", inv.add("ca-phe", 1) and inv.remove("ca-phe", 1) and inv.active_buffs.is_empty())
	inv.free()
	_server = PxbServer.new()
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18770", bool(r.get("ok", false)), str(r))
	_ca = PxbOnline.new()
	root.add_child(_ca)
	_cb = PxbOnline.new()
	root.add_child(_cb)
	# G4 buoc 11: noi tui + vi cho 2 client (nhu Main noi bag/economy).
	_inv_a = PxbInventory.new()
	_inv_b = PxbInventory.new()
	_eco_a = PxbEconomy.new()
	_eco_b = PxbEconomy.new()
	_ca.trade_inventory = _inv_a
	_ca.trade_economy = _eco_a
	_cb.trade_inventory = _inv_b
	_cb.trade_economy = _eco_b
	# A: com-tam x2 + 5 trieu; B: ca-phe x1 + 2 trieu.
	_inv_a.add("com-tam", 2)
	_eco_a.money = 5000000
	_inv_b.add("ca-phe", 1)
	_eco_b.money = 2000000
	_check("A co 2 com-tam luc dau", _inv_a.count("com-tam") == 2)
	_check("B co 1 ca-phe luc dau", _inv_b.count("ca-phe") == 1)
	var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-a", "An", "mat-khau-test")
	_check("client A connect_ws tao socket", bool(ra.get("ok", false)), str(ra))
	var rb: Dictionary = _cb.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-b", "Bình", "mat-khau-test")
	_check("client B connect_ws tao socket", bool(rb.get("ok", false)), str(rb))
	_phase = 0
	_phase_deadline_ms = _started_ms + PHASE_TIMEOUT_MS


func _process(_delta: float) -> bool:
	if _finished:
		return true
	_server.poll()
	_ca.poll_ws()
	_cb.poll_ws()
	var now := Time.get_ticks_msec()
	if now > _started_ms + GLOBAL_TIMEOUT_MS:
		_check("global timeout 90s (khong treo)", false,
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
			_phase6(now)
		7:
			_phase7(now)
	return false


func _phase0(now: int) -> void:
	if not (_ca.is_ws_connected() and _cb.is_ws_connected()):
		return
	var res: Dictionary = _ca.send_ws_trade_offer("player-b", "com-tam", 1000000, "ca-phe", 0)
	_check("A gui de nghi com-tam + 1 trieu lay ca-phe ok", bool(res.get("ok", false)), str(res))
	_phase = 1
	_step = 0
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	if _cb.ws_trade_offers.is_empty():
		return
	_trade_id = String((_cb.ws_trade_offers[0] as Dictionary).get("trade_id", ""))
	var res: Dictionary = _cb.send_ws_trade_accept(_trade_id)
	_check("B chap nhan ok", bool(res.get("ok", false)), str(res))
	_phase = 2
	_step = 0
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	if _ca.ws_trades_completed.is_empty() or _cb.ws_trades_completed.is_empty():
		return
	_done_a = _ca.ws_trades_completed[0]
	_done_b = _cb.ws_trades_completed[0]
	var apply_a: Dictionary = _done_a.get("apply", {})
	var apply_b: Dictionary = _done_b.get("apply", {})
	_check("log da chot cua A kem ket qua ap", not apply_a.is_empty())
	_check("A ap thanh cong, vai sender", bool(apply_a.get("applied", false)) and String(apply_a.get("role", "")) == "sender")
	_check("B ap thanh cong, vai receiver", bool(apply_b.get("applied", false)) and String(apply_b.get("role", "")) == "receiver")
	_check("A cho com-tam ok", bool(apply_a.get("give_item_ok", false)) and not bool(apply_a.get("missing_item", true)))
	_check("A nhan ca-phe ok", bool(apply_a.get("want_item_ok", false)) and not bool(apply_a.get("receive_failed", true)))
	_check("A cho dung 1 trieu, khong thieu", int(apply_a.get("money_given", -1)) == 1000000 and int(apply_a.get("short_money", -1)) == 0)
	_check("B nhan dung 1 trieu", int(apply_b.get("money_received", -1)) == 1000000)
	_check("A con 1 com-tam", _inv_a.count("com-tam") == 1)
	_check("A co 1 ca-phe", _inv_a.count("ca-phe") == 1)
	_check("A con 4 trieu", _eco_a.money == 4000000)
	_check("B het ca-phe", _inv_b.count("ca-phe") == 0)
	_check("B co 1 com-tam", _inv_b.count("com-tam") == 1)
	_check("B co 3 trieu", _eco_b.money == 3000000)
	# Ap trung cung trade_id thi bo lan 2 (khong tru/cong gi them).
	var dup: Dictionary = _ca.apply_trade_completed(_done_a)
	_check("ap trung thi duplicate=true", bool(dup.get("duplicate", false)) and not bool(dup.get("applied", true)))
	_check("ap trung khong doi tui/vi A", _inv_a.count("com-tam") == 1 and _inv_a.count("ca-phe") == 1 and _eco_a.money == 4000000)
	# Chuan bi vong 3: A doi com-tam (con 1) lay sach; B co sach.
	# Khe race se mo phong o _phase3: A dung mat com-tam sau khi gui.
	_inv_b.add("sach", 1)
	var res: Dictionary = _ca.send_ws_trade_offer("player-b", "com-tam", 0, "sach", 0)
	_check("A gui de nghi com-tam lay sach ok", bool(res.get("ok", false)), str(res))
	_phase = 3
	_step = 0
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase3(now: int) -> void:
	match _step:
		0:
			if _cb.ws_trade_offers.is_empty():
				return
			_trade_id = String((_cb.ws_trade_offers[0] as Dictionary).get("trade_id", ""))
			# RACE: A dung mat com-tam sau khi gui de nghi (mo phong
			# doi so du giua luc gui va luc chot — xem ghi chu khe ho
			# o apply_trade_completed).
			_check("race: A dung mat com-tam sau khi gui", _inv_a.remove("com-tam", 1))
			var res: Dictionary = _cb.send_ws_trade_accept(_trade_id)
			_check("B chap nhan vong 3 ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_trades_completed.size() < 2 or _cb.ws_trades_completed.size() < 2:
				return
			var done_a: Dictionary = _ca.ws_trades_completed[1]
			var done_b: Dictionary = _cb.ws_trades_completed[1]
			var apply_a: Dictionary = done_a.get("apply", {})
			var apply_b: Dictionary = done_b.get("apply", {})
			_check("vong 3: A ap van applied=true (ap tung phan)", bool(apply_a.get("applied", false)))
			_check("vong 3: A thieu com-tam cho di (race)", not bool(apply_a.get("give_item_ok", true)) and bool(apply_a.get("missing_item", false)))
			_check("vong 3: A van nhan duoc sach", bool(apply_a.get("want_item_ok", false)) and _inv_a.count("sach") == 1)
			_check("vong 3: A khong am com-tam", _inv_a.count("com-tam") == 0)
			_check("vong 3: B cho sach ok", bool(apply_b.get("give_item_ok", false)) and _inv_b.count("sach") == 0)
			_check("vong 3: B nhan com-tam theo thoa thuan", bool(apply_b.get("want_item_ok", false)) and _inv_b.count("com-tam") == 2)
			# Chuan bi vong 4: A mua them 1 com-tam + da co ao-mua
			# san; B co ao-mua de doi.
			_inv_a.add("com-tam", 1)
			_inv_a.add("ao-mua", 1)
			_inv_b.add("ao-mua", 1)
			var res: Dictionary = _cb.send_ws_trade_offer("player-a", "ao-mua", 0, "com-tam", 0)
			_check("B gui de nghi ao-mua lay com-tam ok", bool(res.get("ok", false)), str(res))
			_step = 0
			_phase = 4
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase4(now: int) -> void:
	match _step:
		0:
			if _ca.ws_trade_offers.is_empty():
				return
			_trade_id = String((_ca.ws_trade_offers[0] as Dictionary).get("trade_id", ""))
			var res: Dictionary = _ca.send_ws_trade_accept(_trade_id)
			_check("A chap nhan vong 4 ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_trades_completed.size() < 3 or _cb.ws_trades_completed.size() < 3:
				return
			var done_a: Dictionary = _ca.ws_trades_completed[2]
			var done_b: Dictionary = _cb.ws_trades_completed[2]
			var apply_a: Dictionary = done_a.get("apply", {})
			var apply_b: Dictionary = done_b.get("apply", {})
			_check("vong 4: A cho com-tam ok", bool(apply_a.get("give_item_ok", false)) and _inv_a.count("com-tam") == 0)
			_check("vong 4: A nhan ao-mua that bai (da co, khong xep chong)", not bool(apply_a.get("want_item_ok", true)) and bool(apply_a.get("receive_failed", false)))
			_check("vong 4: A van chi 1 ao-mua, khong nhan doi", _inv_a.count("ao-mua") == 1)
			_check("vong 4: B cho ao-mua ok", bool(apply_b.get("give_item_ok", false)) and _inv_b.count("ao-mua") == 0)
			_check("vong 4: B nhan com-tam, len 3", bool(apply_b.get("want_item_ok", false)) and _inv_b.count("com-tam") == 3)
			# Chuan bi vong 5: A doi 4 trieu (vua du) lay sach.
			# Khe race se mo phong o _phase5: A tieu mat 3 trieu
			# sau khi gui.
			_inv_b.add("sach", 1)
			var res: Dictionary = _ca.send_ws_trade_offer("player-b", "", 4000000, "sach", 0)
			_check("A gui de nghi 4 trieu lay sach ok", bool(res.get("ok", false)), str(res))
			_step = 0
			_phase = 5
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase5(now: int) -> void:
	match _step:
		0:
			if _cb.ws_trade_offers.is_empty():
				return
			_trade_id = String((_cb.ws_trade_offers[0] as Dictionary).get("trade_id", ""))
			# RACE: A tieu mat 3 trieu sau khi gui de nghi 4 trieu
			# (mo phong doi so du giua luc gui va luc chot).
			_eco_a.money = 1000000
			var res: Dictionary = _cb.send_ws_trade_accept(_trade_id)
			_check("B chap nhan vong 5 ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_trades_completed.size() < 4 or _cb.ws_trades_completed.size() < 4:
				return
			var done_a: Dictionary = _ca.ws_trades_completed[3]
			var done_b: Dictionary = _cb.ws_trades_completed[3]
			var apply_a: Dictionary = done_a.get("apply", {})
			var apply_b: Dictionary = done_b.get("apply", {})
			_check("vong 5: A cho dung 1 trieu (het vi)", int(apply_a.get("money_given", -1)) == 1000000)
			_check("vong 5: A thieu 3 trieu, ghi short_money", int(apply_a.get("short_money", -1)) == 3000000)
			_check("vong 5: vi A ve 0, khong am", _eco_a.money == 0)
			_check("vong 5: A van nhan duoc sach, len 2", bool(apply_a.get("want_item_ok", false)) and _inv_a.count("sach") == 2)
			# Khe ho v1: B nhan du theo thoa thuan (4 trieu) du A
			# chi tra duoc 1 trieu — chenh lech ghi trong log cua A
			# (short_money), so cai server se dong khe nay.
			_check("vong 5: B nhan du 4 trieu theo thoa thuan (khe ho v1)", int(apply_b.get("money_received", -1)) == 4000000 and _eco_b.money == 7000000)
			_check("vong 5: B cho sach ok", bool(apply_b.get("give_item_ok", false)) and _inv_b.count("sach") == 0)
			_step = 0
			_phase = 6
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase6(now: int) -> void:
	match _step:
		0:
			# Chan o luc gui: A het com-tam + het tien.
			_check("gui de nghi mon khong co thi loi khong-du-do-cho", String(_ca.send_ws_trade_offer("player-b", "com-tam", 0, "ca-phe", 0).get("reason", "")) == "khong-du-do-cho")
			_check("gui de nghi tien vuot vi thi loi khong-du-tien-cho", String(_ca.send_ws_trade_offer("player-b", "", 1000000, "ca-phe", 0).get("reason", "")) == "khong-du-tien-cho")
			_check("server khong nhan de nghi bi chan", int(_server.data().get("trade_pending", -1)) == 0)
			# A doi ca-phe (con 1) lay ao-mua — B het ao-mua nen
			# chap nhan se bi chan o buoc sau.
			var res: Dictionary = _ca.send_ws_trade_offer("player-b", "ca-phe", 0, "ao-mua", 0)
			_check("A gui de nghi ca-phe lay ao-mua ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _cb.ws_trade_offers.is_empty():
				return
			_trade_id = String((_cb.ws_trade_offers[0] as Dictionary).get("trade_id", ""))
			_check("chap nhan de nghi mon minh khong co thi loi khong-du-do-cho", String(_cb.send_ws_trade_accept(_trade_id).get("reason", "")) == "khong-du-do-cho")
			_check("de nghi van con sau khi chap nhan bi chan", not _cb.ws_trade_offers.is_empty())
			var res: Dictionary = _ca.send_ws_trade_cancel(_trade_id)
			_check("A huy de nghi ok", bool(res.get("ok", false)), str(res))
			_check("A tu xoa de nghi sau khi huy", _ca.ws_my_offers.is_empty())
			_step = 2
		2:
			if not _cb.ws_trade_offers.is_empty():
				return
			_check("B het de nghi sau khi A huy", true)
			# Chua noi tui/vi: ap thi loi chua-noi-tui-vi, khong tru gi.
			var c := PxbOnline.new()
			c.ws_player_id = "player-a"
			var res: Dictionary = c.apply_trade_completed(_done_a)
			_check("chua noi tui/vi thi loi chua-noi-tui-vi", String(res.get("reason", "")) == "chua-noi-tui-vi" and not bool(res.get("applied", true)))
			# Giao dich khong lien quan toi minh thi bo.
			var res2: Dictionary = c.apply_trade_completed({
				"trade_id": "trade-khac", "from_player_id": "player-x",
				"to_player_id": "player-y", "give_item_id": "com-tam",
				"give_money": 0, "want_item_id": "ca-phe", "want_money": 0})
			_check("giao dich khong lien quan thi loi khong-lien-quan", String(res2.get("reason", "")) == "khong-lien-quan")
			# Goi ban thi bo.
			var res3: Dictionary = c.apply_trade_completed({"trade_id": "trade-ban"})
			_check("goi trade ban thi loi goi-trade-khong-hop-le", String(res3.get("reason", "")) == "goi-trade-khong-hop-le")
			c.free()
			# data()/from_data(): giu log 4 giao dich da chot (chi
			# dieu khoan — ket qua ap khong luu theo log).
			var d := _ca.data()
			_check("data giu log 4 trade da chot", (d.get("ws_trades_completed", []) as Array).size() == 4)
			var d2 := PxbOnline.new()
			d2.from_data(d)
			_check("from_data khoi phuc log 4 trade", d2.ws_trades_completed.size() == 4)
			_check("from_data khoi phuc dung trade_id dau", String((d2.ws_trades_completed[0] as Dictionary).get("trade_id", "")) == String((_ca.ws_trades_completed[0] as Dictionary).get("trade_id", "")))
			_check("log sau load chi giu dieu khoan, khong giu ket qua ap", not (d2.ws_trades_completed[0] as Dictionary).has("apply"))
			d2.free()
			_step = 3
			_wait_until_ms = now + 200
		3:
			if now < _wait_until_ms:
				return
			# reset_state xoa danh sach da ap — ap lai trade cu tren
			# client moi (tui/vi moi) thi khong con duplicate.
			_ca.reset_state()
			_check("reset_state xoa danh sach da ap", _ca.ws_trades_applied.is_empty())
			_check("reset_state xoa log trade", _ca.ws_trades_completed.is_empty())
			var nd := PxbOnline.new()
			nd.ws_player_id = "player-a"
			var ninv := PxbInventory.new()
			ninv.add("com-tam", 1)
			var neco := PxbEconomy.new()
			neco.money = 1000000
			nd.trade_inventory = ninv
			nd.trade_economy = neco
			var res4: Dictionary = nd.apply_trade_completed(_done_a)
			_check("client moi ap lai trade cu thi khong duplicate", bool(res4.get("applied", false)) and not bool(res4.get("duplicate", true)))
			_check("client moi ap dung: het com-tam, co ca-phe, het tien", ninv.count("com-tam") == 0 and ninv.count("ca-phe") == 1 and neco.money == 0)
			nd.free()
			ninv.free()
			neco.free()
			_step = 4
			_wait_until_ms = now + 800
		4:
			_check("server dem 4 giao dich da chot", int(_server.data().get("trade_completed_count", -1)) == 4)
			_check("server het de nghi cho", int(_server.data().get("trade_pending", -1)) == 0)
			_phase = 7
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase7(now: int) -> void:
	_finish()


func _finish() -> void:
	if _finished:
		return
	_finished = true
	print("G4 ONLINE TRADE APPLY TEST: %d/%d PASS" % [_pass, _pass + _fail])
	_server.stop_server()
	quit(0 if _fail == 0 else 1)
