extends SceneTree
## G4 R83 SERVER PERSISTENCE TRADES TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r83_server_persistence_trades_test.gd
## Kiem tra vong 83 (G4 §104 — persistence trades dang cho +
## auctions dang mo + chat_log qua restart): cleaners dat peer ve
## -1, save/load vong tron, file v82 cu van nap duoc, entry sai bi
## loc, file hong giu nguyen state; socket that: trade/auction/
## chat song qua stop + restart, rebind theo player_id khi hello
## lai (gui lai trade_offer/trade_offered + chat_history), accept
## sau restart duoc, phien het han dong o poll dau, autosave 5s.
## In "G4 R83 SERVER PERSISTENCE TRADES TEST: n/n PASS".

const TEST_PORT := 18783
const STATE_PATH := "/tmp/pxb-r83-state.json"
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
var _auction_lists_c := 0
var _last_auction_list_c: Array = []
var _autosave_check_at := 0
var _autosave_chat := "Tin moi sau restart"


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
	print("G4 R83 SERVER PERSISTENCE TRADES TEST: %d/%d PASS" % [_pass, _pass + _fail])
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


func _on_c_hist(messages: Array) -> void:
	_hist_c += 1
	_last_hist_c = messages


func _on_c_auction_list(auctions: Array) -> void:
	_auction_lists_c += 1
	_last_auction_list_c = auctions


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


# Client KHONG noi tui/vi (trade_inventory/trade_economy de null)
# de welcome khong gui ledger_sync tao entry gia — trade/auction
# validate theo duong "chua dong bo thi cho qua" cua server.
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
	_cb = PxbOnline.new()
	root.add_child(_cb)
	_cb.ws_ledger_auto_sync = false
	_cb.ws_trade_offer_received.connect(_on_b_offer)
	_cb.ws_chat_history_received.connect(_on_b_hist)
	_cb.ws_trade_completed.connect(_on_b_completed)
	_cb.ws_trade_error.connect(_on_b_trade_error)


func _new_client_c() -> void:
	if _cc != null:
		_cc.free()
		_cc = null
	_hist_c = 0
	_last_hist_c = []
	_auction_lists_c = 0
	_last_auction_list_c = []
	_cc = PxbOnline.new()
	root.add_child(_cc)
	_cc.ws_ledger_auto_sync = false
	_cc.ws_chat_history_received.connect(_on_c_hist)
	_cc.ws_auction_list.connect(_on_c_auction_list)


func _good_trade() -> Dictionary:
	return {"trade_id": "trade-1", "from_peer": 5,
		"from_player_id": "player-a", "to_peer": 7,
		"to_player_id": "player-b", "give_item_id": "",
		"give_money": 50000, "want_item_id": "com-tam",
		"want_money": 0, "created_at_ms": 1000}


func _good_auction() -> Dictionary:
	return {"auction_id": "auc-1", "seller_peer": 9,
		"seller_player_id": "player-c", "item_id": "dien-thoai-cu",
		"start_price": 100000, "current_bid": 150000,
		"current_bidder_player_id": "player-b",
		"created_at_ms": 1000, "ends_at_ms": 3601000}


