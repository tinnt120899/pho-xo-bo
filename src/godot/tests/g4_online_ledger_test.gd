extends SceneTree
## G4 ONLINE LEDGER selftest — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_online_ledger_test.gd
## Kiem tra: so cai server cho dau gia (G4 buoc 13, vong 72) —
## PxbServer giu ledger {money, items, reserved} qua ledger_sync +
## validate du tien/moi cho dat gia / mo phien + giu ho tien gia
## cao nhat (reserved) + quyet toan khi dong phien
## (_settle_auction); PxbOnline dong bo vi + tui (send_ws_ledger_sync
## + tu dong khi doi, debounce 500ms) + ap dung so server da quyet
## toan trong khoi "ledger" cua auction_closed (apply_auction_closed).
## Socket la that (khong stub), server la PxbServer that qua
## loopback 127.0.0.1, 3 client (A ban, B + C dau gia). Kiem tra:
## sync len ledger dung so + giu reserved khi sync lai; goi sync ban
## thi bo; giu ho / giai phong reserved khi dat gia / bi vuot gia /
## tu nang gia (dung lai tien giu ho cu); chan dat gia vuot kha nang
## con lai o server (khong-du-tien-cho) ngay ca khi vi local van du
## (double-spend); quyet toan khi nguoi thang tieu mat tien sau khi
## dat gia — nguoi ban chi nhan 95% cua so THUC TRA, phi tinh tren
## so thuc tra, short_money ghi ro; thieu mon o nguoi ban luc chot
## thi HUY giao dich (hoan tien nguoi thang, khong ai nhan gi);
## chan mo phien ban mon khong co trong ledger o server;
## data()/from_data() giu khoi ledger, khoi ledger ban thi bo khoi,
## reset_state xoa moc sync. Dong phien bang white-box (doi
## ends_at_ms ve qua khu roi poll) de khoi cho 30 giay wall.
## In "G4 ONLINE LEDGER TEST: n/n PASS".

const TEST_PORT := 18772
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
var _auction1_id := ""
var _auction2_id := ""
var _auction3_id := ""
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


func _ledger_reserved(player_id: String) -> int:
	return int((_ledger_of(player_id)).get("reserved", -1))


func _ledger_items(player_id: String) -> Dictionary:
	var e := _ledger_of(player_id)
	var items: Variant = e.get("items", {})
	if items is Dictionary:
		return items
	return {}


func _find_auction_in(list: Array, aid: String) -> Dictionary:
	for item in list:
		if item is Dictionary and String(item.get("auction_id", "")) == aid:
			return item
	return {}


