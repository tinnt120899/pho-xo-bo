extends SceneTree
## G4 R84 SERVER PERSISTENCE LOGS TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r84_server_persistence_logs_test.gd
## Kiem tra vong 84 (G4 §105 — persistence 3 log: trade_log +
## auction_log + shop_log qua restart): cleaners 3 log moi, save/
## load vong tron 3 log, cap 100 moi loai, file v83 cu van nap
## duoc (3 log rong), entry sai bi loc, file hong giu nguyen
## state; socket that: trade chot / shop mua / phien dong ghi
## log, stop + restart giu du 3 log (trade da chot khong gui
## lai, phien da dong khong mo lai), autosave 5s ghi shop_log.
## In "G4 R84 SERVER PERSISTENCE LOGS TEST: n/n PASS".
## THU TU SOCKET QUAN TRONG: client tu sync ledger ngay khi
## nhan welcome (pxb_online.gd _handle_ws_message) — neu C noi
## tui/vi tu dau thi server da co entry ledger truoc khi tao
## auction (chan khong-du-do-cho neu khong co mon) VA tien ban
## dau gia (+142.500) ve vi C lam lech baseline sync sau do.
## Vi vay C CHI noi tui/vi o phase 3/6, ngay truoc khi sync
## ledger de shop_buy (nhu r77); luc tao auction C chua co
## entry ledger nen tao phien thoai mai nhu r83.

const TEST_PORT := 18785
const STATE_PATH := "/tmp/pxb-r84-state.json"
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
var _cb: PxbOnline = null
var _cc: PxbOnline = null
var _inv_c: PxbInventory = null
var _eco_c: PxbEconomy = null
var _trade_id := ""
var _auction_id := ""
var _offer_b := 0
var _last_offer_b := {}
var _offered_a := 0
var _last_offered_a := {}
var _hist_a := 0
var _last_hist_a: Array = []
var _hist_b := 0
var _last_hist_b: Array = []
var _hist_c := 0
var _last_hist_c: Array = []
var _completed_a := 0
var _last_completed_a := {}
var _completed_b := 0
var _last_completed_b := {}
var _trade_err_a := 0
var _trade_err_b := 0
var _closed_b := 0
var _last_closed_b := {}
var _created_c := 0
var _last_created_c := {}
var _ledger_acks_c := 0
var _last_ledger_ack_c := {}
var _shop_acks_c := 0
var _last_shop_ack_c := {}
var _auction_lists_c := 0
var _last_auction_list_c: Array = []
var _auction_err_c := 0
var _last_auction_err_c := ""
var _autosave_check_at := 0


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
	if _cb != null and is_instance_valid(_cb):
		_cb.queue_free()
	if _cc != null and is_instance_valid(_cc):
		_cc.queue_free()
	if _server != null and is_instance_valid(_server):
		if _server.running:
			_server.stop_server()
		_server.queue_free()
	print("G4 R84 SERVER PERSISTENCE LOGS TEST: %d/%d PASS" % [_pass, _pass + _fail])
	quit(0 if _fail == 0 else 1)


func _on_a_offered(trade: Dictionary) -> void:
	_offered_a += 1
	_last_offered_a = trade


func _on_a_hist(messages: Array) -> void:
	_hist_a += 1
	_last_hist_a = messages


func _on_a_completed(trade: Dictionary) -> void:
	_completed_a += 1
	_last_completed_a = trade


func _on_a_trade_error(_reason: String) -> void:
	_trade_err_a += 1


func _on_b_offer(offer: Dictionary) -> void:
	_offer_b += 1
	_last_offer_b = offer


func _on_b_hist(messages: Array) -> void:
	_hist_b += 1
	_last_hist_b = messages


func _on_b_completed(trade: Dictionary) -> void:
	_completed_b += 1
	_last_completed_b = trade


func _on_b_trade_error(_reason: String) -> void:
	_trade_err_b += 1


func _on_b_auction_closed(auction: Dictionary) -> void:
	_closed_b += 1
	_last_closed_b = auction


func _on_c_hist(messages: Array) -> void:
	_hist_c += 1
	_last_hist_c = messages


func _on_c_auction_created(auction: Dictionary) -> void:
	_created_c += 1
	_last_created_c = auction


func _on_c_ledger_ack(ack: Dictionary) -> void:
	_ledger_acks_c += 1
	_last_ledger_ack_c = ack


func _on_c_shop_ack(ack: Dictionary) -> void:
	_shop_acks_c += 1
	_last_shop_ack_c = ack


func _on_c_auction_list(auctions: Array) -> void:
	_auction_lists_c += 1
	_last_auction_list_c = auctions


func _on_c_auction_error(reason: String) -> void:
	_auction_err_c += 1
	_last_auction_err_c = reason


func _send_raw(c: PxbOnline, payload: Dictionary) -> bool:
	if c == null or c.ws_peer == null:
		return false
	return c.ws_peer.put_packet(JSON.stringify(payload).to_utf8_buffer()) == OK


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


func _ledger_money(player_id: String) -> int:
	var e: Variant = _server.ledger.get(player_id, {})
	if e is Dictionary:
		return int((e as Dictionary).get("money", -1))
	return -1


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