func _good_chat() -> Dictionary:
	return {"type": "chat", "from_peer": 3,
		"player_id": "player-a", "name": "An",
		"text": "Xin chao ca nha", "at_ms": 1000}


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	_delete_state_file()
	# --- Unit thuan (khong can mang): cleaners, save/load vong
	# tron, file v82 cu, loc entry sai, file hong.
	var probe := PxbServer.new()
	probe.state_file_path = STATE_PATH
	_check("load khi chua co file -> chua-co-file",
		String(probe.load_state().get("reason", "")) == "chua-co-file")
	# (1) Cleaners trade.
	var good_trade := probe._clean_trade_entry(_good_trade())
	_check("clean trade hop le giu du",
		String(good_trade.get("trade_id", "")) == "trade-1"
		and int(good_trade.get("give_money", -1)) == 50000
		and String(good_trade.get("want_item_id", "")) == "com-tam"
		and int(good_trade.get("created_at_ms", -1)) == 1000, str(good_trade))
	_check("clean trade peer cu 5/7 -> -1/-1",
		int(good_trade.get("from_peer", 0)) == -1
		and int(good_trade.get("to_peer", 0)) == -1, str(good_trade))
	var bad_trade := _good_trade()
	bad_trade["to_player_id"] = ""
	_check("clean trade thieu to_player_id -> bo",
		probe._clean_trade_entry(bad_trade).is_empty())
	bad_trade = _good_trade()
	bad_trade["give_money"] = -5
	_check("clean trade tien am -> bo",
		probe._clean_trade_entry(bad_trade).is_empty())
	bad_trade = _good_trade()
	bad_trade["give_money"] = 100000000001
	_check("clean trade tien > 100 ti -> bo",
		probe._clean_trade_entry(bad_trade).is_empty())
	bad_trade = _good_trade()
	bad_trade["give_money"] = 0
	bad_trade["want_item_id"] = ""
	_check("clean trade ca 2 phia rong -> bo",
		probe._clean_trade_entry(bad_trade).is_empty())
	bad_trade = _good_trade()
	bad_trade["created_at_ms"] = -1
	_check("clean trade created_at_ms am -> bo",
		probe._clean_trade_entry(bad_trade).is_empty())
	# (2) Cleaners auction.
	var good_auction := probe._clean_auction_entry(_good_auction())
	_check("clean auction hop le giu du",
		String(good_auction.get("auction_id", "")) == "auc-1"
		and String(good_auction.get("item_id", "")) == "dien-thoai-cu"
		and int(good_auction.get("start_price", -1)) == 100000
		and int(good_auction.get("current_bid", -1)) == 150000
		and String(good_auction.get("current_bidder_player_id", "")) == "player-b",
		str(good_auction))
	_check("clean auction seller_peer cu -> -1",
		int(good_auction.get("seller_peer", 0)) == -1, str(good_auction))
	var bad_auction := _good_auction()
	bad_auction["start_price"] = 500
	_check("clean auction start_price 500 -> bo",
		probe._clean_auction_entry(bad_auction).is_empty())
	bad_auction = _good_auction()
	bad_auction["ends_at_ms"] = 1000
	_check("clean auction ends <= created -> bo",
		probe._clean_auction_entry(bad_auction).is_empty())
	bad_auction = _good_auction()
	bad_auction["item_id"] = ""
	_check("clean auction thieu item_id -> bo",
		probe._clean_auction_entry(bad_auction).is_empty())
	# (3) Cleaners chat.
	var good_chat := probe._clean_chat_entry(_good_chat())
	_check("clean chat hop le giu du",
		String(good_chat.get("name", "")) == "An"
		and String(good_chat.get("text", "")) == "Xin chao ca nha"
		and String(good_chat.get("player_id", "")) == "player-a"
		and int(good_chat.get("at_ms", -1)) == 1000, str(good_chat))
	_check("clean chat from_peer cu -> -1",
		int(good_chat.get("from_peer", 0)) == -1, str(good_chat))
	var bad_chat := _good_chat()
	bad_chat["text"] = ""
	_check("clean chat text rong -> bo",
		probe._clean_chat_entry(bad_chat).is_empty())
	bad_chat = _good_chat()
	bad_chat["text"] = "x".repeat(501)
	_check("clean chat text 501 ky tu -> bo",
		probe._clean_chat_entry(bad_chat).is_empty())
	bad_chat = _good_chat()
	bad_chat["at_ms"] = -5
	_check("clean chat at_ms am -> bo",
		probe._clean_chat_entry(bad_chat).is_empty())
	# (4) Save/load vong tron: ngay + ledger + holds + trades +
	# auctions + chat_log.
	probe.debug_set_server_day(9)
	probe.ledger = {"player-z": {"money": 123456, "items": {"com-tam": 2},
		"reserved": 0, "owned": {"ao-dai": 1}}}
	probe.holds = {"player-z": {"stall_id": "sap-cho-dau-moi", "start_day": 9,
		"until_day": 14, "synced_at_ms": 111}}
	probe.trades = {"trade-1": _good_trade()}
	probe.auctions = {"auc-1": _good_auction()}
	probe.chat_log = [_good_chat(),
		{"type": "chat", "from_peer": 4, "player_id": "player-b",
			"name": "Bình", "text": "Chao An", "at_ms": 2000}]
	var saved: Dictionary = probe.save_state()
	_check("save_state ok", bool(saved.get("ok", false)), str(saved))
	_check("save_state xoa dirty", not probe.data().get("state_dirty", true))
	var raw_saved := _read_state_file()
	_check("file JSON co key trades",
		(raw_saved.get("trades", {}) as Dictionary).has("trade-1"), str(raw_saved.keys()))
	_check("file JSON co key auctions",
		(raw_saved.get("auctions", {}) as Dictionary).has("auc-1"))
	_check("file JSON co key chat_log",
		(raw_saved.get("chat_log", []) as Array).size() == 2)
	var probe2 := PxbServer.new()
	probe2.state_file_path = STATE_PATH
	var loaded: Dictionary = probe2.load_state()
	_check("load_state ok", bool(loaded.get("ok", false)), str(loaded))
	_check("load: ngay 9 duoc nap lai", probe2.server_day() == 9)
	_check("load: ledger tien 123456 duoc nap lai",
		int((probe2.ledger.get("player-z", {}) as Dictionary).get("money", -1)) == 123456)
	_check("load: hold until 14 duoc nap lai",
		int((probe2.holds.get("player-z", {}) as Dictionary).get("until_day", -1)) == 14)
	var loaded_trade: Dictionary = probe2.trades.get("trade-1", {})
	_check("load: trade co mat", not loaded_trade.is_empty(), str(probe2.trades))
	_check("load: trade peer -1/-1",
		int(loaded_trade.get("from_peer", 0)) == -1
		and int(loaded_trade.get("to_peer", 0)) == -1, str(loaded_trade))
	_check("load: trade giu give_money 50000",
		int(loaded_trade.get("give_money", -1)) == 50000)
	var loaded_auction: Dictionary = probe2.auctions.get("auc-1", {})
	_check("load: auction co mat", not loaded_auction.is_empty(), str(probe2.auctions))
	_check("load: auction seller_peer -1",
		int(loaded_auction.get("seller_peer", 0)) == -1, str(loaded_auction))
	_check("load: auction current_bid 150000",
		int(loaded_auction.get("current_bid", -1)) == 150000)
	_check("load: chat_log du 2 tin", probe2.chat_log.size() == 2, str(probe2.chat_log))
	probe.free()
	probe2.free()
	# (5) Tuong thich file v82 (khong co 3 key moi).
	var now_ms := int(Time.get_unix_time_from_system() * 1000.0)
	_write_state_file({"version": 1, "server_day_base": 9,
		"server_day_started_ms": now_ms, "day_length_ms": 1800000,
		"ledger": {"player-z": {"money": 777, "items": {},
			"reserved": 0, "owned": {}}}, "holds": {}})
	var probe_v82 := PxbServer.new()
	probe_v82.state_file_path = STATE_PATH
	var loaded_v82: Dictionary = probe_v82.load_state()
	_check("load file v82 ok", bool(loaded_v82.get("ok", false)), str(loaded_v82))
	_check("load file v82 ngay 9", probe_v82.server_day() == 9)
	_check("load file v82 ledger nap duoc",
		int((probe_v82.ledger.get("player-z", {}) as Dictionary).get("money", -1)) == 777)
	_check("load file v82 trades rong", probe_v82.trades.is_empty())
	_check("load file v82 auctions rong", probe_v82.auctions.is_empty())
	_check("load file v82 chat rong", probe_v82.chat_log.is_empty())
	probe_v82.free()
	# (6) Entry sai bi loc, giu cai tot.
	var bad_trade2 := _good_trade()
	bad_trade2["give_money"] = -5
	var bad_auction2 := _good_auction()
	bad_auction2["start_price"] = 500
	var bad_chat2 := _good_chat()
	bad_chat2["text"] = ""
	_write_state_file({"version": 1, "server_day_base": 9,
		"server_day_started_ms": now_ms, "day_length_ms": 1800000,
		"ledger": {}, "holds": {},
		"trades": {"trade-1": _good_trade(), "trade-xau": bad_trade2},
		"auctions": {"auc-1": _good_auction(), "auc-xau": bad_auction2},
		"chat_log": [_good_chat(), bad_chat2]})
	var probe_f := PxbServer.new()
	probe_f.state_file_path = STATE_PATH
	var loaded_f: Dictionary = probe_f.load_state()
	_check("load file loc entry ok", bool(loaded_f.get("ok", false)), str(loaded_f))
	_check("loc entry: chi giu trade tot",
		probe_f.trades.size() == 1 and probe_f.trades.has("trade-1"), str(probe_f.trades.keys()))
	_check("loc entry: chi giu auction tot",
		probe_f.auctions.size() == 1 and probe_f.auctions.has("auc-1"), str(probe_f.auctions.keys()))
	_check("loc entry: chi giu chat tot", probe_f.chat_log.size() == 1, str(probe_f.chat_log))
	probe_f.free()
	# (7) File hong: load bao file-hong, state giu nguyen.
	var wf := FileAccess.open(STATE_PATH, FileAccess.WRITE)
	wf.store_string("khong-phai-json{{{")
	wf.close()
	var probe3 := PxbServer.new()
	probe3.state_file_path = STATE_PATH
	var bad: Dictionary = probe3.load_state()
	_check("load file hong -> file-hong, khong crash",
		not bool(bad.get("ok", true)) and String(bad.get("reason", "")) == "file-hong", str(bad))
	_check("load file hong khong doi ngay (van 1)", probe3.server_day() == 1)
	_check("load file hong trades rong", probe3.trades.is_empty())
	_check("load file hong auctions rong", probe3.auctions.is_empty())
	_check("load file hong chat rong", probe3.chat_log.is_empty())
	probe3.free()
	_delete_state_file()
	# Server that + client A/B/C (socket loopback).
	_server = PxbServer.new()
	_server.state_file_path = STATE_PATH
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18783", bool(r.get("ok", false)), str(r))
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
			_check("client A noi WS cong 18783", bool(ra.get("ok", false)), str(ra))
			var rb: Dictionary = _cb.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-b", "Bình", "mat-khau-test")
			_check("client B noi WS cong 18783", bool(rb.get("ok", false)), str(rb))
			var rc: Dictionary = _cc.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-c", "Chi", "mat-khau-test")
			_check("client C noi WS cong 18783", bool(rc.get("ok", false)), str(rc))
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


