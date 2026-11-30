extends SceneTree
## G4 R86 SHOP SELL TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r86_shop_sell_test.gd
## Kiem tra vong 86 (G4 — ban lai cho cho, server-authoritative,
## doi xung shop_buy): gia ban lai 50% catalog + economy.sell
## local; server validate ban qua socket (req_id / hello / catalog
## / ngay server / ledger dong bo / phong-tro / dang so huu) + ghi
## shop_log kind "sell" + shop_sell_count; loi qua packet tho;
## persistence shop_log sell qua restart + file v84 cu (buy khong
## kind -> "buy"); Main mua roi ban qua WS + ban chen + ban local
## khi ngat WS; cleaner _clean_shop_log_entry voi kind sell.
## Socket that, server PxbServer that qua loopback cong 18788
## (restart 18789), client A tho + client C tho (chua dong bo) +
## 1 peer tho chua hello + scene Main that.
## In "G4 R86 SHOP SELL TEST: n/n PASS".

const TEST_PORT := 18788
const RESTART_PORT := 18789
const STATE_PATH := "/tmp/pxb-r86-state.json"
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
var _main: Node = null
var _ca: PxbOnline = null
var _cc: PxbOnline = null
var _inv_a: PxbInventory = null
var _eco_a: PxbEconomy = null
var _sell_acks_a := 0
var _last_sell_ack_a := {}
var _buy_acks_a := 0
var _last_buy_ack_a := {}
var _sell_acks_c := 0
var _last_sell_ack_c := {}
var _shop_acks_main := 0
var _last_main_shop_ack := {}
var _sell_acks_main := 0
var _last_main_sell_ack := {}
var _dropped_before := 0
var _sell_acks_before := 0
var _wait_until_frame := 0
var _raw_peer: WebSocketMultiplayerPeer = null
var _raw_acks: Array = []
var _ao_dai_price := 0
var _sellback_ao_dai := 0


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
	if _raw_peer != null:
		_raw_peer.close()
		_raw_peer = null
	if _ca != null and is_instance_valid(_ca):
		_ca.queue_free()
	if _cc != null and is_instance_valid(_cc):
		_cc.queue_free()
	if _server != null and is_instance_valid(_server):
		if _server.running:
			_server.stop_server()
		_server.queue_free()
	if FileAccess.file_exists(STATE_PATH):
		DirAccess.remove_absolute(STATE_PATH)
	print("G4 R86 SHOP SELL TEST: %d/%d PASS" % [_pass, _pass + _fail])
	quit(0 if _fail == 0 else 1)


func _on_ca_sell_ack(ack: Dictionary) -> void:
	_sell_acks_a += 1
	_last_sell_ack_a = ack


func _on_ca_buy_ack(ack: Dictionary) -> void:
	_buy_acks_a += 1
	_last_buy_ack_a = ack


func _on_cc_sell_ack(ack: Dictionary) -> void:
	_sell_acks_c += 1
	_last_sell_ack_c = ack


func _on_main_shop_ack(ack: Dictionary) -> void:
	_shop_acks_main += 1
	_last_main_shop_ack = ack


func _on_main_sell_ack(ack: Dictionary) -> void:
	_sell_acks_main += 1
	_last_main_sell_ack = ack


func _send_raw(c: PxbOnline, payload: Dictionary) -> bool:
	if c == null or c.ws_peer == null:
		return false
	return c.ws_peer.put_packet(JSON.stringify(payload).to_utf8_buffer()) == OK


func _ledger_of(player_id: String) -> Dictionary:
	var e: Variant = _server.ledger.get(player_id, {})
	if e is Dictionary:
		return e
	return {}


func _ledger_money(player_id: String) -> int:
	return int((_ledger_of(player_id)).get("money", -1))


func _ledger_owned(player_id: String) -> Dictionary:
	var o: Variant = (_ledger_of(player_id)).get("owned", {})
	if o is Dictionary:
		return o
	return {}


func _find_sell_log() -> Dictionary:
	for e in _server.shop_log:
		if e is Dictionary and String((e as Dictionary).get("kind", "")) == "sell":
			return e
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


