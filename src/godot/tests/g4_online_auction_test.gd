extends SceneTree
## G4 ONLINE AUCTION selftest — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_online_auction_test.gd
## Kiem tra: dau gia qua WebSocket tren dedicated server Godot (G4
## buoc 12) — PxbServer mo phien + validate gia + tu dong khi het
## gio + tinh phi san 5% (da chot); PxbOnline gui lenh + nhan
## auction_created/bid/closed/cancelled/list + ap ket qua vao tui
## + vi (apply_auction_closed, giong apply_trade_completed o buoc
## 11). Socket la that (khong stub), server la PxbServer that qua
## loopback 127.0.0.1. Mo phien that (tru mon ban + cong tien tru
## phi cho nguoi ban, tru tien thang + cong mon cho nguoi thang),
## chong ap trung theo auction_id, ghi ro phan thieu (thieu mon ban
## / nhan trung do khong xep chong / thieu tien thang thi tru toi 0,
## khong am vi), chua noi tui/vi thi khong ap, chan mo phien ban mon
## minh khong co + chan dat gia vuot vi, mo phong race doi so du
## giua luc dat gia va luc chot — tu vong 76 server quyet toan tu
## so cai (kep tien giu ho theo reserved): nguoi thang tra du hammer
## 1.001.000 tu so cai, nguoi ban nhan du 950.950 (95%); o local
## nguoi thang chi tra duoc 500.000 theo vi that, ghi short 501.000
## (xem PxbServer._settle_auction); huy phien chua co gia, phien
## khong ai
## dau gia thi dong khong nguoi thang, data()/from_data() giu log
## da dong, reset_state xoa danh sach da ap. Phien het gio that
## (cho 30 giay wall) chi mo phong 1 lan; phien khong ai dau gia
## dung white-box (doi ends_at_ms ve qua khu roi poll) de khoi cho
## them 30 giay. In "G4 ONLINE AUCTION TEST: n/n PASS".

const TEST_PORT := 18771
const PHASE_TIMEOUT_MS := 8000
const CLOSE_WAIT_TIMEOUT_MS := 45000
const GLOBAL_TIMEOUT_MS := 150000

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
var _auction_id := ""
var _closed_a: Dictionary = {}
var _closed_b: Dictionary = {}
var _created_b := 0
var _bid_b := 0
var _closed_count_b := 0
var _cancelled_b := 0
var _list_b := 0
var _list_size := -1


