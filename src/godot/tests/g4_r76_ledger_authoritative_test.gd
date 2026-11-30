extends SceneTree
## G4 R76 LEDGER AUTHORITATIVE TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r76_ledger_authoritative_test.gd
## Kiem tra vong 76 (G4 §97.5 muc 3 — dong khe ho con lai cua §94.1,
## ap cho ca dau gia VA trade): server kẹp tien/mon khi sync + chong
## ghi de stale (base_money) + tra ledger_sync_ack; client giu so
## server lam chuan (reserved/authoritative/baseline theo ack) + tu
## kep tien gui di; Main chan tieu tien giu ho (mua/gui/hoc phi) +
## ap ack vao vi/tui khi so lech. Socket that, server PxbServer that
## qua loopback cong 18776, client A tho (seller) + scene Main that
## (bidder). Dong phien bang white-box nhu vong 72.
## In "G4 R76 LEDGER AUTHORITATIVE TEST: n/n PASS".

const TEST_PORT := 18776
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
var _inv_a: PxbInventory = null
var _eco_a: PxbEconomy = null
var _acks_a := 0
var _acks_main := 0
var _shop_acks_main76 := 0 # so shop_buy_ack Main da nhan (vong 77: mua qua server)
var _last_main_shop_ack76 := {}
var _auction1_id := ""
var _auction2_id := ""
var _trade_id := ""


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
	print("G4 R76 LEDGER AUTHORITATIVE TEST: %d/%d PASS" % [_pass, _pass + _fail])
	quit(0 if _fail == 0 else 1)


func _on_ca_ack(_ack: Dictionary) -> void:
	_acks_a += 1


func _on_main_ack(_ack: Dictionary) -> void:
	_acks_main += 1


func _on_main_shop_ack76(ack: Dictionary) -> void:
	_shop_acks_main76 += 1
	_last_main_shop_ack76 = ack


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
	# Unit thuan (khong can mang): lam sach ack + tien kha dung.
	var fresh := PxbOnline.new()
	_check("ws_available_money chua noi tui/vi -> -1", fresh.ws_available_money() == -1)
	var f_eco := PxbEconomy.new()
	f_eco.money = 5000000
	var f_inv := PxbInventory.new()
	fresh.trade_economy = f_eco
	fresh.trade_inventory = f_inv
	_check("ws_available_money khong giu ho -> du 5 trieu", fresh.ws_available_money() == 5000000)
	fresh.ws_reserved_money = 1600000
	_check("ws_available_money tru giu ho 1,6 trieu -> 3,4 trieu", fresh.ws_available_money() == 3400000)
	fresh.ws_reserved_money = 9000000
	_check("ws_available_money giu ho vuot vi -> 0 (khong am)", fresh.ws_available_money() == 0)
	fresh.free()
	_check("clean ack: money am -> bo goi",
		PxbOnline._clean_ledger_sync_ack({"money": -5, "items": {}, "reserved": 0}).is_empty())
	_check("clean ack: items khong phai dict -> bo goi",
		PxbOnline._clean_ledger_sync_ack({"money": 100, "items": "x", "reserved": 0}).is_empty())
	_check("clean ack: reserved am -> bo goi",
		PxbOnline._clean_ledger_sync_ack({"money": 100, "items": {}, "reserved": -1}).is_empty())
	_check("clean ack: clamped_money khong phai bool -> bo goi",
		PxbOnline._clean_ledger_sync_ack({"money": 100, "items": {}, "reserved": 0, "clamped_money": "yes"}).is_empty())
	var clean_ack := PxbOnline._clean_ledger_sync_ack({
		"money": 100, "items": {"com-tam": 2, "x": -1}, "reserved": 5,
		"clamped_money": true, "clamped_items": {"com-tam": 1}, "stale": false})
	_check("clean ack: giu so dung, bo mon sai trong items",
		int(clean_ack.get("money", -1)) == 100 and int((clean_ack.get("items", {}) as Dictionary).get("com-tam", -1)) == 2
		and not (clean_ack.get("items", {}) as Dictionary).has("x"))
	_check("clean ack: giu reserved + clamped + stale",
		int(clean_ack.get("reserved", -1)) == 5 and bool(clean_ack.get("clamped_money", false))
		and int((clean_ack.get("clamped_items", {}) as Dictionary).get("com-tam", -1)) == 1
		and not bool(clean_ack.get("stale", true)))
	_server = PxbServer.new()
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18776", bool(r.get("ok", false)), str(r))
	var ps: PackedScene = load("res://Main.tscn")
	_main = ps.instantiate()
	root.add_child(_main)
	_ca = PxbOnline.new()
	root.add_child(_ca)
	_inv_a = PxbInventory.new()
	_eco_a = PxbEconomy.new()
	_ca.trade_inventory = _inv_a
	_ca.trade_economy = _eco_a
	# Tat auto-sync o client A de dieu khien thoi diem sync tay
	# (Main thi tat o _phase0 — _ready cua Main chua chay trong
	# _init nen _main.online con null).
	_ca.ws_ledger_auto_sync = false
	_ca.ws_ledger_sync_acked.connect(_on_ca_ack)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _finished:
		return
	_frame += 1
	_server.poll()
	_ca.poll_ws()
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