func _write_state_file(state: Dictionary) -> void:
	var f := FileAccess.open(STATE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(state))
	f.close()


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


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	_delete_state_file()
	# --- Phase 0: unit local (khong can mang) ---
	_ao_dai_price = int(PxbEconomy.get_item("ao-dai").get("price_vnd", -1))
	_check("gia catalog ao-dai 2.000.000d", _ao_dai_price == 2000000, str(_ao_dai_price))
	_check("SHOP_SELLBACK_PERCENT 50", PxbBalance.SHOP_SELLBACK_PERCENT == 50)
	_sellback_ao_dai = PxbEconomy.shop_sellback_price(_ao_dai_price)
	_check("sellback 2.000.000 -> 1.000.000",
		_sellback_ao_dai == 1000000, str(_sellback_ao_dai))
	_check("sellback 0 -> 0", PxbEconomy.shop_sellback_price(0) == 0)
	_check("sellback gia le 999.999 -> 499.999 (cat le)",
		PxbEconomy.shop_sellback_price(999999) == 499999)
	_check("sellback gia am -> 0", PxbEconomy.shop_sellback_price(-5) == 0)
	var eco := PxbEconomy.new()
	eco.money = 5000000
	var r0: Dictionary = eco.sell("ao-dai")
	_check("sell chua so huu -> khong-so-huu, tien khong doi",
		not bool(r0.get("ok", true)) and String(r0.get("reason", "")) == "khong-so-huu"
		and eco.money == 5000000, str(r0))
	var r1: Dictionary = eco.sell("phong-tro")
	_check("sell phong-tro (chua so huu) -> khong-ban-duoc",
		not bool(r1.get("ok", true)) and String(r1.get("reason", "")) == "khong-ban-duoc", str(r1))
	var r2: Dictionary = eco.sell("mon-khong-co")
	_check("sell mon la -> khong-co-mon",
		not bool(r2.get("ok", true)) and String(r2.get("reason", "")) == "khong-co-mon", str(r2))
	var rb: Dictionary = eco.buy("phong-tro")
	_check("mua phong-tro 2 trieu ok (thue thang, van vao owned)",
		bool(rb.get("ok", false)) and eco.money == 3000000 and eco.owned.has("phong-tro"), str(rb))
	var r3: Dictionary = eco.sell("phong-tro")
	_check("sell phong-tro da so huu -> khong-ban-duoc, tien + owned khong doi",
		not bool(r3.get("ok", true)) and String(r3.get("reason", "")) == "khong-ban-duoc"
		and eco.money == 3000000 and eco.owned.has("phong-tro"), str(r3))
	var rb2: Dictionary = eco.buy("ao-dai")
	_check("mua ao-dai 2 trieu ok", bool(rb2.get("ok", false)) and eco.money == 1000000, str(rb2))
	var r4: Dictionary = eco.sell("ao-dai")
	_check("sell ao-dai so huu -> ok, nhan dung 50% gia catalog",
		bool(r4.get("ok", false)) and String(r4.get("reason", "")) == ""
		and int(r4.get("price_received", -1)) == _sellback_ao_dai, str(r4))
	_check("sell ao-dai xong tien 1 trieu -> 2 trieu", eco.money == 2000000, str(eco.money))
	_check("sell ao-dai xong owned het ao-dai",
		not eco.owned.has("ao-dai") and eco.owned_count("ao-dai") == 0)
	_check("sell ao-dai xong van giu phong-tro", eco.owned.has("phong-tro"))
	var r5: Dictionary = eco.sell("ao-dai")
	_check("sell lan 2 khi da het -> khong-so-huu",
		not bool(r5.get("ok", true)) and String(r5.get("reason", "")) == "khong-so-huu", str(r5))
	# Nha re nhat (tru phong-tro): chung-cu-mini 800 trieu.
	var cheapest_house := {}
	var cheapest_price := 1 << 62
	for h in PxbEconomy.houses():
		var hid := String((h as Dictionary).get("id", ""))
		if hid == "phong-tro":
			continue
		if int((h as Dictionary).get("price_vnd", 0)) < cheapest_price:
			cheapest_price = int((h as Dictionary).get("price_vnd", 0))
			cheapest_house = h
	_check("nha re nhat (tru phong-tro) la chung-cu-mini",
		String(cheapest_house.get("id", "")) == "chung-cu-mini", str(cheapest_house))
	var eco2 := PxbEconomy.new()
	eco2.money = 1000000000
	_check("mua chung-cu-mini 800 trieu ok",
		bool(eco2.buy("chung-cu-mini").get("ok", false)) and eco2.money == 200000000)
	var r6: Dictionary = eco2.sell("chung-cu-mini")
	_check("sell nha van nhan 50% (400 trieu)",
		bool(r6.get("ok", false)) and int(r6.get("price_received", -1)) == 400000000, str(r6))
	_check("sell nha xong tien 200 trieu -> 600 trieu", eco2.money == 600000000)
	_check("sell nha xong owned rong", eco2.owned.is_empty())
	# Client sell: gui khi chua noi + lam sach ack.
	var fresh := PxbOnline.new()
	_check("gui shop_sell khi chua noi -> chua-ket-noi-ws",
		String(fresh.send_ws_shop_sell("ao-dai").get("reason", "")) == "chua-ket-noi-ws")
	_check("clean sell ack: req_id 0 -> bo goi",
		PxbOnline._clean_shop_sell_ack({"req_id": 0, "ok": true, "item_id": "ao-dai",
			"price_received": 1, "money": 1, "reserved": 0}).is_empty())
	_check("clean sell ack: ok khong phai bool -> bo goi",
		PxbOnline._clean_shop_sell_ack({"req_id": 1, "ok": "yes", "item_id": "ao-dai",
			"price_received": 1, "money": 1, "reserved": 0}).is_empty())
	_check("clean sell ack: price_received am -> bo goi",
		PxbOnline._clean_shop_sell_ack({"req_id": 1, "ok": true, "item_id": "ao-dai",
			"price_received": -1, "money": 1, "reserved": 0}).is_empty())
	_check("clean sell ack: money am -> bo goi",
		PxbOnline._clean_shop_sell_ack({"req_id": 1, "ok": true, "item_id": "ao-dai",
			"price_received": 1, "money": -1, "reserved": 0}).is_empty())
	_check("clean sell ack: owned khong phai dict -> bo goi",
		PxbOnline._clean_shop_sell_ack({"req_id": 1, "ok": true, "item_id": "ao-dai",
			"price_received": 1, "money": 1, "reserved": 0, "owned": "x"}).is_empty())
	var clean_sell := PxbOnline._clean_shop_sell_ack({"req_id": 7, "ok": true,
		"item_id": "ao-dai", "price_received": 1000000, "money": 4000000,
		"reserved": 0, "reason": "", "owned": {}, "server_day": 1})
	_check("clean sell ack: giu du truong + owned_present",
		int(clean_sell.get("req_id", -1)) == 7 and bool(clean_sell.get("ok", false))
		and String(clean_sell.get("item_id", "")) == "ao-dai"
		and int(clean_sell.get("price_received", -1)) == 1000000
		and int(clean_sell.get("money", -1)) == 4000000
		and bool(clean_sell.get("owned_present", false)), str(clean_sell))
	var clean_sell2 := PxbOnline._clean_shop_sell_ack({"req_id": 8, "ok": false,
		"item_id": "ao-dai", "price_received": 0, "money": 2000000,
		"reserved": 0, "reason": "khong-so-huu"})
	_check("clean sell ack: khong co owned -> owned_present false",
		not clean_sell2.is_empty() and not bool(clean_sell2.get("owned_present", true)), str(clean_sell2))
	fresh.free()
	# --- Phase 3 (unit): file state kieu v84 — shop_log chi co
	# muc buy khong co kind -> van nap duoc, kind mac dinh "buy".
	var now_ms := int(Time.get_unix_time_from_system() * 1000.0)
	_write_state_file({"version": 1, "server_day_base": 1,
		"server_day_started_ms": now_ms, "day_length_ms": 1800000,
		"ledger": {"player-a": {"money": 2000000, "items": {},
			"reserved": 0, "owned": {"ao-dai": 1}}}, "holds": {},
		"trades": {}, "auctions": {}, "chat_log": [],
		"shop_log": [{"player_id": "player-a", "item_id": "ao-dai",
			"price_paid": 2000000, "fame_gained": 0, "at_ms": 1500,
			"discount_applied": 0, "discount_claimed": 0}]})
	var probe_v84 := PxbServer.new()
	probe_v84.state_file_path = STATE_PATH
	var loaded_v84: Dictionary = probe_v84.load_state()
	_check("load file kieu v84 (buy khong kind) ok", bool(loaded_v84.get("ok", false)), str(loaded_v84))
	_check("file v84: shop_log 1 muc kind mac dinh buy",
		probe_v84.shop_log.size() == 1
		and String((probe_v84.shop_log[0] as Dictionary).get("kind", "")) == "buy",
		str(probe_v84.shop_log))
	_check("file v84: shop_sell_count 0 (khong co muc sell)",
		int(probe_v84.data().get("shop_sell_count", -1)) == 0, str(probe_v84.data()))
	probe_v84.free()
	_delete_state_file()
	# Server that + client A/C + scene Main that.
	_server = PxbServer.new()
	_server.state_file_path = STATE_PATH
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18788", bool(r.get("ok", false)), str(r))
	var ps: PackedScene = load("res://Main.tscn")
	_main = ps.instantiate()
	root.add_child(_main)
	_inv_a = PxbInventory.new()
	_eco_a = PxbEconomy.new()
	_eco_a.money = 5000000
	_ca = PxbOnline.new()
	root.add_child(_ca)
	_ca.trade_inventory = _inv_a
	_ca.trade_economy = _eco_a
	_ca.ws_ledger_auto_sync = false
	_ca.ws_shop_buy_acked.connect(_on_ca_buy_ack)
	_ca.ws_shop_sell_acked.connect(_on_ca_sell_ack)
	_cc = PxbOnline.new()
	root.add_child(_cc)
	_cc.ws_ledger_auto_sync = false
	_cc.ws_shop_sell_acked.connect(_on_cc_sell_ack)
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
	if _cc != null:
		_cc.poll_ws()
	if _raw_peer != null:
		_raw_peer.poll()
		while _raw_peer.get_available_packet_count() > 0:
			var raw: PackedByteArray = _raw_peer.get_packet()
			var v: Variant = JSON.parse_string(raw.get_string_from_utf8())
			if v is Dictionary:
				_raw_acks.append(v)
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