# Client A/B KHONG noi tui/vi (trade validate theo duong "chua
# dong bo thi cho qua" cua server). Client C NOI tui/vi de sync
# ledger truoc khi shop_buy (nhu r77).
func _new_client_a() -> void:
	if _ca != null:
		_ca.free()
		_ca = null
	_offered_a = 0
	_last_offered_a = {}
	_hist_a = 0
	_last_hist_a = []
	_completed_a = 0
	_last_completed_a = {}
	_trade_err_a = 0
	_ca = PxbOnline.new()
	root.add_child(_ca)
	_ca.ws_ledger_auto_sync = false
	_ca.ws_trade_offered_sent.connect(_on_a_offered)
	_ca.ws_chat_history_received.connect(_on_a_hist)
	_ca.ws_trade_completed.connect(_on_a_completed)
	_ca.ws_trade_error.connect(_on_a_trade_error)


func _new_client_b() -> void:
	if _cb != null:
		_cb.free()
		_cb = null
	_offer_b = 0
	_last_offer_b = {}
	_hist_b = 0
	_last_hist_b = []
	_completed_b = 0
	_last_completed_b = {}
	_trade_err_b = 0
	_closed_b = 0
	_last_closed_b = {}
	_cb = PxbOnline.new()
	root.add_child(_cb)
	_cb.ws_ledger_auto_sync = false
	_cb.ws_trade_offer_received.connect(_on_b_offer)
	_cb.ws_chat_history_received.connect(_on_b_hist)
	_cb.ws_trade_completed.connect(_on_b_completed)
	_cb.ws_trade_error.connect(_on_b_trade_error)
	_cb.ws_auction_closed.connect(_on_b_auction_closed)


func _new_client_c() -> void:
	if _cc != null:
		_cc.free()
		_cc = null
	_hist_c = 0
	_last_hist_c = []
	_created_c = 0
	_last_created_c = {}
	_ledger_acks_c = 0
	_last_ledger_ack_c = {}
	_shop_acks_c = 0
	_last_shop_ack_c = {}
	_auction_lists_c = 0
	_last_auction_list_c = []
	_auction_err_c = 0
	_last_auction_err_c = ""
	_cc = PxbOnline.new()
	root.add_child(_cc)
	_cc.ws_ledger_auto_sync = false
	_cc.ws_chat_history_received.connect(_on_c_hist)
	_cc.ws_auction_created.connect(_on_c_auction_created)
	_cc.ws_ledger_sync_acked.connect(_on_c_ledger_ack)
	_cc.ws_shop_buy_acked.connect(_on_c_shop_ack)
	_cc.ws_auction_list.connect(_on_c_auction_list)
	_cc.ws_auction_error.connect(_on_c_auction_error)


func _good_trade() -> Dictionary:
	return {"trade_id": "trade-1", "from_peer": 5,
		"from_player_id": "player-a", "to_peer": 7,
		"to_player_id": "player-b", "give_item_id": "",
		"give_money": 50000, "want_item_id": "com-tam",
		"want_money": 0, "created_at_ms": 1000}


func _good_trade_log() -> Dictionary:
	var e := _good_trade()
	e["completed_at_ms"] = 2000
	e["ledger"] = {"settled": true, "from_money": 50000}
	return e


func _good_auction() -> Dictionary:
	return {"auction_id": "auc-1", "seller_peer": 9,
		"seller_player_id": "player-c", "item_id": "dien-thoai-cu",
		"start_price": 100000, "current_bid": 150000,
		"current_bidder_player_id": "player-b",
		"created_at_ms": 1000, "ends_at_ms": 3601000}


func _good_auction_log() -> Dictionary:
	var e := _good_auction()
	e["winner_player_id"] = "player-b"
	e["hammer_price"] = 150000
	e["fee_vnd"] = 7500
	e["seller_receives_vnd"] = 142500
	e["closed_at_ms"] = 3000
	e["ledger"] = {"winner_paid": 150000, "seller_received": 142500,
		"fee_vnd": 7500, "item_transferred": true}
	return e


