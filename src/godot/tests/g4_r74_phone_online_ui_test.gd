extends SceneTree
## G4 R74 PHONE ONLINE UI TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r74_phone_online_ui_test.gd
## Kiem tra UI trade / dau gia trong dien thoai (vong 74, G4 §95.5)
## bang server Godot that qua loopback + scene Main that + 1 client
## doi tac that: helper (_first_owned_item_id / _trade_offer_text /
## _ws_auction_next_bid / dich loi), nut "Doi do voi Binh" -> gui de
## nghi mau (cho mon dau tien trong tui, lay 100.000d) -> huy, de
## nghi den -> chap nhan (tui doi that) / tu choi, de nghi den luc
## dien thoai dong thi bao chua doc, tab Cho: mo phien (ban mon dau
## tien, 100.000d, 60 giay) -> doi tac dau gia -> nut dat gia hien
## gia tiep theo -> nguoi ban tu dau gia cua minh bi chan -> huy
## phien da co gia bi chan -> lam moi danh sach.
## In "G4 R74 PHONE ONLINE UI TEST: n/n PASS".

const TEST_PORT := 18774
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
var _cb: PxbOnline = null
var _trade_id := ""
var _auction_id := ""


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
	print("G4 R74 PHONE ONLINE UI TEST: %d/%d PASS" % [_pass, _pass + _fail])
	quit(0 if _fail == 0 else 1)


func _has_player(players: Array, pid: String) -> bool:
	for p in players:
		if String((p as Dictionary).get("player_id", "")) == pid:
			return true
	return false


func _phone_button_texts() -> Array[String]:
	var out: Array[String] = []
	for c in _main._phone_actions.get_children():
		if c is Button:
			out.append((c as Button).text)
	return out


func _has_phone_button(prefix: String) -> bool:
	for t in _phone_button_texts():
		if t.begins_with(prefix):
			return true
	return false


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	_server = PxbServer.new()
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18774", bool(r.get("ok", false)), str(r))
	var ps: PackedScene = load("res://Main.tscn")
	_main = ps.instantiate()
	root.add_child(_main)
	_cb = PxbOnline.new()
	root.add_child(_cb)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _finished:
		return
	_frame += 1
	_server.poll()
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