# (0) Noi client A, doi hello + ledger sync (5 trieu + com-tam 3).
func _phase0(now: int) -> void:
	if _frame < 3:
		return
	match _step:
		0:
			_check("seed tui A: com-tam x3", _inv_a.add("com-tam", 3))
			var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-a", "An", "mat-khau-test")
			_check("client A noi WS cong 18788", bool(ra.get("ok", false)), str(ra))
			_step = 1
		1:
			if not _ca.is_ws_connected():
				return
			if _server.ledger.size() < 1:
				return
			_check("A hello + welcome", _ca.ws_players.size() == 1)
			_check("ledger A: 5 trieu + com-tam 3",
				_ledger_money("player-a") == 5000000
				and int((_ledger_of("player-a").get("items", {}) as Dictionary).get("com-tam", -1)) == 3)
			_phase = 1
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (1) A mua ao-dai qua server (2 trieu) -> ban lai (nhan 1 trieu)
# -> mua lai ao-dai (khong regression shop_buy).
func _phase1(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _ca.send_ws_shop_buy("ao-dai", 0)
			_check("A mua ao-dai qua server -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _buy_acks_a < 1:
				return
			var ack := _last_buy_ack_a
			_check("ack mua ok ao-dai gia 2 trieu",
				bool(ack.get("ok", false)) and int(ack.get("price_paid", -1)) == 2000000, str(ack))
			_check("ack mua money 3 trieu", int(ack.get("money", -1)) == 3000000, str(ack))
			_check("ledger A 3 trieu, owned ao-dai x1",
				_ledger_money("player-a") == 3000000
				and int(_ledger_owned("player-a").get("ao-dai", -1)) == 1)
			_check("vi A ap theo ack mua (3 trieu)", _eco_a.money == 3000000)
			var res: Dictionary = _ca.send_ws_shop_sell("ao-dai")
			_check("A ban ao-dai qua server -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _sell_acks_a < 1:
				return
			var ack := _last_sell_ack_a
			_check("ack ban ok + dung req_id",
				bool(ack.get("ok", false)) and int(ack.get("req_id", -1)) == 1, str(ack))
			_check("ack ban price_received 1 trieu (50% gia catalog)",
				int(ack.get("price_received", -1)) == 1000000, str(ack))
			_check("ack ban money 4 trieu", int(ack.get("money", -1)) == 4000000, str(ack))
			_check("ack ban owned rong + owned_present",
				bool(ack.get("owned_present", false))
				and (ack.get("owned", {}) as Dictionary).is_empty(), str(ack))
			_check("ledger A 4 trieu, owned het ao-dai (key da xoa)",
				_ledger_money("player-a") == 4000000
				and not _ledger_owned("player-a").has("ao-dai"))
			_check("vi A ap theo ack ban (4 trieu)", _eco_a.money == 4000000)
			_check("client A owned uy quyen rong",
				(_ca.ws_ledger_authoritative_owned as Dictionary).is_empty())
			_check("server data() shop_sell_count 1",
				int(_server.data().get("shop_sell_count", -1)) == 1, str(_server.data()))
			var sell_entry := _find_sell_log()
			_check("shop_log co muc kind sell dung player/item/price",
				not sell_entry.is_empty()
				and String(sell_entry.get("player_id", "")) == "player-a"
				and String(sell_entry.get("item_id", "")) == "ao-dai"
				and int(sell_entry.get("price_received", -1)) == 1000000
				and int(sell_entry.get("price_paid", -1)) == 0
				and int(sell_entry.get("fame_gained", -1)) == 0, str(sell_entry))
			_check("shop_log 2 muc (buy + sell)", _server.shop_log.size() == 2)
			var res: Dictionary = _ca.send_ws_shop_buy("ao-dai", 0)
			_check("A mua lai ao-dai -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 3
		3:
			if _buy_acks_a < 2:
				return
			var ack2 := _last_buy_ack_a
			_check("ack mua lai ok, tien 2 trieu",
				bool(ack2.get("ok", false)) and int(ack2.get("money", -1)) == 2000000, str(ack2))
			_check("ledger A owned ao-dai x1 tro lai",
				int(_ledger_owned("player-a").get("ao-dai", -1)) == 1)
			_check("shop_sell_count van 1 sau khi mua lai",
				int(_server.data().get("shop_sell_count", -1)) == 1)
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (2) Loi qua packet tho: chua so huu / phong-tro / mon la /
# req_id 0 + thieu req_id (drop) / ngay sai / chua hello /
# chua dong bo so cai.
func _phase2(now: int) -> void:
	match _step:
		0:
			# Ack tho chi duoc client nhan khi req_id co trong
			# pending (giong r77 vong 72): chen pending gia truoc.
			_ca._ws_shop_sell_pending[901] = {"item_id": "bo-cong-so"}
			_check("gui tho ban bo-cong-so (chua so huu)",
				_send_raw(_ca, {"type": "shop_sell", "item_id": "bo-cong-so", "req_id": 901}))
			_step = 1
		1:
			if _sell_acks_a < 2:
				return
			var ack := _last_sell_ack_a
			_check("ack khong-so-huu (ban mon chua co)",
				not bool(ack.get("ok", true)) and String(ack.get("reason", "")) == "khong-so-huu"
				and int(ack.get("req_id", -1)) == 901, str(ack))
			_check("tien A khong doi 2 trieu sau loi khong-so-huu",
				_ledger_money("player-a") == 2000000)
			_ca._ws_shop_sell_pending[902] = {"item_id": "phong-tro"}
			_check("gui tho ban phong-tro",
				_send_raw(_ca, {"type": "shop_sell", "item_id": "phong-tro", "req_id": 902}))
			_step = 2
		2:
			if _sell_acks_a < 3:
				return
			var ack2 := _last_sell_ack_a
			_check("ack khong-ban-duoc (phong-tro thue thang)",
				not bool(ack2.get("ok", true)) and String(ack2.get("reason", "")) == "khong-ban-duoc"
				and int(ack2.get("req_id", -1)) == 902, str(ack2))
			_check("tien A khong doi 2 trieu sau loi khong-ban-duoc",
				_ledger_money("player-a") == 2000000)
			_ca._ws_shop_sell_pending[903] = {"item_id": "mon-la-xyz"}
			_check("gui tho ban mon la",
				_send_raw(_ca, {"type": "shop_sell", "item_id": "mon-la-xyz", "req_id": 903}))
			_step = 3
		3:
			if _sell_acks_a < 4:
				return
			var ack3 := _last_sell_ack_a
			_check("ack khong-co-mon",
				not bool(ack3.get("ok", true)) and String(ack3.get("reason", "")) == "khong-co-mon"
				and int(ack3.get("req_id", -1)) == 903, str(ack3))
			_check("tien A khong doi 2 trieu sau loi khong-co-mon",
				_ledger_money("player-a") == 2000000)
			_dropped_before = _server.dropped_packets
			_sell_acks_before = _sell_acks_a
			_check("gui tho req_id 0",
				_send_raw(_ca, {"type": "shop_sell", "item_id": "ao-dai", "req_id": 0}))
			_check("gui tho thieu req_id",
				_send_raw(_ca, {"type": "shop_sell", "item_id": "ao-dai"}))
			_wait_until_frame = _frame + 15
			_step = 4
		4:
			if _frame < _wait_until_frame:
				return
			_check("req_id 0 + thieu req_id bi drop (dropped +2)",
				_server.dropped_packets == _dropped_before + 2,
				"%d -> %d" % [_dropped_before, _server.dropped_packets])
			_check("req_id 0 + thieu req_id khong co ack",
				_sell_acks_a == _sell_acks_before)
			_ca._ws_shop_sell_pending[904] = {"item_id": "ao-dai"}
			_check("gui tho ban ao-dai ngay sai",
				_send_raw(_ca, {"type": "shop_sell", "item_id": "ao-dai",
					"req_id": 904, "game_day": _server.server_day() + 1}))
			_step = 5
		5:
			if _sell_acks_a < 5:
				return
			var ack4 := _last_sell_ack_a
			_check("ack ngay-server-khong-khop",
				not bool(ack4.get("ok", true))
				and String(ack4.get("reason", "")) == "ngay-server-khong-khop"
				and int(ack4.get("req_id", -1)) == 904, str(ack4))
			_check("tien A khong doi 2 trieu sau loi ngay sai",
				_ledger_money("player-a") == 2000000)
			_check("owned A van ao-dai x1 sau loi ngay sai",
				int(_ledger_owned("player-a").get("ao-dai", -1)) == 1)
			_dropped_before = _server.dropped_packets
			_raw_peer = WebSocketMultiplayerPeer.new()
			var err: Error = _raw_peer.create_client("ws://127.0.0.1:%d" % TEST_PORT)
			_check("peer tho tao ket noi (chua hello)", err == OK, str(err))
			_step = 6
		6:
			if _raw_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				return
			_check("peer tho gui ban truoc hello",
				_raw_peer.put_packet(JSON.stringify({"type": "shop_sell",
					"item_id": "ao-dai", "req_id": 1}).to_utf8_buffer()) == OK)
			_step = 7
		7:
			for a in _raw_acks:
				if String((a as Dictionary).get("type", "")) == "shop_sell_ack":
					var ack5: Dictionary = a
					_check("peer chua hello nhan ack chua-hello",
						not bool(ack5.get("ok", true))
						and String(ack5.get("reason", "")) == "chua-hello", str(ack5))
					_check("peer chua hello lam dropped_packets tang",
						_server.dropped_packets >= _dropped_before + 1,
						str(_server.dropped_packets))
					_raw_peer.close()
					_raw_peer = null
					_raw_acks = []
					_step = 8
					return
		8:
			var rc: Dictionary = _cc.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-c", "Chi", "mat-khau-test")
			_check("client C noi WS cong 18788", bool(rc.get("ok", false)), str(rc))
			_step = 9
		9:
			if not _cc.is_ws_connected():
				return
			_check("C chua co entry ledger (chua sync)", _ledger_of("player-c").is_empty())
			var res: Dictionary = _cc.send_ws_shop_sell("ao-dai")
			_check("C gui shop_sell duoc (khong can noi tui/vi)", bool(res.get("ok", false)), str(res))
			_step = 10
		10:
			if _sell_acks_c < 1:
				return
			var ack6 := _last_sell_ack_c
			_check("ack chua-dong-bo-so-cai",
				not bool(ack6.get("ok", true))
				and String(ack6.get("reason", "")) == "chua-dong-bo-so-cai", str(ack6))
			_check("C van chua co entry ledger", _ledger_of("player-c").is_empty())
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (3) Persistence: stop + restart cung state file -> shop_log
# sell, ledger, shop_sell_count giu nguyen.
func _phase3(now: int) -> void:
	match _step:
		0:
			_check("truoc restart: shop_log 3 muc (buy/sell/buy)",
				_server.shop_log.size() == 3, str(_server.shop_log.size()))
			_check("truoc restart: shop_sell_count 1",
				int(_server.data().get("shop_sell_count", -1)) == 1)
			_server.stop_server()
			var st := _read_state_file()
			_check("state file ton tai sau stop", not st.is_empty())
			var sl: Array = st.get("shop_log", [])
			_check("state file shop_log 3 muc", sl.size() == 3, str(sl.size()))
			var file_sell := {}
			for e in sl:
				if (e as Dictionary).get("kind", "") == "sell":
					file_sell = e
			_check("state file co muc sell ao-dai nhan 1 trieu",
				not file_sell.is_empty()
				and String(file_sell.get("item_id", "")) == "ao-dai"
				and int(file_sell.get("price_received", -1)) == 1000000, str(file_sell))
			var led: Dictionary = (st.get("ledger", {}) as Dictionary).get("player-a", {})
			_check("state file ledger A 2 trieu + owned ao-dai x1",
				int(led.get("money", -1)) == 2000000
				and int((led.get("owned", {}) as Dictionary).get("ao-dai", -1)) == 1, str(led))
			if _ca != null:
				_ca.free()
				_ca = null
			if _cc != null:
				_cc.free()
				_cc = null
			_step = 1
		1:
			var r: Dictionary = _restart_server(RESTART_PORT)
			_check("server restart mo cong 18789", bool(r.get("ok", false)), str(r))
			_check("restart: shop_sell_count van 1",
				int(_server.data().get("shop_sell_count", -1)) == 1, str(_server.data()))
			_check("restart: shop_log 3 muc", _server.shop_log.size() == 3)
			var sell_entry := _find_sell_log()
			_check("restart: shop_log giu muc sell ao-dai 1 trieu",
				not sell_entry.is_empty()
				and String(sell_entry.get("player_id", "")) == "player-a"
				and int(sell_entry.get("price_received", -1)) == 1000000, str(sell_entry))
			_check("restart: ledger A 2 trieu + owned ao-dai x1",
				_ledger_money("player-a") == 2000000
				and int(_ledger_owned("player-a").get("ao-dai", -1)) == 1)
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (4) Main end-to-end (scene Main that + server that): mua ao-dai
# qua WS roi ban qua WS, ban chen khi dang cho, ban local khi
# ngat WS.
func _phase4(now: int) -> void:
	match _step:
		0:
			_main.online.ws_ledger_auto_sync = false
			_main.online.ws_shop_buy_acked.connect(_on_main_shop_ack)
			_main.online.ws_shop_sell_acked.connect(_on_main_sell_ack)
			_main.jobs.gold = 5000000
			_main.economy.money = 5000000
			_main.fame = 0
			var rm: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % _port, "player-main", "Mình", "mat-khau-test")
			_check("Main noi WS cong 18789", bool(rm.get("ok", false)), str(rm))
			_step = 1
		1:
			if not _main.online.is_ws_connected():
				return
			if _server.ledger.size() < 2:
				return
			_check("ledger Main: 5 trieu", _ledger_money("player-main") == 5000000)
			_check("Main chua so huu gi -> khong co mon ban duoc",
				_main._sellable_owned_items(4).is_empty())
			var res: Dictionary = _main.buy_item("ao-dai")
			_check("Main mua ao-dai -> cho-may-chu + pending",
				String(res.get("reason", "")) == "cho-may-chu" and bool(res.get("pending", false)), str(res))
			_check("Main co 1 lan mua dang cho", not _main._pending_shop_buy.is_empty())
			_step = 2
		2:
			if _shop_acks_main < 1:
				return
			var ack := _last_main_shop_ack
			_check("ack mua Main ok, tien 3 trieu",
				bool(ack.get("ok", false)) and int(ack.get("money", -1)) == 3000000, str(ack))
			_check("Main vi ve 3 trieu", _main.jobs.gold == 3000000 and _main.economy.money == 3000000)
			_check("Main owned co ao-dai", _main.economy.owned.has("ao-dai"))
			var sellable: Array = _main._sellable_owned_items(4)
			_check("mon ban duoc cua Main co ao-dai",
				sellable.size() == 1 and String((sellable[0] as Dictionary).get("id", "")) == "ao-dai",
				str(sellable))
			var res: Dictionary = _main.sell_item("ao-dai")
			_check("Main ban ao-dai -> cho-may-chu + pending",
				String(res.get("reason", "")) == "cho-may-chu" and bool(res.get("pending", false)), str(res))
			_check("Main co 1 lan ban dang cho", not _main._pending_shop_sell.is_empty())
			_check("Main toast bao dang cho may chu xac nhan ban",
				String(_main._toast.text).contains("Đang chờ máy chủ xác nhận bán"))
			var res2: Dictionary = _main.sell_item("ao-dai")
			_check("ban chen khi dang cho -> dang-cho-may-chu",
				String(res2.get("reason", "")) == "dang-cho-may-chu", str(res2))
			_check("ban chen khong doi pending (van req_id cu)",
				not _main._pending_shop_sell.is_empty())
			_step = 3
		3:
			if _sell_acks_main < 1:
				return
			var ack2 := _last_main_sell_ack
			_check("ack ban Main ok, nhan 1 trieu, tien 4 trieu",
				bool(ack2.get("ok", false))
				and int(ack2.get("price_received", -1)) == 1000000
				and int(ack2.get("money", -1)) == 4000000, str(ack2))
			_check("Main vi ve 4 trieu", _main.jobs.gold == 4000000 and _main.economy.money == 4000000)
			_check("Main owned het ao-dai sau khi ban",
				not _main.economy.owned.has("ao-dai"))
			_check("pending ban da xoa sau ack", _main._pending_shop_sell.is_empty())
			_check("Main toast bao da ban + so tien may chu cong",
				String(_main._toast.text).contains("Đã bán")
				and String(_main._toast.text).contains("1.000.000"), String(_main._toast.text))
			_check("server ledger Main 4 trieu, owned rong",
				_ledger_money("player-main") == 4000000
				and _ledger_owned("player-main").is_empty())
			_main.online.disconnect_ws()
			_step = 4
		4:
			if _main.online.is_ws_connected():
				return
			_check("Main da ngat WS", not _main.online.is_ws_connected())
			var res: Dictionary = _main.buy_item("ao-dai")
			_check("offline mua ao-dai -> local ok",
				bool(res.get("ok", false)) and String(res.get("reason", "")) == "", str(res))
			_check("offline vi ve 2 trieu", _main.jobs.gold == 2000000)
			_check("offline owned co ao-dai", _main.economy.owned.has("ao-dai"))
			var res2: Dictionary = _main.sell_item("ao-dai")
			_check("offline ban ao-dai -> local ok, nhan 1 trieu",
				bool(res2.get("ok", false)) and String(res2.get("reason", "")) == ""
				and int(res2.get("price_received", -1)) == 1000000, str(res2))
			_check("offline ban xong vi ve 3 trieu", _main.jobs.gold == 3000000)
			_check("offline ban xong owned het ao-dai",
				not _main.economy.owned.has("ao-dai"))
			_check("offline khong tao pending ban moi", _main._pending_shop_sell.is_empty())
			_check("offline toast bao da ban + nhan 1 trieu",
				String(_main._toast.text).contains("Đã bán")
				and String(_main._toast.text).contains("1.000.000"), String(_main._toast.text))
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (5) Cleaner _clean_shop_log_entry voi kind sell/buy.
func _phase5(now: int) -> void:
	if _step == 0:
		var probe := PxbServer.new()
		var good_sell := probe._clean_shop_log_entry({"player_id": "player-a",
			"item_id": "ao-dai", "kind": "sell", "price_received": 1000000,
			"price_paid": 0, "fame_gained": 0, "at_ms": 1500,
			"discount_applied": 0, "discount_claimed": 0})
		_check("clean shop_log: muc sell du truong giu kind sell + price_received",
			not good_sell.is_empty() and String(good_sell.get("kind", "")) == "sell"
			and int(good_sell.get("price_received", -1)) == 1000000
			and int(good_sell.get("price_paid", -1)) == 0, str(good_sell))
		var no_received := probe._clean_shop_log_entry({"player_id": "player-a",
			"item_id": "ao-dai", "kind": "sell",
			"price_paid": 0, "fame_gained": 0, "at_ms": 1500,
			"discount_applied": 0, "discount_claimed": 0})
		_check("clean shop_log: muc sell thieu price_received -> bo",
			no_received.is_empty())
		var zero_received := probe._clean_shop_log_entry({"player_id": "player-a",
			"item_id": "ao-dai", "kind": "sell", "price_received": 0,
			"price_paid": 0, "fame_gained": 0, "at_ms": 1500,
			"discount_applied": 0, "discount_claimed": 0})
		_check("clean shop_log: muc sell price_received 0 -> bo",
			zero_received.is_empty())
		var bad_kind := probe._clean_shop_log_entry({"player_id": "player-a",
			"item_id": "ao-dai", "kind": "xxx", "price_received": 1000000,
			"price_paid": 0, "fame_gained": 0, "at_ms": 1500,
			"discount_applied": 0, "discount_claimed": 0})
		_check("clean shop_log: kind xxx -> bo", bad_kind.is_empty())
		var old_buy := probe._clean_shop_log_entry({"player_id": "player-a",
			"item_id": "ao-dai", "price_paid": 2000000,
			"fame_gained": 0, "at_ms": 1500,
			"discount_applied": 0, "discount_claimed": 0})
		_check("clean shop_log: muc buy cu khong kind -> kind buy",
			not old_buy.is_empty() and String(old_buy.get("kind", "")) == "buy", str(old_buy))
		var old_buy2 := probe._clean_shop_log_entry({"player_id": "player-a",
			"item_id": "ao-dai", "kind": "buy", "price_paid": 2000000,
			"fame_gained": 0, "at_ms": 1500,
			"discount_applied": 0, "discount_claimed": 0})
		_check("clean shop_log: muc buy cu khong price_received -> price_received 0",
			not old_buy2.is_empty() and int(old_buy2.get("price_received", -1)) == 0, str(old_buy2))
		probe.free()
		_check("hoan tat vong 86", true)
		_finish()