func _phase0(now: int) -> void:
	if _frame < 3:
		return
	match _step:
		0:
			# _ready cua Main da chay (frame >= 3): tat auto-sync
			# cua Main + noi dem ack.
			_main.online.ws_ledger_auto_sync = false
			_main.online.ws_ledger_sync_acked.connect(_on_main_ack)
			_main.online.ws_shop_buy_acked.connect(_on_main_shop_ack76)
			_check("seed tui A: com-tam x3", _inv_a.add("com-tam", 3))
			_eco_a.money = 5000000
			_main.jobs.gold = 2000000
			_main.economy.money = 2000000
			var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-a", "An", "mat-khau-test")
			_check("client A noi WS cong 18776", bool(ra.get("ok", false)), str(ra))
			var rm: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-main", "Mình", "mat-khau-test")
			_check("Main noi WS cong 18776", bool(rm.get("ok", false)), str(rm))
			_step = 1
		1:
			if not (_ca.is_ws_connected() and _main.online.is_ws_connected()):
				return
			if _server.ledger.size() < 2:
				return
			_check("2 client deu hello + welcome", _ca.ws_players.size() == 2 and _main.online.ws_players.size() == 2)
			_check("ledger A: 5 trieu + com-tam 3", _ledger_money("player-a") == 5000000 and int(_ledger_items("player-a").get("com-tam", -1)) == 3)
			_check("ledger Main: 2 trieu, tui trong", _ledger_money("player-main") == 2000000 and (_ledger_items("player-main") as Dictionary).is_empty())
			_check("Main da nhan ack dau (baseline theo ack)", _main.online._ws_ledger_last_money == 2000000)
			_phase = 1
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (a) Server kep tien: Main dau dan dau 1,6 trieu (reserved 1,6
# trieu), tieu local con 500k roi sync voi base dung -> ledger
# van >= 1,6 trieu, ack clamped_money=true; client tu kep tien
# gui di o send_ws_ledger_sync.
func _phase1(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _ca.send_ws_auction_create("com-tam", 1000000, 30)
			_check("A mo phien com-tam 1 trieu / 30s ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _main.online.ws_auctions.is_empty():
				return
			_auction1_id = String((_main.online.ws_auctions[0] as Dictionary).get("auction_id", ""))
			_check("phien 1 co auction_id", not _auction1_id.is_empty())
			var res: Dictionary = _main.online.send_ws_auction_bid(_auction1_id, 1600000)
			_check("Main dau 1,6 trieu ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _main.online.ws_reserved_money != 1600000:
				return
			_check("server giu ho Main 1,6 trieu", _ledger_reserved("player-main") == 1600000)
			_check("Main biet reserved qua ack sau khi dau", _main.online.ws_reserved_money == 1600000)
			_check("ack luu so server lam chuan (2 trieu)", _main.online.ws_ledger_authoritative_money == 2000000)
			_main.jobs.gold = 500000
			_step = 3
		3:
			if _main.economy.money != 500000:
				return
			# Goi sync tho: tieu local con 500k, base dung (2 trieu).
			_check("gui sync tho money 500k base 2 trieu",
				_send_raw(_main.online, {"type": "ledger_sync", "money": 500000, "items": {}, "base_money": 2000000}))
			_step = 4
		4:
			# Doi dung ack kep (khong dem ack — ack pre-sync cua
			# lenh truoc co the ve muon, dem se nhan nham).
			var ack: Dictionary = _main.online.ws_last_ledger_ack
			if not bool(ack.get("clamped_money", false)) or int(ack.get("money", -1)) != 1600000:
				return
			_check("ledger Main van >= 1,6 trieu sau khi tieu local", _ledger_money("player-main") == 1600000)
			_check("ack kep tien (clamped_money true)", bool(ack.get("clamped_money", false)))
			_check("ack money == ledger money (1,6 trieu)", int(ack.get("money", -1)) == 1600000)
			_check("ack reserved van 1,6 trieu", int(ack.get("reserved", -1)) == 1600000)
			_check("ack khong stale (base dung)", not bool(ack.get("stale", true)))
			_check("dem kep cua Main len 1", _main.online.ws_ledger_clamped_count == 1)
			_check("baseline Main theo ack (1,6 trieu)", _main.online._ws_ledger_last_money == 1600000)
			_check("Main ap ack: vi ve 1,6 trieu", _main.jobs.gold == 1600000)
			_check("Main toast dong bo lai vi/tui khi ap ack",
				String(_main._toast.text) == "Máy chủ đã đồng bộ lại ví/túi (đã trừ tiền đấu giá/trade đã chốt).")
			_main.jobs.gold = 500000
			_step = 5
		5:
			if _main.economy.money != 500000:
				return
			# Client tu kep tien gui di: gui 1,6 trieu du vi
			# local chi 500k (baseline doi theo so DA GUI).
			var res: Dictionary = _main.online.send_ws_ledger_sync()
			_check("Main sync tay ok (tien gui di da kep)", bool(res.get("ok", false)), str(res))
			_check("tien gui di kep len 1,6 trieu (theo reserved)",
				_main.online._ws_ledger_last_money == 1600000)
			_step = 6
		6:
			var ack2: Dictionary = _main.online.ws_last_ledger_ack
			if bool(ack2.get("clamped_money", true)) or int(ack2.get("money", -1)) != 1600000:
				return
			_check("sync kep o client: server khong kep them", not bool(ack2.get("clamped_money", true)))
			_check("dem kep Main van 1 (khong dem trung)", _main.online.ws_ledger_clamped_count == 1)
			_check("ledger Main van 1,6 trieu", _ledger_money("player-main") == 1600000)
			_check("Main ap ack lan 2: vi ve 1,6 trieu", _main.jobs.gold == 1600000)
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (b) Server kep mon: A mo phien ban com-tam, sync tui khong co
# com-tam -> ledger van co com-tam >= 1; A gui trade cho com-tam
# roi sync tui khong co com-tam -> van kep (cong don phien +
# trade = 2); huy trade thi kep ve 1.
func _phase2(now: int) -> void:
	match _step:
		0:
			_check("gui sync tho A: tui trong, base 5 trieu",
				_send_raw(_ca, {"type": "ledger_sync", "money": 5000000, "items": {}, "base_money": 5000000}))
			_step = 1
		1:
			var ack: Dictionary = _ca.ws_last_ledger_ack
			if int((ack.get("clamped_items", {}) as Dictionary).get("com-tam", -1)) != 1:
				return
			_check("ledger A van co com-tam >= 1 (phien dang mo)", int(_ledger_items("player-a").get("com-tam", -1)) == 1)
			_check("ack kep mon com-tam = 1", int((ack.get("clamped_items", {}) as Dictionary).get("com-tam", -1)) == 1)
			_check("dem kep cua A len 1", _ca.ws_ledger_clamped_count == 1)
			_check("baseline items cua A theo ack (com-tam 1)",
				int(_ca._ws_ledger_last_items.get("com-tam", -1)) == 1)
			var res: Dictionary = _ca.send_ws_trade_offer("player-main", "com-tam", 0, "", 1000)
			_check("A gui trade cho com-tam, lay 1.000d ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _main.online.ws_trade_offers.is_empty():
				return
			_trade_id = String((_main.online.ws_trade_offers[0] as Dictionary).get("trade_id", ""))
			_check("Main nhan de nghi trade cua A", not _trade_id.is_empty())
			_check("de nghi: cho com-tam, muon 1.000d",
				String((_main.online.ws_trade_offers[0] as Dictionary).get("give_item_id", "")) == "com-tam"
				and int((_main.online.ws_trade_offers[0] as Dictionary).get("want_money", -1)) == 1000)
			_check("gui sync tho A lan 2: tui trong, base 5 trieu",
				_send_raw(_ca, {"type": "ledger_sync", "money": 5000000, "items": {}, "base_money": 5000000}))
			_step = 3
		3:
			var ack2: Dictionary = _ca.ws_last_ledger_ack
			if int((ack2.get("clamped_items", {}) as Dictionary).get("com-tam", -1)) != 2:
				return
			_check("ledger A kep com-tam = 2 (phien + trade cong don)",
				int(_ledger_items("player-a").get("com-tam", -1)) == 2)
			_check("ack kep mon com-tam = 2", int((ack2.get("clamped_items", {}) as Dictionary).get("com-tam", -1)) == 2)
			_check("dem kep cua A len 2", _ca.ws_ledger_clamped_count == 2)
			var res: Dictionary = _main.online.send_ws_trade_decline(_trade_id)
			_check("Main tu choi de nghi trade", bool(res.get("ok", false)), str(res))
			_step = 4
		4:
			if not _ca.ws_my_offers.is_empty():
				return
			_check("A thay de nghi da bi tu choi", _ca.ws_my_offers.is_empty())
			_check("gui sync tho A lan 3: tui trong, base 5 trieu",
				_send_raw(_ca, {"type": "ledger_sync", "money": 5000000, "items": {}, "base_money": 5000000}))
			_step = 5
		5:
			var ack3: Dictionary = _ca.ws_last_ledger_ack
			if int((ack3.get("clamped_items", {}) as Dictionary).get("com-tam", -1)) != 1 \
					or _ca.ws_ledger_clamped_count != 3:
				return
			_check("huy trade xong: ledger A kep com-tam ve 1",
				int(_ledger_items("player-a").get("com-tam", -1)) == 1)
			_check("ack kep mon com-tam = 1", int((ack3.get("clamped_items", {}) as Dictionary).get("com-tam", -1)) == 1)
			_check("dem kep cua A len 3", _ca.ws_ledger_clamped_count == 3)
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (c) Stale sync: sau khi phien 1 dong va server da tru tien
# nguoi thang, client gui sync voi base_money cu (truoc quyet
# toan) -> server KHONG ghi de, ack stale=true + money == so
# server; client ap ack -> vi local == so server.
func _phase3(now: int) -> void:
	match _step:
		0:
			# WHITE-BOX: doi han dong ve qua khu de dong phien 1.
			var stored: Dictionary = _server.auctions[_auction1_id]
			stored["ends_at_ms"] = PxbServer._now_ms() - 1000
			_step = 1
		1:
			var closed := _find_closed(_main.online.ws_auction_log, _auction1_id)
			if closed.is_empty():
				return
			_check("phien 1 da dong", not closed.is_empty())
			_check("phien 1: nguoi thang la player-main", String(closed.get("winner_player_id", "")) == "player-main")
			_check("phien 1: gia chot 1,6 trieu", int(closed.get("hammer_price", -1)) == 1600000)
			var led: Dictionary = closed.get("ledger", {})
			_check("phien 1: tra du 1,6 trieu (ledger du tien)", int(led.get("winner_paid", -1)) == 1600000)
			_check("phien 1: A nhan 1.520.000 (95%)", int(led.get("seller_received", -1)) == 1520000)
			_check("phien 1: phi 80.000, thieu 0", int(led.get("fee_vnd", -1)) == 80000 and int(led.get("short_money", -1)) == 0)
			_check("Main ap phien 1: vi ve 0, co 1 com-tam", _main.jobs.gold == 0 and _main.bag.count("com-tam") == 1)
			_check("A ap phien 1: 6.520.000, con 2 com-tam", _eco_a.money == 6520000 and _inv_a.count("com-tam") == 2)
			_check("ledger Main: 0 dong + com-tam 1", _ledger_money("player-main") == 0 and int(_ledger_items("player-main").get("com-tam", -1)) == 1)
			_check("ledger A: 6.520.000, het com-tam da kep", _ledger_money("player-a") == 6520000 and int(_ledger_items("player-a").get("com-tam", -1)) == 0)
			_check("baseline Main dat lai theo so sau quyet toan (0)", _main.online._ws_ledger_last_money == 0)
			_check("baseline A dat lai theo so sau quyet toan (6,52 trieu)", _ca._ws_ledger_last_money == 6520000)
			# Mo phong client mat ket noi dung luc chot phien: vi/tui
			# local + baseline quay ve so TRUOC quyet toan.
			_main.jobs.gold = 1600000
			_check("gia lap vi local cu: bot com-tam khoi tui", _main.bag.remove("com-tam", 1))
			_main.online._ws_ledger_last_money = 1600000
			_main.online._ws_ledger_last_items = {}
			_step = 2
		2:
			if _main.economy.money != 1600000:
				return
			_check("gui sync stale: money 1,6 trieu base 1,6 trieu (cu)",
				_send_raw(_main.online, {"type": "ledger_sync", "money": 1600000, "items": {}, "base_money": 1600000}))
			_step = 3
		3:
			var ack: Dictionary = _main.online.ws_last_ledger_ack
			if not bool(ack.get("stale", false)):
				return
			_check("server KHONG ghi de ledger (van 0)", _ledger_money("player-main") == 0)
			_check("ack stale = true", bool(ack.get("stale", false)))
			_check("ack money == so server (0)", int(ack.get("money", -1)) == 0)
			_check("ack items co com-tam 1 (so server)", int((ack.get("items", {}) as Dictionary).get("com-tam", -1)) == 1)
			_check("baseline Main theo ack stale (0)", _main.online._ws_ledger_last_money == 0)
			_check("baseline items Main theo ack stale (com-tam 1)",
				int(_main.online._ws_ledger_last_items.get("com-tam", -1)) == 1)
			_check("so server lam chuan: money 0", _main.online.ws_ledger_authoritative_money == 0)
			_check("so server lam chuan: items com-tam 1",
				int(_main.online.ws_ledger_authoritative_items.get("com-tam", -1)) == 1)
			_check("Main ap ack stale: vi ve 0 (so server)", _main.jobs.gold == 0)
			_check("Main ap ack stale: tui co lai com-tam 1", _main.bag.count("com-tam") == 1)
			_check("Main toast dong bo lai vi/tui khi ap ack stale",
				String(_main._toast.text) == "Máy chủ đã đồng bộ lại ví/túi (đã trừ tiền đấu giá/trade đã chốt).")
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (d) Spend guard o Main that: Main dau dan dau (reserved > 0),
# mua mon dat hon tien kha dung / gui tiet kiem vuot kha dung /
# dong hoc phi vuot kha dung -> bi chan; mua mon re / khoa co
# phi vua kha dung -> van duoc. Baseline cua A da dat lai 6,52
# trieu sau quyet toan phien 1 (rebaseline o apply) nen sync lai
# khong stale — khong con vu sync lan 1 stale nhu truoc khi co
# rebaseline.
# Vong 77: mua ao-dai 2 trieu nay di qua server (Main da noi WS)
# nen buy_item tra cho-may-chu + pending, tien tru khi shop ack
# ve — cho ack roi moi sang phase 5; baseline/auth sau do la
# 17 trieu (tien server sau khi tru), khong con 21 trieu.
func _phase4(now: int) -> void:
	match _step:
		0:
			_main.jobs.gold = 21000000
			_step = 1
		1:
			if _main.economy.money != 21000000:
				return
			# Ap quyet toan phien 1 da dat lai baseline cua A theo
			# so sau quyet toan (6,52 trieu) — sync lai khong stale.
			var res: Dictionary = _ca.send_ws_ledger_sync()
			_check("A sync lai sau quyet toan ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			var ack: Dictionary = _ca.ws_last_ledger_ack
			if bool(ack.get("stale", true)) or int(ack.get("money", -1)) != 6520000:
				return
			_check("sync lai cua A khong stale, ledger khoi phuc com-tam 2",
				int(_ledger_items("player-a").get("com-tam", -1)) == 2)
			var res: Dictionary = _ca.send_ws_auction_create("com-tam", 1000000, 30)
			_check("A mo phien 2 com-tam 1 trieu / 30s ok", bool(res.get("ok", false)), str(res))
			_step = 3
		3:
			if _main.online.ws_auctions.is_empty():
				return
			_auction2_id = String((_main.online.ws_auctions[0] as Dictionary).get("auction_id", ""))
			_check("phien 2 co auction_id", not _auction2_id.is_empty() and _auction2_id != _auction1_id)
			var res: Dictionary = _main.online.send_ws_auction_bid(_auction2_id, 1600000)
			_check("Main dau phien 2 gia 1,6 trieu ok", bool(res.get("ok", false)), str(res))
			_step = 4
		4:
			if _main.online.ws_reserved_money != 1600000:
				return
			_check("server giu ho Main 1,6 trieu o phien 2", _ledger_reserved("player-main") == 1600000)
			_check("tien kha dung cua Main = 19,4 trieu", _main.online.ws_available_money() == 19400000)
			_check("_reserve_blocked(20 trieu) = true", _main._reserve_blocked(20000000))
			_check("_reserve_blocked(2 trieu) = false", not _main._reserve_blocked(2000000))
			var res_buy: Dictionary = _main.buy_item("vest-giam-doc")
			_check("mua vest 20 trieu bi chan (vuot kha dung)",
				not bool(res_buy.get("ok", true)) and String(res_buy.get("reason", "")) == "tien-dang-giu-ho")
			_check("vi Main khong doi sau khi mua bi chan", _main.jobs.gold == 21000000)
			_check("toast chan mua bang tien giu ho",
				String(_main._toast.text) == "Tiền đang giữ hộ đấu giá/trade, không dùng để mua được.")
			_step = 5
		5:
			_check("gui tiet kiem 20 trieu bi chan", not _main.deposit_savings(20000000))
			_check("vi + tiet kiem khong doi sau khi gui bi chan",
				_main.jobs.gold == 21000000 and _main.economy.savings == 0)
			_check("toast chan gui tiet kiem bang tien giu ho",
				String(_main._toast.text) == "Tiền đang giữ hộ đấu giá/trade, không gửi tiết kiệm được.")
			var res_deg: Dictionary = _main.enroll_degree(1)
			_check("dong hoc phi Cao dang 20 trieu bi chan",
				not bool(res_deg.get("ok", true)) and String(res_deg.get("reason", "")) == "tien-dang-giu-ho")
			_check("chua dang ky bang nao sau khi dong phi bi chan", _main.education.enrolled.is_empty())
			_check("vi khong doi sau khi dong phi bi chan", _main.jobs.gold == 21000000)
			_check("toast chan dong hoc phi bang tien giu ho",
				String(_main._toast.text) == "Tiền đang giữ hộ đấu giá/trade, không đóng học phí được.")
			_step = 6
		6:
			# Doi chung: phi vua kha dung thi van duoc (khoa ngan
			# 2 trieu, kha dung 19,4 trieu).
			var res_sc: Dictionary = _main.enroll_short_course()
			_check("khoa ngan 2 trieu vua kha dung -> dang ky duoc", bool(res_sc.get("ok", false)), str(res_sc))
			_check("vi tru 2 trieu phi khoa ngan", _main.jobs.gold == 19000000)
			# Vong 77: mua khi da noi WS thi qua server — tra
			# cho-may-chu + pending, chua tru tien; cho ack o
			# step 7 roi moi kiem tra vi/owned.
			var res_buy2: Dictionary = _main.buy_item("ao-dai")
			_check("mua ao-dai 2 trieu vua kha dung -> cho-may-chu + pending",
				String(res_buy2.get("reason", "")) == "cho-may-chu" and bool(res_buy2.get("pending", false)), str(res_buy2))
			_check("vi chua tru khi chua co ack mua", _main.jobs.gold == 19000000)
			_step = 7
		7:
			if _shop_acks_main76 < 1:
				return
			var ack_buy := _last_main_shop_ack76
			_check("ack mua ao-dai ok gia 2 trieu", bool(ack_buy.get("ok", false))
				and int(ack_buy.get("price_paid", -1)) == 2000000, str(ack_buy))
			_check("vi tru 2 trieu tien ao-dai", _main.jobs.gold == 17000000)
			_check("owned co ao-dai sau ack mua", _main.economy.owned.has("ao-dai"))
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (e) Baseline theo ack + (f) reset_state xoa bien moi.
func _phase5(now: int) -> void:
	match _step:
		0:
			var last_ack: Dictionary = _main.online.ws_last_ledger_ack
			# Vong 77: baseline/auth theo ack mua hang gan nhat
			# (17 trieu — 19 trieu tru 2 trieu ao-dai); ack ledger
			# gan nhat la pre-sync truoc khi mua (19 trieu).
			_check("baseline money == ack mua gan nhat (17 trieu)",
				_main.online._ws_ledger_last_money == 17000000)
			_check("ack ledger gan nhat la pre-sync truoc khi mua (19 trieu)",
				int(last_ack.get("money", -1)) == 19000000)
			_check("baseline items == ack items gan nhat (com-tam 1)",
				int(_main.online._ws_ledger_last_items.get("com-tam", -1)) == 1
				and int((last_ack.get("items", {}) as Dictionary).get("com-tam", -1)) == 1)
			_check("so server lam chuan == ack mua gan nhat (17 trieu)",
				_main.online.ws_ledger_authoritative_money == 17000000)
			_step = 1
		1:
			_ca.reset_state()
			_check("reset_state A: reserved ve 0", _ca.ws_reserved_money == 0)
			_check("reset_state A: so chuan money ve -1", _ca.ws_ledger_authoritative_money == -1)
			_check("reset_state A: so chuan items rong", _ca.ws_ledger_authoritative_items.is_empty())
			_check("reset_state A: dem kep ve 0", _ca.ws_ledger_clamped_count == 0)
			_check("reset_state A: ack gan nhat rong", _ca.ws_last_ledger_ack.is_empty())
			_check("reset_state A: baseline money ve -1", _ca._ws_ledger_last_money == -1)
			_check("reset_state A: ngat WS", not _ca.is_ws_connected())
			_main.online.reset_state()
			_check("reset_state Main: reserved ve 0", _main.online.ws_reserved_money == 0)
			_check("reset_state Main: so chuan money ve -1", _main.online.ws_ledger_authoritative_money == -1)
			_check("reset_state Main: dem kep ve 0", _main.online.ws_ledger_clamped_count == 0)
			_check("reset_state Main: ack gan nhat rong", _main.online.ws_last_ledger_ack.is_empty())
			_check("reset_state Main: ngat WS", not _main.online.is_ws_connected())
			_finish()