func _find_closed(log: Array, aid: String) -> Dictionary:
	for item in log:
		if item is Dictionary and String(item.get("auction_id", "")) == aid:
			return item
	return {}


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	# Unit: hang so so cai + phi san 5% (da chot).
	_check("server: LEDGER_MAX_ITEMS 512", PxbServer.LEDGER_MAX_ITEMS == 512)
	_check("server: LEDGER_MAX_PLAYERS 256", PxbServer.LEDGER_MAX_PLAYERS == 256)
	_check("client: debounce sync 500ms", PxbOnline.WS_LEDGER_SYNC_DEBOUNCE_MS == 500)
	_check("client: toi da 512 mon / lan sync", PxbOnline.WS_LEDGER_MAX_ITEMS == 512)
	_check("phi 5%: 500.000 -> 475.000", PxbEconomy.auction_seller_receives(500000) == 475000)
	_check("phi 5%: 1.600.000 -> 1.520.000", PxbEconomy.auction_seller_receives(1600000) == 1520000)
	_server = PxbServer.new()
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18772", bool(r.get("ok", false)), str(r))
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
	_cc.trade_inventory = _inv_c
	_cc.trade_economy = _eco_c
	# A: com-tam x2 + ao-mua x1 + 5 trieu; B: 2 trieu, tui trong;
	# C: sach x1 + 3 trieu.
	_inv_a.add("com-tam", 2)
	_inv_a.add("ao-mua", 1)
	_eco_a.money = 5000000
	_eco_b.money = 2000000
	_inv_c.add("sach", 1)
	_eco_c.money = 3000000
	_check("A co 2 com-tam + 1 ao-mua luc dau", _inv_a.count("com-tam") == 2 and _inv_a.count("ao-mua") == 1)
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
			_phase6(now)
		7:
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
			# Cho auto-sync len server (welcome + _process).
			if _server.ledger.size() < 3:
				return
			_check("server ledger co 3 nguoi choi", _server.ledger.size() == 3)
			_check("ledger A: 5 trieu", _ledger_money("player-a") == 5000000)
			_check("ledger A: com-tam 2 + ao-mua 1", int(_ledger_items("player-a").get("com-tam", -1)) == 2 and int(_ledger_items("player-a").get("ao-mua", -1)) == 1)
			_check("ledger B: 2 trieu, tui trong", _ledger_money("player-b") == 2000000 and (_ledger_items("player-b") as Dictionary).is_empty())
			_check("ledger C: 3 trieu + sach 1", _ledger_money("player-c") == 3000000 and int(_ledger_items("player-c").get("sach", -1)) == 1)
			_check("ledger moi reserved 0", _ledger_reserved("player-a") == 0 and _ledger_reserved("player-b") == 0 and _ledger_reserved("player-c") == 0)
			_mark_dropped = int(_server.dropped_packets)
			# Goi sync ban: money am thi bo ca goi.
			_check("gui goi sync money am", _send_raw(_cb, {"type": "ledger_sync", "money": -5, "items": {}}))
			_step = 2
			_wait_until_ms = now + 400
		2:
			if now < _wait_until_ms:
				return
			_check("goi sync money am bi bo (dropped +1)", int(_server.dropped_packets) == _mark_dropped + 1)
			_check("ledger B khong doi sau goi ban", _ledger_money("player-b") == 2000000)
			_mark_dropped = int(_server.dropped_packets)
			# Mon sai (count am) thi bo mon do, giu mon dung.
			_check("gui goi sync 1 mon sai + 1 mon dung", _send_raw(_cb, {"type": "ledger_sync", "money": 2000000, "items": {"com-tam": -1, "sach": 2}}))
			_step = 3
			_wait_until_ms = now + 400
		3:
			if now < _wait_until_ms:
				return
			_check("goi sync co mon sai khong bi dem dropped", int(_server.dropped_packets) == _mark_dropped)
			_check("ledger B giu mon dung (sach 2), bo mon sai", int(_ledger_items("player-b").get("sach", -1)) == 2 and not (_ledger_items("player-b") as Dictionary).has("com-tam"))
			# Sync lai dung (tu client) de khoi phuc ledger B.
			var res: Dictionary = _cb.send_ws_ledger_sync()
			_check("B sync lai ok", bool(res.get("ok", false)), str(res))
			_step = 4
			_wait_until_ms = now + 400
		4:
			if now < _wait_until_ms:
				return
			_check("ledger B khoi phuc tui trong", (_ledger_items("player-b") as Dictionary).is_empty())
			_phase = 1
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _ca.send_ws_auction_create("com-tam", 1000000, 30)
			_check("A mo phien com-tam 1 trieu / 30s ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_auctions.is_empty() or _cb.ws_auctions.is_empty() or _cc.ws_auctions.is_empty():
				return
			_auction1_id = String((_ca.ws_auctions[0] as Dictionary).get("auction_id", ""))
			_check("phien 1 co auction_id", not _auction1_id.is_empty())
			var res: Dictionary = _cb.send_ws_auction_bid(_auction1_id, 1000000)
			_check("B dau 1 trieu ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			var a := _find_auction_in(_ca.ws_auctions, _auction1_id)
			if a.is_empty() or int(a.get("current_bid", -1)) != 1000000:
				return
			_check("gia hien tai len 1 trieu", int((_cb.ws_auctions[0] as Dictionary).get("current_bid", -1)) == 1000000)
			_check("server giu ho B 1 trieu", _ledger_reserved("player-b") == 1000000)
			var res: Dictionary = _cc.send_ws_auction_bid(_auction1_id, 1200000)
			_check("C dau 1,2 trieu (vuot gia B) ok", bool(res.get("ok", false)), str(res))
			_step = 3
		3:
			var a := _find_auction_in(_ca.ws_auctions, _auction1_id)
			if a.is_empty() or int(a.get("current_bid", -1)) != 1200000:
				return
			_check("gia hien tai len 1,2 trieu", int(a.get("current_bid", -1)) == 1200000)
			_check("server giai phong giu ho cua B", _ledger_reserved("player-b") == 0)
			_check("server giu ho C 1,2 trieu", _ledger_reserved("player-c") == 1200000)
			var res: Dictionary = _cb.send_ws_auction_bid(_auction1_id, 1500000)
			_check("B dau 1,5 trieu (vuot gia C) ok", bool(res.get("ok", false)), str(res))
			_step = 4
		4:
			var a := _find_auction_in(_ca.ws_auctions, _auction1_id)
			if a.is_empty() or int(a.get("current_bid", -1)) != 1500000:
				return
			_check("gia hien tai len 1,5 trieu", int(a.get("current_bid", -1)) == 1500000)
			_check("server giai phong giu ho cua C", _ledger_reserved("player-c") == 0)
			_check("server giu ho B 1,5 trieu", _ledger_reserved("player-b") == 1500000)
			# B tu nang gia cua chinh minh: tien giu ho cu dung lai
			# duoc — kha nang = 2 trieu - 1,5 trieu + 1,5 trieu.
			var res: Dictionary = _cb.send_ws_auction_bid(_auction1_id, 1600000)
			_check("B tu nang gia len 1,6 trieu ok (dung lai tien giu ho)", bool(res.get("ok", false)), str(res))
			_step = 5
		5:
			var a := _find_auction_in(_ca.ws_auctions, _auction1_id)
			if a.is_empty() or int(a.get("current_bid", -1)) != 1600000:
				return
			_check("gia hien tai len 1,6 trieu", int(a.get("current_bid", -1)) == 1600000)
			_check("server giu ho B len 1,6 trieu", _ledger_reserved("player-b") == 1600000)
			_check("B chi con kha nang 400k (2 trieu - 1,6 trieu giu ho)", _ledger_money("player-b") - _ledger_reserved("player-b") == 400000)
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _cc.send_ws_auction_create("sach", 300000, 30)
			_check("C mo phien sach 300.000 / 30s ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_auctions.size() < 2:
				return
			for item in _ca.ws_auctions:
				if item is Dictionary and String(item.get("seller_player_id", "")) == "player-c":
					_auction2_id = String(item.get("auction_id", ""))
			_check("phien 2 (sach) co auction_id", not _auction2_id.is_empty())
			_check("server dem 2 phien mo", int(_server.data().get("auction_open", -1)) == 2)
			# B chi con kha nang 400k (1,6 trieu dang giu ho o
			# phien 1) — dau phien sach 600k thi client cho qua
			# (600k <= vi local 2 trieu) nhung server phai chan.
			_cb.ws_last_auction_error = ""
			var res: Dictionary = _cb.send_ws_auction_bid(_auction2_id, 600000)
			_check("B dau phien sach 600k (client gui duoc)", bool(res.get("ok", false)), str(res))
			_step = 2
			_wait_until_ms = now + 1500
		2:
			if _cb.ws_last_auction_error.is_empty() and now < _wait_until_ms:
				return
			_check("server chan dat gia vuot kha nang con lai", _cb.ws_last_auction_error == "khong-du-tien-cho", _cb.ws_last_auction_error)
			var a := _find_auction_in(_ca.ws_auctions, _auction2_id)
			_check("phien sach van 0 sau khi chan", not a.is_empty() and int(a.get("current_bid", -1)) == 0)
			_check("server van giu ho B 1,6 trieu", _ledger_reserved("player-b") == 1600000)
			# B dau dung kha nang con lai 400k thi duoc.
			var res: Dictionary = _cb.send_ws_auction_bid(_auction2_id, 400000)
			_check("B dau phien sach 400k (= dung kha nang con lai) ok", bool(res.get("ok", false)), str(res))
			_step = 3
		3:
			var a := _find_auction_in(_ca.ws_auctions, _auction2_id)
			if a.is_empty() or int(a.get("current_bid", -1)) != 400000:
				return
			_check("phien sach len 400k", int(a.get("current_bid", -1)) == 400000)
			_check("server giu ho B tong 2 trieu (1,6 trieu + 400k)", _ledger_reserved("player-b") == 2000000)
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase3(now: int) -> void:
	match _step:
		0:
			# RACE (vong 76 — kep tien giu ho): B tieu mat 1,5
			# trieu sau khi dat gia o ca 2 phien (vi local con
			# 500k) — tien gui di da kep theo reserved (2 trieu)
			# nen server KHONG thay 500k: ledger van 2 trieu,
			# quyet toan tra DU hammer (khong con short_money
			# nhu v72). Cho auto-sync chay 1 vong roi moi dong.
			_eco_b.money = 500000
			_step = 1
			_wait_until_ms = now + 1200
		1:
			if now < _wait_until_ms:
				return
			_check("server KHONG nhan 500k (tien gui di da kep theo reserved)", _ledger_money("player-b") == 2000000)
			_check("vi local B van 500k (chi ledger giu 2 trieu)", _eco_b.money == 500000)
			_check("sync giu nguyen reserved 2 trieu cua B", _ledger_reserved("player-b") == 2000000)
			# WHITE-BOX: doi han dong ve qua khu — phien com-tam
			# dong truoc (han som hon), phien sach dong sau.
			var stored1: Dictionary = _server.auctions[_auction1_id]
			stored1["ends_at_ms"] = PxbServer._now_ms() - 2000
			var stored2: Dictionary = _server.auctions[_auction2_id]
			stored2["ends_at_ms"] = PxbServer._now_ms() - 1000
			_step = 2
		2:
			if _ca.ws_auction_log.size() < 2 or _cb.ws_auction_log.size() < 2 or _cc.ws_auction_log.size() < 2:
				return
			var closed1 := _find_closed(_ca.ws_auction_log, _auction1_id)
			var closed2 := _find_closed(_ca.ws_auction_log, _auction2_id)
			_check("phien com-tam da dong", not closed1.is_empty())
			_check("phien sach da dong", not closed2.is_empty())
			_check("phien 1: nguoi thang la player-b", String(closed1.get("winner_player_id", "")) == "player-b")
			_check("phien 1: gia chot 1,6 trieu", int(closed1.get("hammer_price", -1)) == 1600000)
			var led1: Dictionary = closed1.get("ledger", {})
			_check("phien 1 kem khoi ledger", not led1.is_empty())
			# Vong 76: ledger B giu 2 trieu (kep theo reserved) nen
			# tra DU 1,6 trieu, A nhan du 1.520.000, khong con
			# tra 500k / thieu 1,1 trieu nhu v72. O local B chi
			# tra duoc 500k theo vi that (short 1,1 trieu so voi
			# gia chot — giu nguyen).
			_check("phien 1: B tra du 1,6 trieu (ledger du tien)", int(led1.get("winner_paid", -1)) == 1600000)
			_check("phien 1: A nhan du 1.520.000 (95%)", int(led1.get("seller_received", -1)) == 1520000)
			_check("phien 1: phi 80k tren so tra du", int(led1.get("fee_vnd", -1)) == 80000)
			_check("phien 1: khong thieu (short 0)", int(led1.get("short_money", -1)) == 0)
			_check("phien 1: chuyen mon ok", bool(led1.get("item_transferred", false)) and not bool(led1.get("missing_item", true)))
			_check("phien 1 top-level cung la so quyet toan", int(closed1.get("fee_vnd", -1)) == 80000 and int(closed1.get("seller_receives_vnd", -1)) == 1520000)
			_check("phien 2: nguoi thang la player-b", String(closed2.get("winner_player_id", "")) == "player-b")
			_check("phien 2: gia chot 400k", int(closed2.get("hammer_price", -1)) == 400000)
			var led2: Dictionary = closed2.get("ledger", {})
			_check("phien 2 kem khoi ledger", not led2.is_empty())
			# Phien 2 cung tra du 400k (ledger con 400k sau khi
			# tra phien 1), C nhan du 380k.
			_check("phien 2: B tra du 400k", int(led2.get("winner_paid", -1)) == 400000)
			_check("phien 2: C nhan du 380k (95%)", int(led2.get("seller_received", -1)) == 380000)
			_check("phien 2: phi 20k, thieu 0", int(led2.get("fee_vnd", -1)) == 20000 and int(led2.get("short_money", -1)) == 0)
			_check("phien 2: chuyen mon ok", bool(led2.get("item_transferred", false)) and not bool(led2.get("missing_item", true)))
			_check("phien 2 top-level cung la so quyet toan", int(closed2.get("fee_vnd", -1)) == 20000 and int(closed2.get("seller_receives_vnd", -1)) == 380000)
			var apply_a1: Dictionary = closed1.get("apply", {})
			var closed1_b := _find_closed(_cb.ws_auction_log, _auction1_id)
			var apply_b1: Dictionary = closed1_b.get("apply", {})
			var closed2_b := _find_closed(_cb.ws_auction_log, _auction2_id)
			var apply_b2: Dictionary = closed2_b.get("apply", {})
			var closed2_c := _find_closed(_cc.ws_auction_log, _auction2_id)
			var apply_c2: Dictionary = closed2_c.get("apply", {})
			_check("A ap phien 1 thanh cong, vai seller", bool(apply_a1.get("applied", false)) and String(apply_a1.get("role", "")) == "seller")
			_check("B ap phien 1: tra 500k theo vi local, thieu 1,1 trieu so voi gia chot", bool(apply_b1.get("applied", false)) and int(apply_b1.get("money_given", -1)) == 500000 and int(apply_b1.get("short_money", -1)) == 1100000)
			_check("B ap phien 2 thanh cong, vai winner", bool(apply_b2.get("applied", false)) and String(apply_b2.get("role", "")) == "winner")
			_check("B ap phien 2: tra 0, thieu 400k so voi gia chot", int(apply_b2.get("money_given", -1)) == 0 and int(apply_b2.get("short_money", -1)) == 400000)
			_check("C ap phien 2: ban sach nhan du 380k", bool(apply_c2.get("applied", false)) and int(apply_c2.get("money_received", -1)) == 380000)
			_check("A con 1 com-tam, nhan 1.520.000", _inv_a.count("com-tam") == 1 and _eco_a.money == 6520000)
			_check("C het sach, nhan 380k", _inv_c.count("sach") == 0 and _eco_c.money == 3380000)
			_check("B tra 500k phien 1 + 0 phien 2, vi ve 0", _eco_b.money == 0)
			_check("B co 1 com-tam (thang phien 1) + 1 sach (thang phien 2)", _inv_b.count("com-tam") == 1 and _inv_b.count("sach") == 1)
			_check("server het phien mo", int(_server.data().get("auction_open", -1)) == 0)
			_check("server dem 2 phien da dong", int(_server.data().get("auction_closed_count", -1)) == 2)
			_check("server giai phong het reserved cua B", _ledger_reserved("player-b") == 0)
			_check("server ledger B: 0 dong", _ledger_money("player-b") == 0)
			_check("server ledger A: 6.520.000", _ledger_money("player-a") == 6520000)
			_check("server ledger C: 3.380.000", _ledger_money("player-c") == 3380000)
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase4(now: int) -> void:
	match _step:
		0:
			# A mo phien ao-mua; C dau gia; A dung mat ao-mua truoc
			# khi dong phien -> giao dich phai HUY (hoan tien C).
			var res: Dictionary = _ca.send_ws_auction_create("ao-mua", 500000, 30)
			_check("A mo phien ao-mua 500.000 / 30s ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ca.ws_auctions.is_empty():
				return
			_auction3_id = String((_ca.ws_auctions[0] as Dictionary).get("auction_id", ""))
			_check("phien 3 co auction_id", not _auction3_id.is_empty())
			var res: Dictionary = _cc.send_ws_auction_bid(_auction3_id, 500000)
			_check("C dau phien ao-mua 500k ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			var a := _find_auction_in(_ca.ws_auctions, _auction3_id)
			if a.is_empty() or int(a.get("current_bid", -1)) != 500000:
				return
			_check("phien 3 len 500k", int(a.get("current_bid", -1)) == 500000)
			_check("server giu ho C 500k", _ledger_reserved("player-c") == 500000)
			_check("A dung mat ao-mua truoc khi chot", _inv_a.remove("ao-mua", 1))
			_step = 3
		3:
			# Vong 76: kep mon — A dung mat ao-mua o local nhung
			# phien dang mo nen server GIU ao-mua trong ledger
			# (khong ve 0 nhu v72) -> giao dich KHONG huy nua, A
			# ap tung phan o local (thieu mon) nhung van nhan
			# tien; C tra du + nhan mon.
			var ack_a: Dictionary = _ca.ws_last_ledger_ack
			if int((ack_a.get("clamped_items", {}) as Dictionary).get("ao-mua", -1)) != 1:
				return
			_check("server giu ao-mua trong ledger (kep mon, khong ve 0)", int(_ledger_items("player-a").get("ao-mua", -1)) == 1)
			_check("ack kep mon ao-mua = 1", int((ack_a.get("clamped_items", {}) as Dictionary).get("ao-mua", -1)) == 1)
			var stored: Dictionary = _server.auctions[_auction3_id]
			stored["ends_at_ms"] = PxbServer._now_ms() - 1000
			_step = 4
		4:
			if _ca.ws_auction_log.size() < 3:
				return
			var closed := _find_closed(_ca.ws_auction_log, _auction3_id)
			_check("phien 3 da dong", not closed.is_empty())
			_check("phien 3: nguoi thang la player-c", String(closed.get("winner_player_id", "")) == "player-c")
			var led: Dictionary = closed.get("ledger", {})
			_check("phien 3 kem khoi ledger", not led.is_empty())
			_check("phien 3: KHONG huy — winner_paid 500k", int(led.get("winner_paid", -1)) == 500000)
			_check("phien 3: KHONG huy — seller_received 475k", int(led.get("seller_received", -1)) == 475000)
			_check("phien 3: KHONG huy — fee 25k, short 0", int(led.get("fee_vnd", -1)) == 25000 and int(led.get("short_money", -1)) == 0)
			_check("phien 3: chuyen mon ok, khong missing_item", bool(led.get("item_transferred", false)) and not bool(led.get("missing_item", true)))
			_check("phien 3 top-level fee/receives 25k/475k", int(closed.get("fee_vnd", -1)) == 25000 and int(closed.get("seller_receives_vnd", -1)) == 475000)
			var apply_a: Dictionary = closed.get("apply", {})
			var closed_c := _find_closed(_cc.ws_auction_log, _auction3_id)
			var apply_c: Dictionary = closed_c.get("apply", {})
			_check("A ap phien 3: thieu mon o local nhung van nhan 475k", bool(apply_a.get("applied", false)) and bool(apply_a.get("missing_item", false)) and int(apply_a.get("money_received", -1)) == 475000)
			_check("C ap phien 3: tra 500k, nhan ao-mua", bool(apply_c.get("applied", false)) and int(apply_c.get("money_given", -1)) == 500000 and _inv_c.count("ao-mua") == 1)
			_check("vi A len 6.995.000 (6,52 trieu + 475k)", _eco_a.money == 6995000)
			_check("vi C ve 2.880.000 (3,38 trieu - 500k)", _eco_c.money == 2880000)
			_check("server giai phong reserved cua C", _ledger_reserved("player-c") == 0)
			_check("server ledger C 2.880.000, co ao-mua 1", _ledger_money("player-c") == 2880000 and int(_ledger_items("player-c").get("ao-mua", -1)) == 1)
			_check("server ledger A 6.995.000, het ao-mua", _ledger_money("player-a") == 6995000 and int(_ledger_items("player-a").get("ao-mua", -1)) == 0)
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase5(now: int) -> void:
	match _step:
		0:
			# Server chan mo phien ban mon khong co trong ledger:
			# gui goi tho (qua mat chan client) — A het ao-mua.
			_ca.ws_last_auction_error = ""
			_check("gui goi tho mo phien ao-mua", _send_raw(_ca, {"type": "auction_create", "item_id": "ao-mua", "start_price": 500000, "duration_s": 30}))
			_step = 1
			_wait_until_ms = now + 1500
		1:
			if _ca.ws_last_auction_error.is_empty() and now < _wait_until_ms:
				return
			_check("server chan mo phien ban mon khong co trong ledger", _ca.ws_last_auction_error == "khong-du-do-cho", _ca.ws_last_auction_error)
			_check("server van 0 phien mo", int(_server.data().get("auction_open", -1)) == 0)
			_check("server dem 3 phien da dong", int(_server.data().get("auction_closed_count", -1)) == 3)
			_phase = 6
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase6(now: int) -> void:
	match _step:
		0:
			# data()/from_data(): giu log 3 phien + khoi ledger.
			var d := _ca.data()
			_check("data giu log 3 phien da dong", (d.get("ws_auction_log", []) as Array).size() == 3)
			var d2 := PxbOnline.new()
			d2.from_data(d)
			_check("from_data khoi phuc log 3 phien", d2.ws_auction_log.size() == 3)
			var led0: Dictionary = (d2.ws_auction_log[0] as Dictionary).get("ledger", {})
			_check("from_data giu khoi ledger phien 1 (tra du 1,6 trieu, khong thieu)", int(led0.get("winner_paid", -1)) == 1600000 and int(led0.get("short_money", -1)) == 0)
			var led1: Dictionary = (d2.ws_auction_log[1] as Dictionary).get("ledger", {})
			_check("from_data giu khoi ledger phien 2 (tra du 400k, khong thieu)", int(led1.get("winner_paid", -1)) == 400000 and int(led1.get("short_money", -1)) == 0)
			_check("log sau load khong giu ket qua ap", not (d2.ws_auction_log[0] as Dictionary).has("apply"))
			# Khoi ledger ban (phi khong khop paid - received) thi
			# bo khoi, giu phien.
			var dirty: Dictionary = d.duplicate(true)
			var dirty_log: Array = dirty.get("ws_auction_log", [])
			dirty_log.append({
				"auction_id": "auc-ban", "seller_player_id": "player-a",
				"item_id": "com-tam", "start_price": 1000000,
				"current_bid": 1000000, "current_bidder_player_id": "player-b",
				"created_at_ms": 1, "ends_at_ms": 2,
				"winner_player_id": "player-b", "hammer_price": 1000000,
				"fee_vnd": 50000, "seller_receives_vnd": 950000,
				"closed_at_ms": 3,
				"ledger": {"winner_paid": 500000, "seller_received": 475000,
					"fee_vnd": 999999, "short_money": 500000,
					"missing_item": false, "item_transferred": true}})
			dirty["ws_auction_log"] = dirty_log
			var d3 := PxbOnline.new()
			d3.from_data(dirty)
			_check("from_data giu phien co khoi ledger ban", d3.ws_auction_log.size() == 4)
			_check("from_data bo khoi ledger ban, giu phien", not (d3.ws_auction_log[3] as Dictionary).has("ledger"))
			d2.free()
			d3.free()
			_step = 1
			_wait_until_ms = now + 200
		1:
			if now < _wait_until_ms:
				return
			# reset_state xoa log + moc sync (client ngat WS).
			_ca.reset_state()
			_check("reset_state xoa log dau gia", _ca.ws_auction_log.is_empty())
			_check("reset_state xoa danh sach da ap", _ca.ws_auctions_applied.is_empty())
			_check("reset_state xoa moc sync ledger", _ca._ws_ledger_last_money == -1)
			_check("reset_state ngat WS", not _ca.is_ws_connected())
			_phase = 7
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _finish() -> void:
	if _finished:
		return
	_finished = true
	print("G4 ONLINE LEDGER TEST: %d/%d PASS" % [_pass, _pass + _fail])
	_server.stop_server()
	quit()