# (1) Chat x2, trade A->B, auction C mo + B bid 150000.
func _phase1(now: int) -> void:
	match _step:
		0:
			_check("A chat raw -> ok", _send_raw(_ca, {"type": "chat", "text": "Xin chao ca nha"}))
			_check("B chat raw -> ok", _send_raw(_cb, {"type": "chat", "text": "Chao An"}))
			_step = 1
		1:
			if _server.chat_log.size() < 2:
				return
			var texts: Array = []
			for m in _server.chat_log:
				texts.append(String((m as Dictionary).get("text", "")))
			_check("server chat_log 2 tin", _server.chat_log.size() == 2, str(texts))
			_check("chat A dung noi dung", "Xin chao ca nha" in texts, str(texts))
			_check("chat B dung noi dung", "Chao An" in texts, str(texts))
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
			_check("trade want_item com-tam", String(_last_offer_b.get("want_item_id", "")) == "com-tam")
			_check("server giu 1 trade dang cho", _server.trades.size() == 1)
			_check("C tao auction raw -> ok", _send_raw(_cc, {"type": "auction_create",
				"item_id": "dien-thoai-cu", "start_price": 100000, "duration_s": 3600}))
			_step = 3
		3:
			if _server.auctions.size() < 1:
				return
			_auction_id = String((_server.auctions.keys())[0])
			var auc: Dictionary = _server.auctions[_auction_id]
			_check("server giu 1 phien dau gia", _server.auctions.size() == 1)
			_check("auction item dien-thoai-cu", String(auc.get("item_id", "")) == "dien-thoai-cu")
			_check("auction chua ai dau gia", int(auc.get("current_bid", -1)) == 0)
			_check("B bid 150000 raw -> ok", _send_raw(_cb, {"type": "auction_bid",
				"auction_id": _auction_id, "amount": 150000}))
			_step = 4
		4:
			var auc2: Dictionary = _server.auctions.get(_auction_id, {})
			if auc2.is_empty() or int(auc2.get("current_bid", -1)) != 150000:
				return
			_check("auction current_bid 150000", int(auc2.get("current_bid", -1)) == 150000, str(auc2))
			_check("auction bidder la player-b", String(auc2.get("current_bidder_player_id", "")) == "player-b")
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (2) stop_server luu file: doc JSON tho kiem trade/auction/chat.
func _phase2(now: int) -> void:
	if _step == 0:
		_server.stop_server()
		var st := _read_state_file()
		_check("state file ton tai sau stop", not st.is_empty())
		var trs: Dictionary = st.get("trades", {})
		_check("state file co trade vua tao", trs.has(_trade_id), str(trs.keys()))
		var tr: Dictionary = trs.get(_trade_id, {})
		_check("state file trade give_money 50000", int(tr.get("give_money", -1)) == 50000, str(tr))
		_check("state file trade want_item com-tam", String(tr.get("want_item_id", "")) == "com-tam")
		var aus: Dictionary = st.get("auctions", {})
		_check("state file co auction vua tao", aus.has(_auction_id), str(aus.keys()))
		var au: Dictionary = aus.get(_auction_id, {})
		_check("state file auction current_bid 150000", int(au.get("current_bid", -1)) == 150000, str(au))
		var cl: Array = st.get("chat_log", [])
		_check("state file chat_log 2 tin", cl.size() == 2, str(cl))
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
		_phase = 3
		_step = 0
		_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (3) Restart cong 18784: trade/auction/chat duoc nap lai; A/B/C