func _good_shop_log() -> Dictionary:
	return {"player_id": "player-c", "item_id": "ao-dai",
		"price_paid": 2000000, "fame_gained": 0, "at_ms": 1500,
		"discount_applied": 10, "discount_claimed": 10}


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	_delete_state_file()
	# --- Unit thuan (khong can mang): 3 cleaners moi, save/load
	# vong tron 3 log, cap 100, file v83 cu, loc entry sai, file
	# hong.
	var probe := PxbServer.new()
	probe.state_file_path = STATE_PATH
	_check("load khi chua co file -> chua-co-file",
		String(probe.load_state().get("reason", "")) == "chua-co-file")
	# (1) Cleaner trade_log.
	var good_tlog := probe._clean_trade_log_entry(_good_trade_log())
	_check("clean trade_log hop le giu du",
		String(good_tlog.get("trade_id", "")) == "trade-1"
		and int(good_tlog.get("give_money", -1)) == 50000
		and String(good_tlog.get("want_item_id", "")) == "com-tam"
		and int(good_tlog.get("created_at_ms", -1)) == 1000
		and int(good_tlog.get("completed_at_ms", -1)) == 2000, str(good_tlog))
	_check("clean trade_log peer cu 5/7 -> -1/-1",
		int(good_tlog.get("from_peer", 0)) == -1
		and int(good_tlog.get("to_peer", 0)) == -1, str(good_tlog))
	_check("clean trade_log ledger dict giu nguyen",
		bool((good_tlog.get("ledger", {}) as Dictionary).get("settled", false))
		and int((good_tlog.get("ledger", {}) as Dictionary).get("from_money", -1)) == 50000,
		str(good_tlog))
	var bad_tlog := _good_trade_log()
	bad_tlog.erase("completed_at_ms")
	_check("clean trade_log thieu completed_at_ms -> bo",
		probe._clean_trade_log_entry(bad_tlog).is_empty())
	bad_tlog = _good_trade_log()
	bad_tlog["completed_at_ms"] = -1
	_check("clean trade_log completed_at_ms am -> bo",
		probe._clean_trade_log_entry(bad_tlog).is_empty())
	bad_tlog = _good_trade_log()
	bad_tlog["to_player_id"] = ""
	_check("clean trade_log trade sai (to rong) -> bo",
		probe._clean_trade_log_entry(bad_tlog).is_empty())
	bad_tlog = _good_trade_log()
	bad_tlog["ledger"] = "khong-phai-dict"
	_check("clean trade_log ledger sai kieu -> bo",
		probe._clean_trade_log_entry(bad_tlog).is_empty())
	var no_ledger_tlog := _good_trade_log()
	no_ledger_tlog.erase("ledger")
	var kept_tlog := probe._clean_trade_log_entry(no_ledger_tlog)
	_check("clean trade_log khong co ledger -> van giu",
		not kept_tlog.is_empty() and not kept_tlog.has("ledger")
		and int(kept_tlog.get("completed_at_ms", -1)) == 2000, str(kept_tlog))
	# (2) Cleaner auction_log.
	var good_alog := probe._clean_auction_log_entry(_good_auction_log())
	_check("clean auction_log hop le giu du",
		String(good_alog.get("auction_id", "")) == "auc-1"
		and String(good_alog.get("winner_player_id", "")) == "player-b"
		and int(good_alog.get("hammer_price", -1)) == 150000
		and int(good_alog.get("fee_vnd", -1)) == 7500
		and int(good_alog.get("seller_receives_vnd", -1)) == 142500
		and int(good_alog.get("closed_at_ms", -1)) == 3000, str(good_alog))
	_check("clean auction_log seller_peer cu -> -1",
		int(good_alog.get("seller_peer", 0)) == -1, str(good_alog))
	var no_winner_alog := _good_auction_log()
	no_winner_alog["winner_player_id"] = ""
	no_winner_alog["hammer_price"] = 0
	no_winner_alog["fee_vnd"] = 0
	no_winner_alog["seller_receives_vnd"] = 0
	var kept_alog := probe._clean_auction_log_entry(no_winner_alog)
	_check("clean auction_log winner rong (khong ai dau) van giu",
		not kept_alog.is_empty()
		and String(kept_alog.get("winner_player_id", "x")) == ""
		and int(kept_alog.get("hammer_price", -1)) == 0, str(kept_alog))
	var bad_alog := _good_auction_log()
	bad_alog.erase("closed_at_ms")
	_check("clean auction_log thieu closed_at_ms -> bo",
		probe._clean_auction_log_entry(bad_alog).is_empty())
	bad_alog = _good_auction_log()
	bad_alog["hammer_price"] = -5
	_check("clean auction_log hammer_price am -> bo",
		probe._clean_auction_log_entry(bad_alog).is_empty())
	bad_alog = _good_auction_log()
	bad_alog["fee_vnd"] = -1
	_check("clean auction_log fee_vnd am -> bo",
		probe._clean_auction_log_entry(bad_alog).is_empty())
	bad_alog = _good_auction_log()
	bad_alog["ledger"] = "khong-phai-dict"
	_check("clean auction_log ledger sai kieu -> bo",
		probe._clean_auction_log_entry(bad_alog).is_empty())
	var no_ledger_alog := _good_auction_log()
	no_ledger_alog.erase("ledger")
	var kept_alog2 := probe._clean_auction_log_entry(no_ledger_alog)
	_check("clean auction_log khong co ledger -> van giu",
		not kept_alog2.is_empty() and not kept_alog2.has("ledger")
		and int(kept_alog2.get("hammer_price", -1)) == 150000, str(kept_alog2))
	# (3) Cleaner shop_log.
	var good_slog := probe._clean_shop_log_entry(_good_shop_log())
	_check("clean shop_log hop le giu du",
		String(good_slog.get("player_id", "")) == "player-c"
		and String(good_slog.get("item_id", "")) == "ao-dai"
		and int(good_slog.get("price_paid", -1)) == 2000000
		and int(good_slog.get("fame_gained", -1)) == 0
		and int(good_slog.get("at_ms", -1)) == 1500
		and int(good_slog.get("discount_applied", -1)) == 10
		and int(good_slog.get("discount_claimed", -1)) == 10, str(good_slog))
	var no_disc_slog := _good_shop_log()
	no_disc_slog.erase("discount_applied")
	no_disc_slog.erase("discount_claimed")
	var kept_slog := probe._clean_shop_log_entry(no_disc_slog)
	_check("clean shop_log thieu 2 discount -> 0/0",
		not kept_slog.is_empty()
		and int(kept_slog.get("discount_applied", -1)) == 0
		and int(kept_slog.get("discount_claimed", -1)) == 0, str(kept_slog))
	var bad_slog := _good_shop_log()
	bad_slog["price_paid"] = -1
	_check("clean shop_log price_paid am -> bo",
		probe._clean_shop_log_entry(bad_slog).is_empty())
	bad_slog = _good_shop_log()
	bad_slog["discount_applied"] = 51
	_check("clean shop_log discount_applied 51 -> bo",
		probe._clean_shop_log_entry(bad_slog).is_empty())
	bad_slog = _good_shop_log()
	bad_slog["discount_claimed"] = 51
	_check("clean shop_log discount_claimed 51 -> bo",
		probe._clean_shop_log_entry(bad_slog).is_empty())
	bad_slog = _good_shop_log()
	bad_slog["item_id"] = ""
	_check("clean shop_log item_id rong -> bo",
		probe._clean_shop_log_entry(bad_slog).is_empty())
	bad_slog = _good_shop_log()
	bad_slog["player_id"] = ""
	_check("clean shop_log player_id rong -> bo",
		probe._clean_shop_log_entry(bad_slog).is_empty())
	# (4) Save/load vong tron: ngay + ledger + trades + auctions
	# + chat_log + 3 log moi.
	probe.debug_set_server_day(9)
	probe.ledger = {"player-z": {"money": 123456, "items": {"com-tam": 2},
		"reserved": 0, "owned": {"ao-dai": 1}}}
	probe.trades = {"trade-1": _good_trade()}
	probe.auctions = {"auc-1": _good_auction()}
	probe.chat_log = [{"type": "chat", "from_peer": 3,
		"player_id": "player-a", "name": "An",
		"text": "Xin chao ca nha", "at_ms": 1000}]
	probe.trade_log = [_good_trade_log()]
	probe.auction_log = [_good_auction_log()]
	probe.shop_log = [_good_shop_log()]
	var saved: Dictionary = probe.save_state()
	_check("save_state ok", bool(saved.get("ok", false)), str(saved))
	_check("save_state xoa dirty", not probe.data().get("state_dirty", true))
	var raw_saved := _read_state_file()
	_check("file JSON co key trade_log 1 muc",
		(raw_saved.get("trade_log", []) as Array).size() == 1, str(raw_saved.keys()))
	_check("file JSON co key auction_log 1 muc",
		(raw_saved.get("auction_log", []) as Array).size() == 1)
	_check("file JSON co key shop_log 1 muc",
		(raw_saved.get("shop_log", []) as Array).size() == 1)
	var probe2 := PxbServer.new()
	probe2.state_file_path = STATE_PATH
	var loaded: Dictionary = probe2.load_state()
	_check("load_state ok", bool(loaded.get("ok", false)), str(loaded))
	_check("load: ngay 9 duoc nap lai", probe2.server_day() == 9)
	_check("load: trade_log 1 muc dung trade_id",
		probe2.trade_log.size() == 1
		and String((probe2.trade_log[0] as Dictionary).get("trade_id", "")) == "trade-1",
		str(probe2.trade_log))
	_check("load: trade_log completed_at_ms 2000 giu",
		int((probe2.trade_log[0] as Dictionary).get("completed_at_ms", -1)) == 2000)
	_check("load: trade_log peer -1/-1",
		int((probe2.trade_log[0] as Dictionary).get("from_peer", 0)) == -1
		and int((probe2.trade_log[0] as Dictionary).get("to_peer", 0)) == -1)
	_check("load: trade_log ledger giu",
		bool(((probe2.trade_log[0] as Dictionary).get("ledger", {}) as Dictionary).get("settled", false)))
	_check("load: auction_log winner player-b + hammer/fee/receives giu",
		probe2.auction_log.size() == 1
		and String((probe2.auction_log[0] as Dictionary).get("winner_player_id", "")) == "player-b"
		and int((probe2.auction_log[0] as Dictionary).get("hammer_price", -1)) == 150000
		and int((probe2.auction_log[0] as Dictionary).get("fee_vnd", -1)) == 7500
		and int((probe2.auction_log[0] as Dictionary).get("seller_receives_vnd", -1)) == 142500,
		str(probe2.auction_log))
	_check("load: shop_log item ao-dai + price 2 trieu giu",
		probe2.shop_log.size() == 1
		and String((probe2.shop_log[0] as Dictionary).get("item_id", "")) == "ao-dai"
		and int((probe2.shop_log[0] as Dictionary).get("price_paid", -1)) == 2000000,
		str(probe2.shop_log))
	_check("load: shop_log discount 10/10 giu",
		int((probe2.shop_log[0] as Dictionary).get("discount_applied", -1)) == 10
		and int((probe2.shop_log[0] as Dictionary).get("discount_claimed", -1)) == 10)
	_check("load: data() 3 dem 1/1/1",
		int(probe2.data().get("trade_completed_count", -1)) == 1
		and int(probe2.data().get("auction_closed_count", -1)) == 1
		and int(probe2.data().get("shop_buy_count", -1)) == 1, str(probe2.data()))
	probe.free()
	probe2.free()
	# (5) Cap 100 moi loai log khi load file co 101 muc.
	var cap_tlog: Array = []
	var cap_alog: Array = []
	var cap_slog: Array = []
	for i in range(101):
		var et := _good_trade_log()
		et["trade_id"] = "trade-cap-%d" % i
		cap_tlog.append(et)
		var ea := _good_auction_log()
		ea["auction_id"] = "auc-cap-%d" % i
		cap_alog.append(ea)
		var es := _good_shop_log()
		es["at_ms"] = 1500 + i
		cap_slog.append(es)
	var now_ms := int(Time.get_unix_time_from_system() * 1000.0)
	_write_state_file({"version": 1, "server_day_base": 9,
		"server_day_started_ms": now_ms, "day_length_ms": 1800000,
		"ledger": {}, "holds": {}, "trades": {}, "auctions": {},
		"chat_log": [], "trade_log": cap_tlog,
		"auction_log": cap_alog, "shop_log": cap_slog})
	var probe_cap := PxbServer.new()
	probe_cap.state_file_path = STATE_PATH
	var loaded_cap: Dictionary = probe_cap.load_state()
	_check("load file 101 muc/log ok", bool(loaded_cap.get("ok", false)), str(loaded_cap))
	_check("cap 100 ca 3 log",
		probe_cap.trade_log.size() == 100
		and probe_cap.auction_log.size() == 100
		and probe_cap.shop_log.size() == 100,
		"%d/%d/%d" % [probe_cap.trade_log.size(), probe_cap.auction_log.size(), probe_cap.shop_log.size()])
	probe_cap.free()
	# (6) Tuong thich file v83 (khong co 3 key log moi).
	_write_state_file({"version": 1, "server_day_base": 1,
		"server_day_started_ms": now_ms, "day_length_ms": 1800000,
		"ledger": {"player-z": {"money": 777, "items": {},
			"reserved": 0, "owned": {}}}, "holds": {},
		"trades": {}, "auctions": {}, "chat_log": []})
	var probe_v83 := PxbServer.new()
	probe_v83.state_file_path = STATE_PATH
	var loaded_v83: Dictionary = probe_v83.load_state()
	_check("load file v83 ok", bool(loaded_v83.get("ok", false)), str(loaded_v83))
	_check("load file v83 ngay 1", probe_v83.server_day() == 1)
	_check("load file v83 ledger nap duoc",
		int((probe_v83.ledger.get("player-z", {}) as Dictionary).get("money", -1)) == 777)
	_check("load file v83 3 log deu rong",
		probe_v83.trade_log.is_empty() and probe_v83.auction_log.is_empty()
		and probe_v83.shop_log.is_empty())
	probe_v83.free()
	# (7) Entry sai bi loc, giu cai tot (moi loai 1 tot + 1 xau).
	var bad_trade2 := _good_trade_log()
	bad_trade2["give_money"] = -5
	var bad_auction2 := _good_auction_log()
	bad_auction2["start_price"] = 500
	var bad_shop2 := _good_shop_log()
	bad_shop2["price_paid"] = -1
	_write_state_file({"version": 1, "server_day_base": 9,
		"server_day_started_ms": now_ms, "day_length_ms": 1800000,
		"ledger": {}, "holds": {}, "trades": {}, "auctions": {},
		"chat_log": [], "trade_log": [_good_trade_log(), bad_trade2],
		"auction_log": [_good_auction_log(), bad_auction2],
		"shop_log": [_good_shop_log(), bad_shop2]})
	var probe_f := PxbServer.new()
	probe_f.state_file_path = STATE_PATH
	var loaded_f: Dictionary = probe_f.load_state()
	_check("load file loc entry ok", bool(loaded_f.get("ok", false)), str(loaded_f))
	_check("loc entry: chi giu trade_log tot",
		probe_f.trade_log.size() == 1
		and String((probe_f.trade_log[0] as Dictionary).get("trade_id", "")) == "trade-1",
		str(probe_f.trade_log))
	_check("loc entry: chi giu auction_log tot",
		probe_f.auction_log.size() == 1
		and String((probe_f.auction_log[0] as Dictionary).get("auction_id", "")) == "auc-1",
		str(probe_f.auction_log))
	_check("loc entry: chi giu shop_log tot",
		probe_f.shop_log.size() == 1
		and int((probe_f.shop_log[0] as Dictionary).get("price_paid", -1)) == 2000000,
		str(probe_f.shop_log))
	probe_f.free()
	# (8) File hong: load bao file-hong, state giu nguyen.
	var wf := FileAccess.open(STATE_PATH, FileAccess.WRITE)
	wf.store_string("khong-phai-json{{{")
	wf.close()
	var probe3 := PxbServer.new()
	probe3.state_file_path = STATE_PATH
	var bad: Dictionary = probe3.load_state()
	_check("load file hong -> file-hong, khong crash",
		not bool(bad.get("ok", true)) and String(bad.get("reason", "")) == "file-hong", str(bad))
	_check("load file hong khong doi ngay (van 1)", probe3.server_day() == 1)
	_check("load file hong 3 log rong",
		probe3.trade_log.is_empty() and probe3.auction_log.is_empty()
		and probe3.shop_log.is_empty())
	probe3.free()
	_delete_state_file()
	# Server that + client A/B/C (socket loopback).
	_inv_c = PxbInventory.new()
	_eco_c = PxbEconomy.new()
	_eco_c.money = 5000000
	_server = PxbServer.new()
	_server.state_file_path = STATE_PATH
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18785", bool(r.get("ok", false)), str(r))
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
	if _cb != null:
		_cb.poll_ws()
	if _cc != null:
		_cc.poll_ws()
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
		7:
			_phase7(now)