func _check(test_name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", test_name)
	else:
		_fail += 1
		print("  FAIL ", test_name, " ", detail)


func _on_b_created(_auction: Dictionary) -> void:
	_created_b += 1


func _on_b_bid(_auction: Dictionary) -> void:
	_bid_b += 1


func _on_b_closed(_auction: Dictionary) -> void:
	_closed_count_b += 1


func _on_b_cancelled(_auction_id: String, _reason: String) -> void:
	_cancelled_b += 1


func _on_b_list(auctions: Array) -> void:
	_list_b += 1
	_list_size = auctions.size()


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	# Unit: phi san 5% (PxbEconomy.auction_seller_receives, da chot).
	_check("phi 5%: 1.000.000 -> 950.000", PxbEconomy.auction_seller_receives(1000000) == 950000)
	_check("phi 5%: 1.001.000 -> 950.950", PxbEconomy.auction_seller_receives(1001000) == 950950)
	_check("phi 5%: 999 -> 949 (cat le)", PxbEconomy.auction_seller_receives(999) == 949)
	_check("phi 5%: 0 -> 0", PxbEconomy.auction_seller_receives(0) == 0)
	_check("server: phi 5% + thoi gian 30..3600s", PxbServer.AUCTION_FEE_PERCENT == 5 and PxbServer.MIN_AUCTION_DURATION_S == 30 and PxbServer.MAX_AUCTION_DURATION_S == 3600)
	_server = PxbServer.new()
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18771", bool(r.get("ok", false)), str(r))
	_ca = PxbOnline.new()
	root.add_child(_ca)
	_cb = PxbOnline.new()
	root.add_child(_cb)
	_cb.ws_auction_created.connect(_on_b_created)
	_cb.ws_auction_bid.connect(_on_b_bid)
	_cb.ws_auction_closed.connect(_on_b_closed)
	_cb.ws_auction_cancelled.connect(_on_b_cancelled)
	_cb.ws_auction_list.connect(_on_b_list)
	_inv_a = PxbInventory.new()
	_inv_b = PxbInventory.new()
	_eco_a = PxbEconomy.new()
	_eco_b = PxbEconomy.new()
	_ca.trade_inventory = _inv_a
	_ca.trade_economy = _eco_a
	_cb.trade_inventory = _inv_b
	_cb.trade_economy = _eco_b
	# A: com-tam x1 + ao-mua x1 + 5 trieu; B: 2 trieu, tui trong.
	_inv_a.add("com-tam", 1)
	_inv_a.add("ao-mua", 1)
	_eco_a.money = 5000000
	_eco_b.money = 2000000
	_check("A co 1 com-tam luc dau", _inv_a.count("com-tam") == 1)
	_check("A co 1 ao-mua luc dau", _inv_a.count("ao-mua") == 1)
	_check("B co 2 trieu luc dau", _eco_b.money == 2000000)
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
			_phase6(now)
		7:
			_phase7(now)
	return false


func _phase0(now: int) -> void:
	if not (_ca.is_ws_connected() and _cb.is_ws_connected()):
		return
	_check("2 client deu da hello + welcome", _ca.ws_players.size() == 2 and _cb.ws_players.size() == 2)
	_phase = 1
	_step = 0
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	match _step:
		0:
			# Tao phien sai luat: client chan truoc khi gui.
			_check("gia khoi diem 0 thi loi", String(_ca.send_ws_auction_create("com-tam", 0, 30).get("reason", "")) == "gia-khoi-diem-khong-hop-le")
			_check("thoi gian 5s thi loi", String(_ca.send_ws_auction_create("com-tam", 1000000, 5).get("reason", "")) == "thoi-gian-khong-hop-le")
			_check("ma mon rong thi loi", String(_ca.send_ws_auction_create("", 1000000, 30).get("reason", "")) == "thieu-item-id")
			_check("server khong nhan phien bi chan", int(_server.data().get("auction_open", -1)) == 0)
			var res: Dictionary = _ca.send_ws_auction_create("com-tam", 1000000, 30)
			_check("A mo phien com-tam 1 trieu / 30s ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_auctions.is_empty() or _cb.ws_auctions.is_empty():
				return
			var a: Dictionary = _ca.ws_auctions[0]
			_auction_id = String(a.get("auction_id", ""))
			_check("phien co auction_id", not _auction_id.is_empty())
			_check("nguoi ban la player-a", String(a.get("seller_player_id", "")) == "player-a")
			_check("gia khoi diem 1 trieu, chua ai dau gia", int(a.get("start_price", -1)) == 1000000 and int(a.get("current_bid", -1)) == 0 and String(a.get("current_bidder_player_id", "x")).is_empty())
			_check("han dong sau luc mo", int(a.get("ends_at_ms", 0)) > int(a.get("created_at_ms", 0)))
			_check("B nhan broadcast auction_created", _created_b >= 1)
			_check("B thay cung phien", String((_cb.ws_auctions[0] as Dictionary).get("auction_id", "")) == _auction_id)
			_check("server dem 1 phien mo", int(_server.data().get("auction_open", -1)) == 1)
			# A da co phien mo thi khong mo them duoc.
			_check("mo phien thu 2 thi loi da-co-dau-gia-mo", String(_ca.send_ws_auction_create("ao-mua", 500000, 30).get("reason", "")) == "da-co-dau-gia-mo")
			_check("server van chi 1 phien mo", int(_server.data().get("auction_open", -1)) == 1)
			var res: Dictionary = _cb.request_ws_auction_list()
			_check("B xin danh sach phien ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _list_b < 1:
				return
			_check("auction_list tra 1 phien", _list_size == 1)
			_check("auction_list dung auction_id", _cb.ws_auctions.size() == 1 and String((_cb.ws_auctions[0] as Dictionary).get("auction_id", "")) == _auction_id)
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	match _step:
		0:
			# Nguoi ban khong duoc dau gia cua minh.
			_check("nguoi ban dau gia cua minh thi loi", String(_ca.send_ws_auction_bid(_auction_id, 1100000).get("reason", "")) == "nguoi-ban-khong-duoc-dau-gia")
			# Gia dau tien phai >= gia khoi diem.
			_check("gia dau 999.999 thi loi thap hon gia hien tai", String(_cb.send_ws_auction_bid(_auction_id, 999999).get("reason", "")) == "gia-dau-thap-hon-gia-hien-tai")
			var res: Dictionary = _cb.send_ws_auction_bid(_auction_id, 1000000)
			_check("B dau 1 trieu (bang gia khoi diem) ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_auctions.is_empty() or int((_ca.ws_auctions[0] as Dictionary).get("current_bid", -1)) != 1000000:
				return
			_check("gia hien tai len 1 trieu", int((_cb.ws_auctions[0] as Dictionary).get("current_bid", -1)) == 1000000)
			_check("nguoi dau cao nhat la player-b", String((_ca.ws_auctions[0] as Dictionary).get("current_bidder_player_id", "")) == "player-b")
			_check("B nhan broadcast auction_bid", _bid_b >= 1)
			# Gia sau phai >= gia hien tai + 1.000.
			_check("gia dau 1.000.500 thi loi (can +1.000)", String(_cb.send_ws_auction_bid(_auction_id, 1000500).get("reason", "")) == "gia-dau-thap-hon-gia-hien-tai")
			var res: Dictionary = _cb.send_ws_auction_bid(_auction_id, 1001000)
			_check("B dau 1.001.000 ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if int((_ca.ws_auctions[0] as Dictionary).get("current_bid", -1)) != 1001000:
				return
			_check("gia hien tai len 1.001.000", int((_cb.ws_auctions[0] as Dictionary).get("current_bid", -1)) == 1001000)
			_check("B nhan du 2 broadcast auction_bid", _bid_b >= 2)
			# Chan o luc dat gia: B chi co 2 trieu.
			_check("dat gia vuot vi thi loi khong-du-tien-cho", String(_cb.send_ws_auction_bid(_auction_id, 3000000).get("reason", "")) == "khong-du-tien-cho")
			# Huy phien da co gia thi khong duoc.
			_check("huy phien da co gia thi loi", String(_ca.send_ws_auction_cancel(_auction_id).get("reason", "")) == "da-co-gia-khong-huy-duoc")
			# RACE: B tieu mat 1,5 trieu sau khi dat gia (mo phong
			# doi so du giua luc dat gia va luc chot — xem ghi chu
			# khe ho o apply_auction_closed).
			_eco_b.money = 500000
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + CLOSE_WAIT_TIMEOUT_MS


func _phase3(now: int) -> void:
	if _ca.ws_auction_log.is_empty() or _cb.ws_auction_log.is_empty():
		return
	_closed_a = _ca.ws_auction_log[0]
	_closed_b = _cb.ws_auction_log[0]
	_check("phien dong dung auction_id", String(_closed_a.get("auction_id", "")) == _auction_id)
	_check("nguoi thang la player-b", String(_closed_a.get("winner_player_id", "")) == "player-b")
	_check("gia chot 1.001.000", int(_closed_a.get("hammer_price", -1)) == 1001000)
	_check("phi san 5% tren 1.001.000 = 50.050 (so cai v76: kep tien giu ho, tra du hammer)", int(_closed_a.get("fee_vnd", -1)) == 50050)
	_check("nguoi ban nhan 950.950 = 95% cua 1.001.000 (so cai v76)", int(_closed_a.get("seller_receives_vnd", -1)) == 950950)
	_check("B nhan broadcast auction_closed", _closed_count_b >= 1)
	_check("2 ben nhan cung ket qua dong", _closed_a.get("hammer_price") == _closed_b.get("hammer_price") and _closed_a.get("winner_player_id") == _closed_b.get("winner_player_id"))
	var apply_a: Dictionary = _closed_a.get("apply", {})
	var apply_b: Dictionary = _closed_b.get("apply", {})
	_check("log dong cua A kem ket qua ap", not apply_a.is_empty())
	_check("A ap thanh cong, vai seller", bool(apply_a.get("applied", false)) and String(apply_a.get("role", "")) == "seller")
	_check("B ap thanh cong, vai winner", bool(apply_b.get("applied", false)) and String(apply_b.get("role", "")) == "winner")
	_check("A cho com-tam ok, het com-tam", bool(apply_a.get("item_ok", false)) and _inv_a.count("com-tam") == 0)
	_check("A nhan 950.950, vi len 5.950.950 (so cai v76)", int(apply_a.get("money_received", -1)) == 950950 and _eco_a.money == 5950950)
	_check("A phi ghi dung 50.050 (so cai v76)", int(apply_a.get("fee_vnd", -1)) == 50050)
	# So cai v76: tien gui di da kep theo reserved (1.001.000)
	# nen ledger B khong xuong duoi 1.001.000 du B tieu local con
	# 500k — quyet toan tra DU hammer, A nhan du 950.950 (khong
	# con 475.000 nhu v72). O local, B chi tra duoc 500.000 theo
	# vi that — ghi short_money 501.000 nhu cu.
	_check("B cho dung 500.000 (het vi)", int(apply_b.get("money_given", -1)) == 500000)
	_check("B thieu 501.000, ghi short_money", int(apply_b.get("short_money", -1)) == 501000)
	_check("vi B ve 0, khong am", _eco_b.money == 0)
	_check("B van nhan com-tam theo ket qua chot (khe ho v1)", bool(apply_b.get("item_ok", false)) and _inv_b.count("com-tam") == 1)
	# Ap trung cung auction_id thi bo lan 2.
	var dup: Dictionary = _ca.apply_auction_closed(_closed_a)
	_check("ap trung thi duplicate=true", bool(dup.get("duplicate", false)) and not bool(dup.get("applied", true)))
	_check("ap trung khong doi tui/vi A", _inv_a.count("com-tam") == 0 and _eco_a.money == 5950950)
	_check("server het phien mo", int(_server.data().get("auction_open", -1)) == 0)
	_check("server dem 1 phien da dong", int(_server.data().get("auction_closed_count", -1)) == 1)
	_phase = 4
	_step = 0
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase4(now: int) -> void:
	match _step:
		0:
			# Chan o luc mo: A het com-tam roi.
			_check("mo phien ban mon khong co thi loi khong-du-do-cho", String(_ca.send_ws_auction_create("com-tam", 1000000, 30).get("reason", "")) == "khong-du-do-cho")
			var res: Dictionary = _ca.send_ws_auction_create("ao-mua", 500000, 30)
			_check("A mo phien ao-mua 500.000 / 30s ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_auctions.is_empty() or _cb.ws_auctions.is_empty():
				return
			_auction_id = String((_ca.ws_auctions[0] as Dictionary).get("auction_id", ""))
			_check("phien ao-mua mo, chua ai dau gia", int((_ca.ws_auctions[0] as Dictionary).get("current_bid", -1)) == 0)
			var res: Dictionary = _ca.send_ws_auction_cancel(_auction_id)
			_check("A huy phien chua co gia ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if not _ca.ws_auctions.is_empty() or not _cb.ws_auctions.is_empty():
				return
			_check("2 ben het phien mo sau khi huy", true)
			_check("B nhan broadcast auction_cancelled", _cancelled_b >= 1)
			_check("server het phien mo sau khi huy", int(_server.data().get("auction_open", -1)) == 0)
			_check("huy khong tinh la phien da dong", int(_server.data().get("auction_closed_count", -1)) == 1)
			_check("A van giu ao-mua sau khi huy", _inv_a.count("ao-mua") == 1)
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase5(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _ca.send_ws_auction_create("ao-mua", 500000, 30)
			_check("A mo lai phien ao-mua ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_auctions.is_empty():
				return
			_auction_id = String((_ca.ws_auctions[0] as Dictionary).get("auction_id", ""))
			# WHITE-BOX: doi han dong ve qua khu roi poll — server
			# tu dong phien ngay, khoi cho 30 giay wall (chi mo
			# phong 1 lan cho truong hop khong ai dau gia; truong
			# hop co nguoi thang da cho het gio that o phase 3).
			var stored: Dictionary = _server.auctions[_auction_id]
			stored["ends_at_ms"] = PxbServer._now_ms() - 1000
			_step = 2
		2:
			if _ca.ws_auction_log.size() < 2 or _cb.ws_auction_log.size() < 2:
				return
			var closed: Dictionary = _ca.ws_auction_log[1]
			_check("phien khong ai dau gia thi winner rong", String(closed.get("winner_player_id", "x")).is_empty())
			_check("phien khong ai dau gia thi gia chot 0", int(closed.get("hammer_price", -1)) == 0)
			_check("phien khong ai dau gia thi phi 0, nguoi ban nhan 0", int(closed.get("fee_vnd", -1)) == 0 and int(closed.get("seller_receives_vnd", -1)) == 0)
			var apply_a: Dictionary = closed.get("apply", {})
			_check("phien khong nguoi thang thi khong ap", not bool(apply_a.get("applied", true)) and String(apply_a.get("reason", "")) == "khong-co-nguoi-thang")
			_check("A van giu ao-mua (khong ban duoc)", _inv_a.count("ao-mua") == 1)
			_check("A khong nhan them tien", _eco_a.money == 5950950)
			_check("server dem 2 phien da dong", int(_server.data().get("auction_closed_count", -1)) == 2)
			_phase = 6
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase6(now: int) -> void:
	match _step:
		0:
			# Chua noi tui/vi: ap thi loi chua-noi-tui-vi, khong tru gi.
			var c := PxbOnline.new()
			c.ws_player_id = "player-a"
			var res: Dictionary = c.apply_auction_closed(_closed_a)
			_check("chua noi tui/vi thi loi chua-noi-tui-vi", String(res.get("reason", "")) == "chua-noi-tui-vi" and not bool(res.get("applied", true)))
			# Ket qua khong lien quan toi minh thi bo.
			var res2: Dictionary = c.apply_auction_closed({
				"auction_id": "auc-khac", "seller_player_id": "player-x",
				"item_id": "com-tam", "start_price": 1000000,
				"current_bid": 1000000, "current_bidder_player_id": "player-y",
				"created_at_ms": 1, "ends_at_ms": 2,
				"winner_player_id": "player-y", "hammer_price": 1000000,
				"fee_vnd": 50000, "seller_receives_vnd": 950000,
				"closed_at_ms": 3})
			_check("ket qua khong lien quan thi loi khong-lien-quan", String(res2.get("reason", "")) == "khong-lien-quan")
			# Goi ban thi bo.
			var res3: Dictionary = c.apply_auction_closed({"auction_id": "auc-ban"})
			_check("goi dau gia ban thi loi goi-dau-gia-khong-hop-le", String(res3.get("reason", "")) == "goi-dau-gia-khong-hop-le")
			c.free()
			# data()/from_data(): giu log 2 phien da dong (chi dieu
			# khoan + ket qua — ket qua ap khong luu theo log).
			var d := _ca.data()
			_check("data giu log 2 phien da dong", (d.get("ws_auction_log", []) as Array).size() == 2)
			var d2 := PxbOnline.new()
			d2.from_data(d)
			_check("from_data khoi phuc log 2 phien", d2.ws_auction_log.size() == 2)
			_check("from_data khoi phuc dung gia chot phien 1", int((d2.ws_auction_log[0] as Dictionary).get("hammer_price", -1)) == 1001000)
			_check("from_data khoi phuc phien 2 khong nguoi thang", String((d2.ws_auction_log[1] as Dictionary).get("winner_player_id", "x")).is_empty())
			_check("log sau load khong giu ket qua ap", not (d2.ws_auction_log[0] as Dictionary).has("apply"))
			# Phien ban trong log (phi vuot gia chot) thi bo.
			var dirty: Dictionary = d.duplicate(true)
			var dirty_log: Array = dirty.get("ws_auction_log", [])
			dirty_log.append({
				"auction_id": "auc-ban", "seller_player_id": "player-a",
				"item_id": "com-tam", "start_price": 1000000,
				"current_bid": 1000000, "current_bidder_player_id": "player-b",
				"created_at_ms": 1, "ends_at_ms": 2,
				"winner_player_id": "player-b", "hammer_price": 1000000,
				"fee_vnd": 2000000, "seller_receives_vnd": 950000,
				"closed_at_ms": 3})
			dirty["ws_auction_log"] = dirty_log
			var d3 := PxbOnline.new()
			d3.from_data(dirty)
			_check("from_data bo phien ban (phi vuot gia chot)", d3.ws_auction_log.size() == 2)
			d2.free()
			d3.free()
			_step = 1
			_wait_until_ms = now + 200
		1:
			if now < _wait_until_ms:
				return
			# reset_state xoa danh sach da ap — ap lai phien cu tren
			# client moi (tui/vi moi) thi khong con duplicate.
			_ca.reset_state()
			_check("reset_state xoa danh sach da ap", _ca.ws_auctions_applied.is_empty())
			_check("reset_state xoa log dau gia", _ca.ws_auction_log.is_empty())
			_check("reset_state xoa phien mo", _ca.ws_auctions.is_empty())
			var nd := PxbOnline.new()
			nd.ws_player_id = "player-a"
			var ninv := PxbInventory.new()
			ninv.add("com-tam", 1)
			var neco := PxbEconomy.new()
			neco.money = 0
			nd.trade_inventory = ninv
			nd.trade_economy = neco
			var res4: Dictionary = nd.apply_auction_closed(_closed_a)
			_check("client moi ap lai phien cu thi khong duplicate", bool(res4.get("applied", false)) and not bool(res4.get("duplicate", true)))
			_check("client moi ap dung: het com-tam, nhan 950.950 (so cai v76)", ninv.count("com-tam") == 0 and neco.money == 950950)
			nd.free()
			ninv.free()
			neco.free()
			_step = 2
			_wait_until_ms = now + 800
		2:
			_check("server dem 2 phien da dong", int(_server.data().get("auction_closed_count", -1)) == 2)
			_check("server het phien mo", int(_server.data().get("auction_open", -1)) == 0)
			_phase = 7
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase7(now: int) -> void:
	_finish()


func _finish() -> void:
	if _finished:
		return
	_finished = true
	print("G4 ONLINE AUCTION TEST: %d/%d PASS" % [_pass, _pass + _fail])
	_server.stop_server()
	quit()
