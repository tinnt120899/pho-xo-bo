extends SceneTree
## G4 R77 SERVER SHOP BUY TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r77_server_shop_buy_test.gd
## Kiem tra vong 77 (G4 §98.5 muc 3 — dong khe ho "mua/ban local
## trong Main chua qua server validate"): server validate mua o cho
## bang dung bang gia PxbEconomy (khong tin gia client) + tru tien
## trong ledger (tien kha dung = money - reserved) + tra
## shop_buy_ack; client gui shop_buy (sync ledger truoc, req_id
## tang dan) + ap ack (tien vao vi da noi, baseline theo ack);
## Main mua qua server khi da noi WS (chi 1 lan cho ack, an nut
## mua trong luc cho, ap delta tien kiem/tieu trong luc cho) +
## roi ve mua local khi offline. Socket that, server PxbServer that
## qua loopback cong 18777, client A tho + client C tho (chua dong
## bo) + scene Main that. In "G4 R77 SERVER SHOP BUY TEST: n/n PASS".

const TEST_PORT := 18777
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
var _cc: PxbOnline = null
var _inv_a: PxbInventory = null
var _eco_a: PxbEconomy = null
var _shop_acks_main := 0
var _last_main_shop_ack := {}
var _shop_acks_a := 0
var _last_a_shop_ack := {}
var _shop_acks_c := 0
var _last_c_shop_ack := {}
var _hold_acks_a := 0
var _last_a_hold_ack := {}
var _req_before := 0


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
	print("G4 R77 SERVER SHOP BUY TEST: %d/%d PASS" % [_pass, _pass + _fail])
	quit(0 if _fail == 0 else 1)


func _on_main_shop_ack(ack: Dictionary) -> void:
	_shop_acks_main += 1
	_last_main_shop_ack = ack


func _on_ca_shop_ack(ack: Dictionary) -> void:
	_shop_acks_a += 1
	_last_a_shop_ack = ack


func _on_cc_shop_ack(ack: Dictionary) -> void:
	_shop_acks_c += 1
	_last_c_shop_ack = ack