# (0) Noi ca 3 client A/B/C, doi presence du 3 nguoi.
func _phase0(now: int) -> void:
	if _frame < 3:
		return
	match _step:
		0:
			_new_client_a()
			_new_client_b()
			_new_client_c()
			var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-a", "An", "mat-khau-test")
			_check("client A noi WS cong 18785", bool(ra.get("ok", false)), str(ra))
			var rb: Dictionary = _cb.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-b", "Bình", "mat-khau-test")
			_check("client B noi WS cong 18785", bool(rb.get("ok", false)), str(rb))
			var rc: Dictionary = _cc.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-c", "Chi", "mat-khau-test")
			_check("client C noi WS cong 18785", bool(rc.get("ok", false)), str(rc))
			_step = 1
		1:
			if not _ca.is_ws_connected() or not _cb.is_ws_connected() or not _cc.is_ws_connected():
				return
			if _ca.ws_players.size() < 3:
				return
			_check("ca 3 client deu thay presence 3 nguoi", _ca.ws_players.size() == 3)
			_phase = 1
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (1) A chat 1 tin; A offer trade cho B, B accept -> trade_log.
func _phase1(now: int) -> void:
	match _step:
		0:
			_check("A chat raw -> ok", _send_raw(_ca, {"type": "chat", "text": "Xin chao ca nha"}))
			_step = 1
		1:
			if _server.chat_log.size() < 1:
				return
			_check("server chat_log 1 tin", _server.chat_log.size() == 1, str(_server.chat_log))
			_check("chat A dung noi dung",
				String((_server.chat_log[0] as Dictionary).get("text", "")) == "Xin chao ca nha")
			var res: Dictionary = _ca.send_ws_trade_offer("player-b", "", 50000, "com-tam", 0)
			_check("A gui trade_offer cho B -> ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _offer_b < 1 or _offered_a < 1:
				return
			_check("B nhan trade_offer dung 1 lan", _offer_b == 1, str(_offer_b))
			_check("A nhan trade_offered dung 1 lan", _offered_a == 1, str(_offered_a))
			_trade_id = String(_last_offer_b.get("trade_id", ""))
			_check("trade_id B nhan khop A gui",
				not _trade_id.is_empty() and _trade_id == String(_last_offered_a.get("trade_id", "")), _trade_id)
			_check("trade give_money 50000", int(_last_offer_b.get("give_money", -1)) == 50000, str(_last_offer_b))
			_check("server giu 1 trade dang cho", _server.trades.size() == 1)
			_check("B accept trade raw -> ok", _send_raw(_cb, {"type": "trade_accept", "trade_id": _trade_id}))
			_step = 3
		3:
			if _completed_a < 1 or _completed_b < 1:
				return
			_check("A nhan trade_completed dung 1 lan", _completed_a == 1, str(_completed_a))
			_check("B nhan trade_completed dung 1 lan", _completed_b == 1, str(_completed_b))
			_check("trade_completed dung trade_id",
				String(_last_completed_a.get("trade_id", "")) == _trade_id
				and String(_last_completed_b.get("trade_id", "")) == _trade_id)
			_check("khong co trade_error khi accept",
				_trade_err_a == 0 and _trade_err_b == 0,
				"a=%d b=%d" % [_trade_err_a, _trade_err_b])
			_check("server trades rong sau accept", _server.trades.is_empty())
			_check("server trade_log 1 muc", _server.trade_log.size() == 1, str(_server.trade_log))
			var done: Dictionary = _server.trade_log[0]
			_check("trade_log completed_at_ms > 0", int(done.get("completed_at_ms", -1)) > 0, str(done))
			_check("trade_log dung trade_id", String(done.get("trade_id", "")) == _trade_id, str(done))
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (2) C tao auction TRUOC khi sync ledger, B bid 150000, ep het
# han + dong -> auction_log (phi 5% = 7500). Ep ends_at_ms ve
# qua khu NHUNG van > created_at_ms: cleaner cua auction_log
# tai dung _clean_auction_entry (ends <= created bi loai khi
# load — muc dong that trong san xuat luon co ends = created +
# duration > created, nen chi ep kieu nay moi dung luat).
func _phase2(now: int) -> void:
	match _step:
		0:
			_check("C tao auction raw -> ok", _send_raw(_cc, {"type": "auction_create",
				"item_id": "dien-thoai-cu", "start_price": 100000, "duration_s": 3600}))
			_step = 1
		1:
			if _server.auctions.size() < 1:
				return
			_auction_id = String((_server.auctions.keys())[0])
			var auc: Dictionary = _server.auctions[_auction_id]
			_check("server giu 1 phien dau gia", _server.auctions.size() == 1)
			_check("auction item dien-thoai-cu", String(auc.get("item_id", "")) == "dien-thoai-cu")
			_check("auction chua ai dau gia", int(auc.get("current_bid", -1)) == 0)
			if _created_c < 1:
				return
			_check("C nhan auction_created dung 1 lan", _created_c == 1, str(_created_c))
			_check("khong co auction_error khi C tao phien", _auction_err_c == 0, _last_auction_err_c)
			_check("B bid 150000 raw -> ok", _send_raw(_cb, {"type": "auction_bid",
				"auction_id": _auction_id, "amount": 150000}))
			_step = 2
		2:
			var auc2: Dictionary = _server.auctions.get(_auction_id, {})
			if auc2.is_empty() or int(auc2.get("current_bid", -1)) != 150000:
				return
			var created_ms := int(auc2.get("created_at_ms", 0))
			var now_ms := _server._now_ms()
			if now_ms - created_ms < 2:
				return
			_check("auction current_bid 150000", int(auc2.get("current_bid", -1)) == 150000, str(auc2))
			_check("auction bidder la player-b", String(auc2.get("current_bidder_player_id", "")) == "player-b")
			_server.auctions[_auction_id]["ends_at_ms"] = (created_ms + now_ms) / 2
			_server._close_expired_auctions()
			_check("phien bien khoi auctions sau khi dong", not _server.auctions.has(_auction_id))
			_check("server auction_log 1 muc", _server.auction_log.size() == 1, str(_server.auction_log))
			var closed: Dictionary = _server.auction_log[0]
			_check("auction_log winner player-b", String(closed.get("winner_player_id", "")) == "player-b", str(closed))
			_check("auction_log hammer 150000", int(closed.get("hammer_price", -1)) == 150000, str(closed))
			_check("auction_log fee 7500 (5% so thuc tra)", int(closed.get("fee_vnd", -1)) == 7500, str(closed))
			_check("auction_log seller_receives 142500", int(closed.get("seller_receives_vnd", -1)) == 142500, str(closed))
			_check("auction_log closed_at_ms > 0", int(closed.get("closed_at_ms", -1)) > 0, str(closed))
			_check("auction_log co ledger, fee trong ledger 7500",
				(closed.get("ledger", {}) as Dictionary).has("fee_vnd")
				and int((closed.get("ledger", {}) as Dictionary).get("fee_vnd", -1)) == 7500, str(closed))
			_check("data() 3 dem 1/1/0 (chua mua)",
				int(_server.data().get("trade_completed_count", -1)) == 1
				and int(_server.data().get("auction_closed_count", -1)) == 1
				and int(_server.data().get("shop_buy_count", -1)) == 0, str(_server.data()))
			_step = 3
		3:
			if _closed_b < 1:
				return
			_check("B nhan auction_closed dung 1 lan", _closed_b == 1, str(_closed_b))
			_check("auction_closed dung auction_id",
				String(_last_closed_b.get("auction_id", "")) == _auction_id)
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (3) C noi tui/vi ROI sync ledger (nhu r77) roi mua ao-dai
# -> shop_log.
func _phase3(now: int) -> void:
	match _step:
		0:
			_cc.trade_inventory = _inv_c
			_cc.trade_economy = _eco_c
			var res: Dictionary = _cc.send_ws_ledger_sync()
			_check("C noi tui/vi + dong bo ledger truoc khi mua -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ledger_acks_c < 1:
				return
			_check("C nhan ledger_sync_ack money 5 trieu, khong stale",
				int(_last_ledger_ack_c.get("money", -1)) == 5000000
				and not bool(_last_ledger_ack_c.get("stale", true)), str(_last_ledger_ack_c))
			_check("server ledger C 5 trieu", _ledger_money("player-c") == 5000000)
			var res: Dictionary = _cc.send_ws_shop_buy("ao-dai", 0)
			_check("C mua ao-dai qua server -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _shop_acks_c < 1:
				return
			var ack := _last_shop_ack_c
			_check("C nhan shop_buy_ack ok", bool(ack.get("ok", false)), str(ack))
			_check("ack price_paid 2000000", int(ack.get("price_paid", -1)) == 2000000, str(ack))
			_check("ack money 3000000", int(ack.get("money", -1)) == 3000000, str(ack))
			_check("server ledger C 3000000", _ledger_money("player-c") == 3000000)
			_check("server shop_log 1 muc", _server.shop_log.size() == 1, str(_server.shop_log))
			var entry: Dictionary = _server.shop_log[0]
			_check("shop_log dung item ao-dai", String(entry.get("item_id", "")) == "ao-dai", str(entry))
			_check("shop_log price_paid 2000000", int(entry.get("price_paid", -1)) == 2000000, str(entry))
			_check("shop_log at_ms > 0", int(entry.get("at_ms", -1)) > 0, str(entry))
			_check("shop_log discount 0/0", int(entry.get("discount_applied", -1)) == 0
				and int(entry.get("discount_claimed", -1)) == 0, str(entry))
			_check("data() shop_buy_count 1", int(_server.data().get("shop_buy_count", -1)) == 1)
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (4) stop_server luu file: doc JSON tho kiem 3 log moi.
func _phase4(now: int) -> void:
	if _step == 0:
		_server.stop_server()
		var st := _read_state_file()
		_check("state file ton tai sau stop", not st.is_empty())
		var tl: Array = st.get("trade_log", [])
		_check("state file trade_log 1 muc dung trade_id",
			tl.size() == 1
			and String((tl[0] as Dictionary).get("trade_id", "")) == _trade_id, str(tl))
		_check("state file trade_log completed_at_ms > 0",
			tl.size() == 1 and int((tl[0] as Dictionary).get("completed_at_ms", -1)) > 0)
		var al: Array = st.get("auction_log", [])
		_check("state file auction_log 1 muc winner player-b + fee 7500",
			al.size() == 1
			and String((al[0] as Dictionary).get("winner_player_id", "")) == "player-b"
			and int((al[0] as Dictionary).get("fee_vnd", -1)) == 7500, str(al))
		var sl: Array = st.get("shop_log", [])
		_check("state file shop_log 1 muc ao-dai 2 trieu",
			sl.size() == 1
			and String((sl[0] as Dictionary).get("item_id", "")) == "ao-dai"
			and int((sl[0] as Dictionary).get("price_paid", -1)) == 2000000, str(sl))
		var cl: Array = st.get("chat_log", [])
		_check("state file chat_log 1 tin", cl.size() == 1, str(cl))
		_check("data() state_dirty false sau stop",
			not bool(_server.data().get("state_dirty", true)))
		if _ca != null:
			_ca.free()
			_ca = null
		if _cb != null:
			_cb.free()
			_cb = null
		if _cc != null:
			_cc.free()
			_cc = null
		_phase = 5
		_step = 0
		_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (5) Restart cong 18786: 3 log duoc nap lai; A/B/C hello lai —
# trade da chot KHONG gui lai, phien da dong KHONG mo lai.
func _phase5(now: int) -> void:
	match _step:
		0:
			var r: Dictionary = _restart_server(18786)
			_check("server restart mo cong 18786", bool(r.get("ok", false)), str(r))
			_check("restart: data() 3 dem 1/1/1",
				int(_server.data().get("trade_completed_count", -1)) == 1
				and int(_server.data().get("auction_closed_count", -1)) == 1
				and int(_server.data().get("shop_buy_count", -1)) == 1, str(_server.data()))
			_check("restart: trade_log 1 muc", _server.trade_log.size() == 1, str(_server.trade_log))
			if _server.trade_log.size() == 1:
				var tl: Dictionary = _server.trade_log[0]
				_check("restart: trade_log giu trade_id + completed > 0 + peer -1",
					String(tl.get("trade_id", "")) == _trade_id
					and int(tl.get("completed_at_ms", -1)) > 0
					and int(tl.get("from_peer", 0)) == -1
					and int(tl.get("to_peer", 0)) == -1, str(tl))
			_check("restart: auction_log 1 muc", _server.auction_log.size() == 1, str(_server.auction_log))
			if _server.auction_log.size() == 1:
				var al: Dictionary = _server.auction_log[0]
				_check("restart: auction_log giu winner/hammer/fee",
					String(al.get("winner_player_id", "")) == "player-b"
					and int(al.get("hammer_price", -1)) == 150000
					and int(al.get("fee_vnd", -1)) == 7500, str(al))
			_check("restart: shop_log 1 muc", _server.shop_log.size() == 1, str(_server.shop_log))
			if _server.shop_log.size() == 1:
				var sl: Dictionary = _server.shop_log[0]
				_check("restart: shop_log giu item/price",
					String(sl.get("item_id", "")) == "ao-dai"
					and int(sl.get("price_paid", -1)) == 2000000, str(sl))
			_check("restart: trades rong (trade da chot khong mo lai)", _server.trades.is_empty())
			_check("restart: auctions rong (phien da dong khong mo lai)", _server.auctions.is_empty())
			_new_client_a()
			var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % _port, "player-a", "An", "mat-khau-test")
			_check("client A noi lai cong 18786", bool(ra.get("ok", false)), str(ra))
			_step = 1
		1:
			if not _ca.is_ws_connected():
				return
			if _hist_a < 1:
				return
			_check("A hello lai nhan chat_history 1 tin", _last_hist_a.size() == 1, str(_last_hist_a))
			_check("A hello lai khong nhan trade_offered moi", _offered_a == 0, str(_offered_a))
			_new_client_b()
			var rb: Dictionary = _cb.connect_ws("ws://127.0.0.1:%d" % _port, "player-b", "Bình", "mat-khau-test")
			_check("client B noi lai cong 18786", bool(rb.get("ok", false)), str(rb))
			_step = 2
		2:
			if not _cb.is_ws_connected():
				return
			if _hist_b < 1:
				return
			_check("B hello lai nhan chat_history 1 tin", _last_hist_b.size() == 1, str(_last_hist_b))
			_check("B hello lai khong nhan trade_offer moi", _offer_b == 0, str(_offer_b))
			_new_client_c()
			var rc: Dictionary = _cc.connect_ws("ws://127.0.0.1:%d" % _port, "player-c", "Chi", "mat-khau-test")
			_check("client C noi lai cong 18786", bool(rc.get("ok", false)), str(rc))
			_step = 3
		3:
			if not _cc.is_ws_connected():
				return
			if _ca.ws_players.size() < 3:
				return
			_check("C xin auction_list raw -> ok", _send_raw(_cc, {"type": "auction_list"}))
			_step = 4
		4:
			if _auction_lists_c < 1:
				return
			_check("auction_list rong sau restart (phien da dong)", _last_auction_list_c.is_empty(),
				str(_last_auction_list_c))
			_phase = 6
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (6) Sau restart: C noi tui/vi + mua ao-dai lan 2, autosave
# 5s ghi file.
func _phase6(now: int) -> void:
	match _step:
		0:
			_cc.trade_inventory = _inv_c
			_cc.trade_economy = _eco_c
			var res: Dictionary = _cc.send_ws_ledger_sync()
			_check("C noi tui/vi + dong bo ledger lai sau restart -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _ledger_acks_c < 1:
				return
			_check("C nhan ledger_sync_ack money 3 trieu (sau lan mua 1)",
				int(_last_ledger_ack_c.get("money", -1)) == 3000000
				and not bool(_last_ledger_ack_c.get("stale", true)), str(_last_ledger_ack_c))
			var res: Dictionary = _cc.send_ws_shop_buy("ao-dai", 0)
			_check("C mua ao-dai lan 2 -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			if _shop_acks_c < 1:
				return
			var ack := _last_shop_ack_c
			_check("C nhan shop_buy_ack lan 2 ok", bool(ack.get("ok", false)), str(ack))
			_check("ack lan 2 money 1000000", int(ack.get("money", -1)) == 1000000, str(ack))
			_check("server shop_log 2 muc trong bo nho", _server.shop_log.size() == 2, str(_server.shop_log))
			_autosave_check_at = now + 6000
			_step = 3
		3:
			if now < _autosave_check_at:
				return
			var st := _read_state_file()
			var sl: Array = st.get("shop_log", [])
			_check("autosave: file co shop_log 2 muc", sl.size() == 2, str(sl.size()))
			_check("autosave: file shop_log muc 2 dung ao-dai 2 trieu",
				sl.size() == 2
				and String((sl[1] as Dictionary).get("item_id", "")) == "ao-dai"
				and int((sl[1] as Dictionary).get("price_paid", -1)) == 2000000, str(sl))
			_check("autosave: data() state_dirty false",
				not bool(_server.data().get("state_dirty", true)))
			_phase = 7
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (7) Ket thuc.
func _phase7(now: int) -> void:
	_check("hoan tat vong 84", true)
	_finish()