# hello lai nhan lai trade_offered/trade_offer + chat_history;
# C xin auction_list.
func _phase3(now: int) -> void:
	match _step:
		0:
			var r: Dictionary = _restart_server(18784)
			_check("server restart mo cong 18784", bool(r.get("ok", false)), str(r))
			_check("restart: trade_pending 1", int(_server.data().get("trade_pending", -1)) == 1, str(_server.data()))
			_check("restart: auction_open 1", int(_server.data().get("auction_open", -1)) == 1)
			_check("restart: chat_count 2", int(_server.data().get("chat_count", -1)) == 2)
			var tr: Dictionary = _server.trades.get(_trade_id, {})
			_check("restart: trade from_peer -1", int(tr.get("from_peer", 0)) == -1, str(tr))
			_check("restart: trade to_peer -1", int(tr.get("to_peer", 0)) == -1, str(tr))
			_new_client_a()
			var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % _port, "player-a", "An", "mat-khau-test")
			_check("client A noi lai cong 18784", bool(ra.get("ok", false)), str(ra))
			_step = 1
		1:
			if not _ca.is_ws_connected():
				return
			if _offered_a < 1 or _hist_a < 1:
				return
			_check("A hello lai nhan trade_offered dung 1 lan", _offered_a == 1, str(_offered_a))
			_check("A hello lai trade_offered dung trade_id",
				String(_last_offered_a.get("trade_id", "")) == _trade_id)
			_check("A hello lai nhan chat_history dung 1 lan", _hist_a == 1, str(_hist_a))
			_check("A hello lai chat_history 2 tin", _last_hist_a.size() == 2, str(_last_hist_a))
			_new_client_b()
			var rb: Dictionary = _cb.connect_ws("ws://127.0.0.1:%d" % _port, "player-b", "Bình", "mat-khau-test")
			_check("client B noi lai cong 18784", bool(rb.get("ok", false)), str(rb))
			_step = 2
		2:
			if not _cb.is_ws_connected():
				return
			if _offer_b < 1 or _hist_b < 1:
				return
			_check("B hello lai nhan trade_offer dung 1 lan", _offer_b == 1, str(_offer_b))
			_check("B hello lai trade_offer dung trade_id",
				String(_last_offer_b.get("trade_id", "")) == _trade_id)
			_check("B hello lai nhan chat_history dung 1 lan", _hist_b == 1, str(_hist_b))
			_check("B hello lai chat_history 2 tin", _last_hist_b.size() == 2, str(_last_hist_b))
			_new_client_c()
			var rc: Dictionary = _cc.connect_ws("ws://127.0.0.1:%d" % _port, "player-c", "Chi", "mat-khau-test")
			_check("client C noi lai cong 18784", bool(rc.get("ok", false)), str(rc))
			_step = 3
		3:
			if not _cc.is_ws_connected():
				return
			var auc: Dictionary = _server.auctions.get(_auction_id, {})
			_check("C hello lai: seller_peer la peer moi cua C",
				int(auc.get("seller_peer", -1)) == _cc.ws_peer_id,
				str(auc) + " peer=" + str(_cc.ws_peer_id))
			_check("C xin auction_list raw -> ok", _send_raw(_cc, {"type": "auction_list"}))
			_step = 4
		4:
			if _auction_lists_c < 1:
				return
			_check("C nhan auction_list dung 1 lan", _auction_lists_c == 1, str(_auction_lists_c))
			_check("auction_list 1 phien", _last_auction_list_c.size() == 1, str(_last_auction_list_c))
			if _last_auction_list_c.size() == 1:
				var one: Dictionary = _last_auction_list_c[0]
				_check("auction_list dung auction_id", String(one.get("auction_id", "")) == _auction_id)
				_check("auction_list current_bid 150000", int(one.get("current_bid", -1)) == 150000, str(one))
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (4) B accept trade sau restart: ca A va B nhan trade_completed.
func _phase4(now: int) -> void:
	match _step:
		0:
			_check("B accept trade raw -> ok", _send_raw(_cb, {"type": "trade_accept", "trade_id": _trade_id}))
			_step = 1
		1:
			if _completed_a < 1 or _completed_b < 1:
				return
			_check("A nhan trade_completed", _completed_a == 1, str(_completed_a))
			_check("B nhan trade_completed", _completed_b == 1, str(_completed_b))
			_check("trade_completed dung trade_id",
				String(_last_completed_a.get("trade_id", "")) == _trade_id
				and String(_last_completed_b.get("trade_id", "")) == _trade_id)
			_check("khong co trade_error khi accept sau restart",
				_trade_err_a == 0 and _trade_err_b == 0,
				"a=%d b=%d" % [_trade_err_a, _trade_err_b])
			_check("server trades rong sau accept", _server.trades.is_empty())
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (5) Phien het han dong o lan poll dau sau restart (goi truc tiep).
func _phase5(now: int) -> void:
	if _step == 0:
		var before_log := _server.auction_log.size()
		var now_ms := int(Time.get_unix_time_from_system() * 1000.0)
		_server.auctions["auc-het-han"] = {"auction_id": "auc-het-han",
			"seller_peer": -1, "seller_player_id": "player-c",
			"item_id": "do-cu-test", "start_price": 100000,
			"current_bid": 0, "current_bidder_player_id": "",
			"created_at_ms": now_ms - 7200000, "ends_at_ms": now_ms - 1000}
		_server._close_expired_auctions()
		_check("phien het han bien khoi auctions", not _server.auctions.has("auc-het-han"))
		_check("phien that van mo sau khi dong phien het han", _server.auctions.has(_auction_id))
		_check("auction_log tang 1", _server.auction_log.size() == before_log + 1,
			str(_server.auction_log.size()))
		var last_closed: Dictionary = _server.auction_log[_server.auction_log.size() - 1]
		_check("phien het han winner rong", String(last_closed.get("winner_player_id", "")) == "", str(last_closed))
		_check("phien het han hammer 0", int(last_closed.get("hammer_price", -1)) == 0, str(last_closed))
		_phase = 6
		_step = 0
		_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (6) Autosave: C chat tin moi, KHONG stop — sau 6s file phai co tin moi.
func _phase6(now: int) -> void:
	match _step:
		0:
			_check("C chat tin moi raw -> ok", _send_raw(_cc, {"type": "chat", "text": _autosave_chat}))
			_step = 1
		1:
			if _server.chat_log.size() < 3:
				return
			_autosave_check_at = now + 6000
			_step = 2
		2:
			if now < _autosave_check_at:
				return
			var st := _read_state_file()
			var cl: Array = st.get("chat_log", [])
			var found := false
			for m in cl:
				if String((m as Dictionary).get("text", "")) == _autosave_chat:
					found = true
			_check("autosave: file co tin chat moi", found, str(cl))
			_check("autosave: file chat_log 3 tin", cl.size() == 3, str(cl.size()))
			_check("autosave: data() state_dirty false",
				not bool(_server.data().get("state_dirty", true)))
			_phase = 7
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (7) Ket thuc.
func _phase7(now: int) -> void:
	_check("hoan tat vong 83", true)
	_finish()