func _on_ca_hold_ack(ack: Dictionary) -> void:
	_hold_acks_a += 1
	_last_a_hold_ack = ack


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


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	# Unit thuan (khong can mang): gui khi chua noi + lam sach ack.
	var fresh := PxbOnline.new()
	_check("gui shop_buy khi chua noi -> chua-ket-noi-ws",
		String(fresh.send_ws_shop_buy("ao-dai", 0).get("reason", "")) == "chua-ket-noi-ws")
	_check("clean shop ack: req_id 0 -> bo goi",
		PxbOnline._clean_shop_buy_ack({"req_id": 0, "ok": true, "item_id": "ao-dai",
			"price_paid": 1, "fame_gained": 0, "money": 1, "reserved": 0}).is_empty())
	_check("clean shop ack: ok khong phai bool -> bo goi",
		PxbOnline._clean_shop_buy_ack({"req_id": 1, "ok": "yes", "item_id": "ao-dai",
			"price_paid": 1, "fame_gained": 0, "money": 1, "reserved": 0}).is_empty())
	_check("clean shop ack: money am -> bo goi",
		PxbOnline._clean_shop_buy_ack({"req_id": 1, "ok": true, "item_id": "ao-dai",
			"price_paid": 1, "fame_gained": 0, "money": -1, "reserved": 0}).is_empty())
	_check("clean shop ack: price_paid am -> bo goi",
		PxbOnline._clean_shop_buy_ack({"req_id": 1, "ok": true, "item_id": "ao-dai",
			"price_paid": -1, "fame_gained": 0, "money": 1, "reserved": 0}).is_empty())
	_check("clean shop ack: reserved am -> bo goi",
		PxbOnline._clean_shop_buy_ack({"req_id": 1, "ok": true, "item_id": "ao-dai",
			"price_paid": 1, "fame_gained": 0, "money": 1, "reserved": -1}).is_empty())
	var clean_ack := PxbOnline._clean_shop_buy_ack({"req_id": 7, "ok": true,
		"item_id": "ao-dai", "price_paid": 2000000, "fame_gained": 0,
		"money": 3000000, "reserved": 0, "reason": ""})
	_check("clean shop ack: giu du truong + reason",
		int(clean_ack.get("req_id", -1)) == 7 and bool(clean_ack.get("ok", false))
		and String(clean_ack.get("item_id", "")) == "ao-dai"
		and int(clean_ack.get("price_paid", -1)) == 2000000
		and int(clean_ack.get("money", -1)) == 3000000)
	fresh.free()
	_server = PxbServer.new()
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18777", bool(r.get("ok", false)), str(r))
	# Vong 81: ngay server phai = 3 vi phase 6 dung hold 3->10
	# (server moi mo thi ngay 1 — hold bat dau ngay 3 se la
	# "tu tuong lai" neu khong dat ngay server).
	_server.debug_set_server_day(3)
	var ps: PackedScene = load("res://Main.tscn")
	_main = ps.instantiate()
	root.add_child(_main)
	_ca = PxbOnline.new()
	root.add_child(_ca)
	_cc = PxbOnline.new()
	root.add_child(_cc)
	_inv_a = PxbInventory.new()
	_eco_a = PxbEconomy.new()
	_ca.trade_inventory = _inv_a
	_ca.trade_economy = _eco_a
	# Tat auto-sync o client A + Main de dieu khien thoi diem sync
	# tay (Main thi tat o _phase0 — _ready cua Main chua chay
	# trong _init nen _main.online con null).
	_ca.ws_ledger_auto_sync = false
	_ca.ws_shop_buy_acked.connect(_on_ca_shop_ack)
	_ca.ws_stall_hold_synced.connect(_on_ca_hold_ack)
	_cc.ws_shop_buy_acked.connect(_on_cc_shop_ack)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _finished:
		return
	_frame += 1
	_server.poll()
	_ca.poll_ws()
	_cc.poll_ws()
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