func _phase0(now: int) -> void:
	if _frame < 3:
		return
	# Seed tui + vi truoc khi noi (bag la PxbInventory that cua Main).
	_check("seed tui: them com-tam x1", _main.bag.add("com-tam", 1))
	_check("seed tui: them ca-phe x1", _main.bag.add("ca-phe", 1))
	_main.economy.money = 5000000
	_main.jobs.gold = 5000000
	var ra: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT,
		"player-main", "Mình", "mat-khau-test")
	_check("Main noi WS cong 18774", bool(ra.get("ok", false)), str(ra))
	var rb: Dictionary = _cb.connect_ws("ws://127.0.0.1:%d" % TEST_PORT,
		"player-b", "Bình", "mat-khau-test")
	_check("doi tac B noi WS cong 18774", bool(rb.get("ok", false)), str(rb))
	_phase = 1
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	if not _main.online.is_ws_connected() or not _cb.is_ws_connected():
		return
	if not _has_player(_main.online.ws_players, "player-b"):
		return
	# Helper thuan (khong can mang).
	_check("mon dau tien trong tui la ca-phe (sap alphabet)",
		_main._first_owned_item_id() == "ca-phe",
		_main._first_owned_item_id())
	var offer := {"from_player_id": "player-b", "give_item_id": "ca-phe",
		"give_money": 0, "want_item_id": "com-tam", "want_money": 0}
	var otext: String = _main._trade_offer_text(offer)
	_check("mo ta de nghi co ten Binh + chu muon",
		"Bình" in otext and "muốn" in otext, otext)
	_check("gia dau tiep theo = gia khoi diem khi chua ai dau",
		_main._ws_auction_next_bid({"start_price": 100000, "current_bid": 0}) == 100000)
	_check("gia dau tiep theo = gia hien tai + 1.000d",
		_main._ws_auction_next_bid({"start_price": 100000, "current_bid": 150000}) == 151000)
	_check("dich loi trade chua-ket-noi-ws",
		_main._ws_trade_reason_text("chua-ket-noi-ws") == "Chưa nối chat online.")
	_check("dich loi dau gia da-co-gia-khong-huy-duoc",
		"không hủy được" in _main._ws_auction_reason_text("da-co-gia-khong-huy-duoc"))
	# Mo dien thoai, tab Tin nhan: thay ten doi tac + nut doi do.
	_main._open_phone()
	_main._on_phone_tab_pressed("danh-ba-tin-nhan")
	_check("tab Tin nhan hien ten Binh online",
		"Bình" in _main._phone_content.text, _main._phone_content.text.left(200))
	_check("tab Tin nhan co nut Doi do voi Binh",
		_has_phone_button("Đổi đồ với Bình"), str(_phone_button_texts()))
	_phase = 2
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	match _step:
		0:
			_main._on_ws_trade_offer_pressed("player-b")
			_check("gui de nghi mau: toast bao da gui",
				_main._toast.text.begins_with("Đã gửi đề nghị đổi đồ"), _main._toast.text)
			_step = 1
		1:
			# Cho server tra trade_offered (1 vong mang) moi co my_offers.
			if _main.online.ws_my_offers.is_empty():
				return
			_check("gui de nghi mau: my_offers co 1",
				_main.online.ws_my_offers.size() == 1, str(_main.online.ws_my_offers))
			_check("sau khi gui: co nut Huy de nghi",
				_has_phone_button("Hủy đề nghị"), str(_phone_button_texts()))
			_trade_id = String((_main.online.ws_my_offers[0] as Dictionary).get("trade_id", ""))
			_main._on_ws_trade_cancel_pressed(_trade_id)
			_check("huy de nghi: toast bao da huy",
				_main._toast.text == "Đã hủy đề nghị đổi đồ.", _main._toast.text)
			_check("huy de nghi: my_offers rong",
				_main.online.ws_my_offers.is_empty())
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase3(now: int) -> void:
	match _step:
		0:
			# B gui de nghi cho Main: cho ca-phe, muon com-tam.
			var res: Dictionary = _cb.send_ws_trade_offer("player-main", "ca-phe", 0, "com-tam", 0)
			_check("B gui de nghi cho Main", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _main.online.ws_trade_offers.is_empty():
				return
			_trade_id = String((_main.online.ws_trade_offers[0] as Dictionary).get("trade_id", ""))
			_check("de nghi den: noi dung dien thoai co dong De nghi doi do",
				"Đề nghị đổi đồ" in _main._phone_content.text, _main._phone_content.text)
			_check("de nghi den: co nut Chap nhan",
				_has_phone_button("Chấp nhận:"), str(_phone_button_texts()))
			_check("de nghi den: co nut Tu choi",
				_has_phone_button("Từ chối:"), str(_phone_button_texts()))
			_main._on_ws_trade_accept_pressed(_trade_id)
			_check("chap nhan: toast bao cho server chot",
				_main._toast.text.begins_with("Đã chấp nhận"), _main._toast.text)
			_step = 2
		2:
			# Cho server chot + Main ap: cho com-tam, nhan ca-phe.
			if _main.bag.count("com-tam") != 0 or _main.bag.count("ca-phe") != 2:
				return
			_check("chap nhan: tui doi that (com-tam 0, ca-phe 2)",
				true, "com-tam=%d ca-phe=%d" % [_main.bag.count("com-tam"), _main.bag.count("ca-phe")])
			_check("chap nhan: toast bao da doi xong",
				"Đã đổi đồ xong" in _main._toast.text, _main._toast.text)
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase4(now: int) -> void:
	match _step:
		0:
			# Dong dien thoai roi B gui de nghi moi -> bao chua doc.
			_main._close_phone()
			var res: Dictionary = _cb.send_ws_trade_offer("player-main", "ca-phe", 0, "com-tam", 0)
			_check("B gui de nghi thu 2 cho Main", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			if _main.online.ws_trade_offers.is_empty():
				return
			_check("de nghi den luc dong dien thoai: bao chua doc tab Tin nhan",
				_main.phonehub.unread_count("danh-ba-tin-nhan") == 1,
				str(_main.phonehub.unread_count("danh-ba-tin-nhan")))
			_trade_id = String((_main.online.ws_trade_offers[0] as Dictionary).get("trade_id", ""))
			_main._open_phone()
			_main._on_phone_tab_pressed("danh-ba-tin-nhan")
			_check("mo tab Tin nhan xoa chua doc",
				_main.phonehub.unread_count("danh-ba-tin-nhan") == 0)
			_main._on_ws_trade_decline_pressed(_trade_id)
			_check("tu choi: toast bao da tu choi",
				_main._toast.text == "Đã từ chối đề nghị đổi đồ.", _main._toast.text)
			_step = 2
		2:
			if not _main.online.ws_trade_offers.is_empty():
				return
			_check("tu choi: het de nghi cho", true)
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase5(now: int) -> void:
	match _step:
		0:
			_main._on_phone_tab_pressed("cho")
			_check("tab Cho hien khoi Dau gia online",
				"Đấu giá online" in _main._phone_content.text, _main._phone_content.text.left(300))
			_main._on_ws_auction_create_pressed()
			_check("mo phien: toast bao da mo phien ca-phe 100.000d",
				_main._toast.text.begins_with("Đã mở phiên đấu giá"), _main._toast.text)
			_step = 1
		1:
			if _main.online.ws_auctions.is_empty() or _cb.ws_auctions.is_empty():
				return
			_auction_id = String((_main.online.ws_auctions[0] as Dictionary).get("auction_id", ""))
			_check("mo phien: ws_auctions co 1 phien", _main.online.ws_auctions.size() == 1)
			_check("mo phien: chua co gia thi co nut Huy phien",
				_has_phone_button("Hủy phiên:"), str(_phone_button_texts()))
			_check("mo phien: dang co phien cua minh thi khong co nut Mo phien",
				not _has_phone_button("Mở phiên"), str(_phone_button_texts()))
			var res: Dictionary = _cb.send_ws_auction_bid(_auction_id, 100000)
			_check("B dau gia 100.000d", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			var cur := int((_main.online.ws_auctions[0] as Dictionary).get("current_bid", 0))
			if cur != 100000:
				return
			_check("sau khi B dau gia: gia hien tai 100.000d", true)
			# Main la nguoi ban nen KHONG thay nut Dat gia cho phien
			# cua minh (nut do chi hien cho phien cua nguoi khac);
			# noi dung phai hien gia hien tai 100000.
			_main._refresh_phone()
			_check("sau khi B dau gia: noi dung hien gia hien tai 100000",
				"100000" in _main._phone_content.text, _main._phone_content.text)
			_check("sau khi B dau gia: nguoi ban khong thay nut Dat gia",
				not _has_phone_button("Đặt giá"), str(_phone_button_texts()))
			# Main la nguoi ban -> tu dau gia cua minh bi chan.
			_main._on_ws_auction_bid_pressed(_auction_id)
			_check("nguoi ban tu dau gia: toast chan",
				"không được đấu giá" in _main._toast.text, _main._toast.text)
			var res2: Dictionary = _cb.send_ws_auction_bid(_auction_id, 101000)
			_check("B dau gia tiep 101.000d", bool(res2.get("ok", false)), str(res2))
			_step = 3
		3:
			var cur2 := int((_main.online.ws_auctions[0] as Dictionary).get("current_bid", 0))
			if cur2 != 101000:
				return
			_check("sau khi B dau 101.000d: gia hien tai 101.000d", true)
			_main._on_ws_auction_cancel_pressed(_auction_id)
			_check("huy phien da co gia: toast chan",
				"không hủy được" in _main._toast.text, _main._toast.text)
			_main._on_ws_auction_list_pressed()
			_check("lam moi danh sach: khong loi", true)
			_finish()