func _phase0(now: int) -> void:
	if _frame < 3:
		return
	match _step:
		0:
			# _ready cua Main da chay (frame >= 3): tat auto-sync
			# cua Main + noi dem ack.
			_main.online.ws_ledger_auto_sync = false
			_main.online.ws_shop_buy_acked.connect(_on_main_shop_ack)
			_check("seed tui A: com-tam x3", _inv_a.add("com-tam", 3))
			_eco_a.money = 5000000
			_main.jobs.gold = 1000000000
			_main.economy.money = 1000000000
			var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-a", "An", "mat-khau-test")
			_check("client A noi WS cong 18777", bool(ra.get("ok", false)), str(ra))
			var rm: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-main", "Mình", "mat-khau-test")
			_check("Main noi WS cong 18777", bool(rm.get("ok", false)), str(rm))
			_step = 1
		1:
			if not (_ca.is_ws_connected() and _main.online.is_ws_connected()):
				return
			if _server.ledger.size() < 2:
				return
			_check("2 client deu hello + welcome", _ca.ws_players.size() == 2 and _main.online.ws_players.size() == 2)
			_check("ledger A: 5 trieu + com-tam 3", _ledger_money("player-a") == 5000000 and int((_ledger_of("player-a").get("items", {}) as Dictionary).get("com-tam", -1)) == 3)
			_check("ledger Main: 1 ti, tui trong", _ledger_money("player-main") == 1000000000 and (_ledger_of("player-main").get("items", {}) as Dictionary).is_empty())
			_check("Main da nhan ack dau (baseline theo ack)", _main.online._ws_ledger_last_money == 1000000000)
			_phase = 1
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (1) Mua ok qua Main: chung-cu-mini 800 trieu (House -> fame
# +50) — Main tra cho-may-chu + pending, ack ok ve thi ap vao
# vi/owned/fame, server tru tien trong ledger + ghi shop_log.
func _phase1(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _main.buy_item("chung-cu-mini")
			_check("Main mua chung-cu-mini -> cho-may-chu + pending",
				String(res.get("reason", "")) == "cho-may-chu" and bool(res.get("pending", false)), str(res))
			_check("Main co 1 lan mua dang cho", not _main._pending_shop_buy.is_empty()
				and int(_main._pending_shop_buy.get("req_id", 0)) == 1)
			_check("vi local chua tru khi chua co ack", _main.jobs.gold == 1000000000)
			_check("owned chua co chung-cu-mini khi chua co ack", not _main.economy.owned.has("chung-cu-mini"))
			_step = 1
		1:
			if _shop_acks_main < 1:
				return
			var ack := _last_main_shop_ack
			_check("ack ok + dung req_id", bool(ack.get("ok", false)) and int(ack.get("req_id", -1)) == 1, str(ack))
			_check("ack price_paid 800 trieu", int(ack.get("price_paid", -1)) == 800000000)
			_check("ack fame_gained 50 (nha)", int(ack.get("fame_gained", -1)) == 50)
			_check("ack money 200 trieu (server sau khi tru)", int(ack.get("money", -1)) == 200000000)
			_check("Main vi ve 200 trieu", _main.jobs.gold == 200000000 and _main.economy.money == 200000000)
			_check("Main owned co chung-cu-mini", _main.economy.owned.has("chung-cu-mini"))
			_check("Main fame +50", _main.fame == 50)
			_check("server ledger Main 200 trieu", _ledger_money("player-main") == 200000000)
			_check("server shop_log ghi 1 lan mua", _server.shop_log.size() == 1
				and String((_server.shop_log[0] as Dictionary).get("item_id", "")) == "chung-cu-mini"
				and int((_server.shop_log[0] as Dictionary).get("price_paid", -1)) == 800000000)
			_check("pending da xoa sau ack", _main._pending_shop_buy.is_empty())
			_check("Main toast bao da mua qua may chu",
				String(_main._toast.text).begins_with("Đã mua Chung cư mini")
				and String(_main._toast.text).contains("800.000.000"))
			_check("baseline Main theo ack mua (200 trieu)", _main.online._ws_ledger_last_money == 200000000)
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (2) Delta trong luc cho ack: mua ao-dai 2 trieu, ngay sau khi
# gui thi vi local +100k (kiem them) — ack ve thi vi =
# tien server + 100k, khong mat so kiem them.
func _phase2(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _main.buy_item("ao-dai")
			_check("Main mua ao-dai -> cho-may-chu", String(res.get("reason", "")) == "cho-may-chu", str(res))
			_main.jobs.gold += 100000
			_check("vi local +100k trong luc cho ack", _main.jobs.gold == 200100000)
			_step = 1
		1:
			if _shop_acks_main < 2:
				return
			var ack := _last_main_shop_ack
			_check("ack ok ao-dai gia 2 trieu", bool(ack.get("ok", false)) and int(ack.get("price_paid", -1)) == 2000000, str(ack))
			_check("ack money server 198 trieu", int(ack.get("money", -1)) == 198000000)
			_check("Main vi = 198 trieu + 100k kiem them", _main.jobs.gold == 198100000)
			_check("Main owned co ao-dai", _main.economy.owned.has("ao-dai"))
			_check("Main fame van 50 (ao-dai khong +fame)", _main.fame == 50)
			_check("server ledger Main 198 trieu", _ledger_money("player-main") == 198000000)
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (3) Mua khong du tien: nha-pho-nho 3 ti — ack ok=false
# khong-du-tien, vi/owned khong doi, pending xoa.
func _phase3(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _main.buy_item("nha-pho-nho")
			_check("Main mua nha-pho-nho 3 ti -> cho-may-chu", String(res.get("reason", "")) == "cho-may-chu", str(res))
			_step = 1
		1:
			if _shop_acks_main < 3:
				return
			var ack := _last_main_shop_ack
			_check("ack khong-du-tien", not bool(ack.get("ok", true)) and String(ack.get("reason", "")) == "khong-du-tien", str(ack))
			_check("ack money 198,1 trieu (pre-sync da day 100k kiem them len server, khong tru)",
				int(ack.get("money", -1)) == 198100000)
			_check("Main vi khong doi 198,1 trieu", _main.jobs.gold == 198100000)
			_check("Main owned khong co nha-pho-nho", not _main.economy.owned.has("nha-pho-nho"))
			_check("pending da xoa sau ack loi", _main._pending_shop_buy.is_empty())
			_check("Main toast bao may chu khong du tien",
				String(_main._toast.text).contains("không đủ tiền"))
			_check("server shop_log van 2 (khong ghi lan loi)", _server.shop_log.size() == 2)
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS

# (4) Client A: validate o client (discount 99 bi chan, khong
# gui) + mon khong co tren server (ack khong-co-mon, tien khong
# doi).
func _phase4(now: int) -> void:
	match _step:
		0:
			var before := _ca.ws_shop_req_id
			var res: Dictionary = _ca.send_ws_shop_buy("ao-dai", 99)
			_check("A gui discount 99 -> gia-khong-hop-le, khong gui",
				String(res.get("reason", "")) == "gia-khong-hop-le", str(res))
			_check("req_id khong tang khi gui loi", _ca.ws_shop_req_id == before)
			var res2: Dictionary = _ca.send_ws_shop_buy("khong-co-mon-nay", 0)
			_check("A gui mon la -> ok:true (server moi tra loi)", bool(res2.get("ok", false)), str(res2))
			_step = 1
		1:
			if _shop_acks_a < 1:
				return
			var ack := _last_a_shop_ack
			_check("ack khong-co-mon", not bool(ack.get("ok", true)) and String(ack.get("reason", "")) == "khong-co-mon", str(ack))
			_check("ledger A van 5 trieu (khong tru)", _ledger_money("player-a") == 5000000)
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (5) Client C chua dong bo ledger: hello xong nhung khong sync
# (khong noi tui/vi) -> shop_buy bi server tu choi
# chua-dong-bo-so-cai.
func _phase5(now: int) -> void:
	match _step:
		0:
			var rc: Dictionary = _cc.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-c", "Chi", "mat-khau-test")
			_check("client C noi WS cong 18777", bool(rc.get("ok", false)), str(rc))
			_step = 1
		1:
			if not _cc.is_ws_connected():
				return
			_check("C chua co entry ledger (chua sync)", _ledger_of("player-c").is_empty())
			var res: Dictionary = _cc.send_ws_shop_buy("ao-dai", 0)
			_check("C gui shop_buy duoc (khong can noi tui/vi)", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _shop_acks_c < 1:
				return
			var ack := _last_c_shop_ack
			_check("ack chua-dong-bo-so-cai", not bool(ack.get("ok", true)) and String(ack.get("reason", "")) == "chua-dong-bo-so-cai", str(ack))
			_check("C van chua co entry ledger", _ledger_of("player-c").is_empty())
			_phase = 6
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (6) Giam gia qua server: A dong bo hold truoc (vong 80 —
# server chi giam khi co hold con han trong so holds), roi mua
# ao-dai giam 10% (1,8 trieu); phong-tro giam 10% nhung KHONG
# duoc giam (van 2 trieu); server kep discount > 50 (gui tho
# req_id 777).
func _phase6(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _ca.send_ws_stall_hold_sync("sap-cho-dau-moi", 3, 10, 3)
			_check("A dong bo hold truoc khi mua giam -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _hold_acks_a < 1:
				return
			_check("ack hold ok + discount 10", bool(_last_a_hold_ack.get("ok", false))
				and int(_last_a_hold_ack.get("discount_percent", -1)) == 10, str(_last_a_hold_ack))
			var res: Dictionary = _ca.send_ws_shop_buy("ao-dai", 10)
			_check("A mua ao-dai giam 10% -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _shop_acks_a < 2:
				return
			var ack := _last_a_shop_ack
			_check("ack ok ao-dai gia si 1,8 trieu", bool(ack.get("ok", false)) and int(ack.get("price_paid", -1)) == 1800000, str(ack))
			_check("ack discount_applied 10 (server xac nhan hold)",
				int(ack.get("discount_applied", -1)) == 10, str(ack))
			_check("ledger A 5 trieu -> 3,2 trieu", _ledger_money("player-a") == 3200000)
			_check("vi A ap theo ack (3,2 trieu)", _eco_a.money == 3200000)
			var res: Dictionary = _ca.send_ws_shop_buy("phong-tro", 10)
			_check("A mua phong-tro giam 10% -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 3
		3:
			if _shop_acks_a < 3:
				return
			var ack2 := _last_a_shop_ack
			_check("ack ok phong-tro van gia day 2 trieu (khong giam thue)",
				bool(ack2.get("ok", false)) and int(ack2.get("price_paid", -1)) == 2000000, str(ack2))
			_check("ack phong-tro discount_applied 0",
				int(ack2.get("discount_applied", -1)) == 0, str(ack2))
			_check("ledger A 3,2 trieu -> 1,2 trieu", _ledger_money("player-a") == 1200000)
			# Server kep discount > 50: chen pending gia roi gui
			# tho (giong white-box dong phien o vong 72).
			_ca._ws_shop_pending[777] = {"item_id": "ao-dai", "discount_percent": 51}
			_check("gui tho shop_buy discount 51",
				_send_raw(_ca, {"type": "shop_buy", "item_id": "ao-dai", "discount_percent": 51, "req_id": 777}))
			_step = 4
		4:
			if _shop_acks_a < 4:
				return
			var ack3 := _last_a_shop_ack
			_check("ack gia-khong-hop-le (discount 51)", not bool(ack3.get("ok", true))
				and String(ack3.get("reason", "")) == "gia-khong-hop-le" and int(ack3.get("req_id", -1)) == 777, str(ack3))
			_check("ledger A van 1,2 trieu (khong tru)", _ledger_money("player-a") == 1200000)
			_phase = 7
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (7) Tien giu ho: set reserved 150 trieu (white-box) — mua
# o-to-cu 400 trieu bi tu choi (kha dung 48,1 trieu), mua ao-dai
# 2 trieu van duoc.
func _phase7(now: int) -> void:
	match _step:
		0:
			var entry: Dictionary = _server.ledger["player-main"]
			entry["reserved"] = 150000000
			_server.ledger["player-main"] = entry
			_check("set reserved Main 150 trieu", _ledger_reserved("player-main") == 150000000)
			var res: Dictionary = _main.buy_item("o-to-cu")
			_check("Main mua o-to-cu 400 trieu -> cho-may-chu", String(res.get("reason", "")) == "cho-may-chu", str(res))
			_step = 1
		1:
			if _shop_acks_main < 4:
				return
			var ack := _last_main_shop_ack
			_check("ack khong-du-tien (tien giu ho 150 trieu)", not bool(ack.get("ok", true))
				and String(ack.get("reason", "")) == "khong-du-tien", str(ack))
			_check("Main vi khong doi 198,1 trieu", _main.jobs.gold == 198100000)
			var res2: Dictionary = _main.buy_item("ao-dai")
			_check("Main mua ao-dai 2 trieu (trong kha dung) -> cho-may-chu",
				String(res2.get("reason", "")) == "cho-may-chu", str(res2))
			_step = 2
		2:
			if _shop_acks_main < 5:
				return
			var ack2 := _last_main_shop_ack
			_check("ack ok ao-dai 2 trieu", bool(ack2.get("ok", false)) and int(ack2.get("price_paid", -1)) == 2000000, str(ack2))
			_check("Main vi ve 196,1 trieu", _main.jobs.gold == 196100000)
			_check("server ledger Main 196,1 trieu", _ledger_money("player-main") == 196100000)
			var entry2: Dictionary = _server.ledger["player-main"]
			entry2["reserved"] = 0
			_server.ledger["player-main"] = entry2
			_check("xoa reserved Main ve 0", _ledger_reserved("player-main") == 0)
			_phase = 8
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (8) Chi 1 lan mua cho + mat ket noi xoa pending + mua offline
# roi ve local nhu cu.
func _phase8(now: int) -> void:
	match _step:
		0:
			_req_before = _main.online.ws_shop_req_id
			var res: Dictionary = _main.buy_item("ao-dai")
			_check("Main mua ao-dai -> cho-may-chu", String(res.get("reason", "")) == "cho-may-chu", str(res))
			var res2: Dictionary = _main.buy_item("bo-cong-so")
			_check("mua chen khi dang cho -> dang-cho-may-chu",
				String(res2.get("reason", "")) == "dang-cho-may-chu", str(res2))
			_check("req_id khong tang khi mua chen", _main.online.ws_shop_req_id == _req_before + 1)
			_step = 1
		1:
			if _shop_acks_main < 6:
				return
			var ack := _last_main_shop_ack
			_check("ack ok ao-dai lan 3", bool(ack.get("ok", false)), str(ack))
			_check("Main vi ve 194,1 trieu", _main.jobs.gold == 194100000)
			_check("Main owned ao-dai x3 (khong them bo-cong-so)",
				_main.economy.owned_count("ao-dai") == 3 and not _main.economy.owned.has("bo-cong-so"))
			# Mat ket noi khi dang cho: chen pending gia roi goi
			# truc tiep handler trang thai (white-box, xac dinh).
			_main._pending_shop_buy = {"req_id": 999, "item_id": "ao-dai",
				"discount_percent": 0, "money_at_send": 194100000}
			_main._on_ws_status_changed(false)
			_check("mat ket noi xoa pending", _main._pending_shop_buy.is_empty())
			_check("toast bao mat ket noi + mua lai",
				String(_main._toast.text).contains("Mất kết nối"))
			_step = 2
		2:
			_main.online.disconnect_ws()
			_step = 3
		3:
			if _main.online.is_ws_connected():
				return
			_check("Main da ngat WS", not _main.online.is_ws_connected())
			var res: Dictionary = _main.buy_item("ao-dai")
			_check("offline mua ao-dai -> local ok", bool(res.get("ok", false))
				and String(res.get("reason", "")) == "", str(res))
			_check("offline vi ve 192,1 trieu", _main.jobs.gold == 192100000)
			_check("offline owned ao-dai x4", _main.economy.owned_count("ao-dai") == 4)
			_check("offline khong tao pending moi", _main._pending_shop_buy.is_empty())
			_phase = 9
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (9) reset_state xoa pending + dem req_id; xong.
func _phase9(now: int) -> void:
	match _step:
		0:
			_main.online.reset_state()
			_check("reset_state Main: pending rong", _main.online._ws_shop_pending.is_empty())
			_check("reset_state Main: req_id ve 0", _main.online.ws_shop_req_id == 0)
			_ca.reset_state()
			_check("reset_state A: pending rong", _ca._ws_shop_pending.is_empty())
			_check("reset_state A: req_id ve 0", _ca.ws_shop_req_id == 0)
			_check("server shop_log 6 lan mua thanh cong", _server.shop_log.size() == 6)
			_check("server data() co shop_buy_count 6", int(_server.data().get("shop_buy_count", -1)) == 6)
			_finish()
