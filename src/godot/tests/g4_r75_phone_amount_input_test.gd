extends SceneTree
## G4 R75 PHONE AMOUNT INPUT TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r75_phone_amount_input_test.gd
## Kiem tra o nhap so trong dien thoai (vong 75, G4 §96.5 muc 3) bang
## server Godot that qua loopback + scene Main that + 1 client doi tac
## that: helper _parse_vnd_input (dau cham / khoang trang / sai dinh
## dang / am / vuot tran / null), o nhap so tien doi do (go 250.000d
## -> de nghi that 250000; go "abc" -> ve mac dinh 100.000d), o nhap
## gia khoi diem + thoi gian phien (300.000d / 120 giay -> phien that),
## o nhap gia dau (go 500.000d -> dau that; go thap hon gia tiep theo
## -> bao loi, khong gui; de trong -> gia tiep theo), so da go giu
## lai qua lan ve lai dien thoai.
## In "G4 R75 PHONE AMOUNT INPUT TEST: n/n PASS".

const TEST_PORT := 18775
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
var _bid_auction_id := ""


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
	print("G4 R75 PHONE AMOUNT INPUT TEST: %d/%d PASS" % [_pass, _pass + _fail])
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
	_check("server mo cong 18775", bool(r.get("ok", false)), str(r))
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
	_check("seed tui: them com-tam x1", _main.bag.add("com-tam", 1))
	_check("seed tui: them ca-phe x1", _main.bag.add("ca-phe", 1))
	_main.economy.money = 5000000
	_main.jobs.gold = 5000000
	var ra: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT,
		"player-main", "Mình", "mat-khau-test")
	_check("Main noi WS cong 18775", bool(ra.get("ok", false)), str(ra))
	var rb: Dictionary = _cb.connect_ws("ws://127.0.0.1:%d" % TEST_PORT,
		"player-b", "Bình", "mat-khau-test")
	_check("doi tac B noi WS cong 18775", bool(rb.get("ok", false)), str(rb))
	_phase = 1
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	if not _main.online.is_ws_connected() or not _cb.is_ws_connected():
		return
	if not _has_player(_main.online.ws_players, "player-b"):
		return
	# Helper thuan (khong can mang): doc so tu LineEdit tam.
	var le := LineEdit.new()
	le.text = "250000"
	_check("parse so thuong 250000", _main._parse_vnd_input(le, 100000, 0, 100000000000) == 250000)
	le.text = "100.000"
	_check("parse dau cham 100.000 -> 100000", _main._parse_vnd_input(le, 100000, 0, 100000000000) == 100000)
	le.text = "1 000 000"
	_check("parse khoang trang -> 1000000", _main._parse_vnd_input(le, 100000, 0, 100000000000) == 1000000)
	le.text = "abc"
	_check("parse chu -> mac dinh", _main._parse_vnd_input(le, 100000, 0, 100000000000) == 100000)
	le.text = ""
	_check("parse trong -> mac dinh", _main._parse_vnd_input(le, 100000, 0, 100000000000) == 100000)
	le.text = "-5"
	_check("parse am -> kep ve min 0", _main._parse_vnd_input(le, 100000, 0, 100000000000) == 0)
	le.text = "999999999999999"
	_check("parse vuot tran -> kep ve max", _main._parse_vnd_input(le, 100000, 0, 100000000000) == 100000000000)
	le.text = "10"
	_check("parse thoi gian 10 giay -> kep len 30", _main._parse_vnd_input(le, 60, 30, 3600) == 30)
	le.text = "4000"
	_check("parse thoi gian 4000 giay -> kep xuong 3600", _main._parse_vnd_input(le, 60, 30, 3600) == 3600)
	le.text = "120"
	_check("parse thoi gian 120 giay", _main._parse_vnd_input(le, 60, 30, 3600) == 120)
	_check("parse LineEdit null -> mac dinh", _main._parse_vnd_input(null, 100000, 0, 100000000000) == 100000)
	le.free()
	# Mo dien thoai, tab Tin nhan: co o nhap so tien doi do.
	_main._open_phone()
	_main._on_phone_tab_pressed("danh-ba-tin-nhan")
	_check("tab Tin nhan co o nhap so tien doi do",
		_main._phone_trade_money_input != null, "")
	_check("o nhap so tien doi do mac dinh 100000",
		_main._phone_trade_money_input.text == "100000",
		_main._phone_trade_money_input.text)
	_phase = 2
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	match _step:
		0:
			# Go 250.000d -> gui de nghi: B phai nhan want_money 250000.
			_main._phone_trade_money_input.text = "250.000"
			_main._on_ws_trade_offer_pressed("player-b")
			_check("gui de nghi 250.000d: toast bao da gui",
				_main._toast.text.begins_with("Đã gửi đề nghị đổi đồ"), _main._toast.text)
			_step = 1
		1:
			if _main.online.ws_my_offers.is_empty():
				return
			var sent := _main.online.ws_my_offers[0] as Dictionary
			_check("gui de nghi 250.000d: want_money 250000",
				int(sent.get("want_money", 0)) == 250000, str(sent))
			_trade_id = String(sent.get("trade_id", ""))
			_main._on_ws_trade_cancel_pressed(_trade_id)
			_step = 2
		2:
			if not _main.online.ws_my_offers.is_empty():
				return
			# Go sai "abc" -> ve mac dinh 100.000d.
			_main._phone_trade_money_input.text = "abc"
			_main._on_ws_trade_offer_pressed("player-b")
			_check("gui de nghi go sai: toast bao da gui",
				_main._toast.text.begins_with("Đã gửi đề nghị đổi đồ"), _main._toast.text)
			_step = 3
		3:
			if _main.online.ws_my_offers.is_empty():
				return
			var sent2 := _main.online.ws_my_offers[0] as Dictionary
			_check("gui de nghi go sai: want_money ve mac dinh 100000",
				int(sent2.get("want_money", 0)) == 100000, str(sent2))
			_trade_id = String(sent2.get("trade_id", ""))
			_main._on_ws_trade_cancel_pressed(_trade_id)
			_step = 4
		4:
			if not _main.online.ws_my_offers.is_empty():
				return
			_check("huy de nghi thu 2: my_offers rong", true)
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase3(now: int) -> void:
	match _step:
		0:
			_main._on_phone_tab_pressed("cho")
			_check("tab Cho co o nhap gia khoi diem",
				_main._phone_auction_price_input != null, "")
			_check("tab Cho co o nhap thoi gian phien",
				_main._phone_auction_duration_input != null, "")
			_check("o nhap gia khoi diem mac dinh 100000",
				_main._phone_auction_price_input.text == "100000",
				_main._phone_auction_price_input.text)
			_check("o nhap thoi gian mac dinh 60",
				_main._phone_auction_duration_input.text == "60",
				_main._phone_auction_duration_input.text)
			_check("tab Cho co o nhap gia dau",
				_main._phone_bid_input != null, "")
			_main._phone_auction_price_input.text = "300000"
			_main._phone_auction_duration_input.text = "120"
			_check("truoc khi mo phien: co nut Mo phien ban mon dau tien",
				_has_phone_button("Mở phiên: bán"), str(_phone_button_texts()))
			_main._on_ws_auction_create_pressed()
			_check("mo phien 300.000d / 120 giay: toast bao da mo",
				_main._toast.text.begins_with("Đã mở phiên đấu giá"), _main._toast.text)
			_check("mo phien 300.000d / 120 giay: toast ghi 120 giay",
				"120 giây" in _main._toast.text, _main._toast.text)
			_step = 1
		1:
			if _main.online.ws_auctions.is_empty() or _cb.ws_auctions.is_empty():
				return
			_auction_id = String((_main.online.ws_auctions[0] as Dictionary).get("auction_id", ""))
			_check("mo phien: start_price 300000",
				int((_main.online.ws_auctions[0] as Dictionary).get("start_price", 0)) == 300000,
				str(_main.online.ws_auctions[0]))
			_check("mo phien: dang co phien cua minh thi khong co nut Mo phien",
				_has_phone_button("Mở phiên") == false, str(_phone_button_texts()))
			var res: Dictionary = _cb.send_ws_auction_bid(_auction_id, 300000)
			_check("B dau gia 300.000d", bool(res.get("ok", false)), str(res))
			_step = 2
		2:
			var cur := int((_main.online.ws_auctions[0] as Dictionary).get("current_bid", 0))
			if cur != 300000:
				return
			_check("sau khi B dau gia: gia hien tai 300.000d", true)
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase4(now: int) -> void:
	match _step:
		0:
			# B mo phien rieng (3600 giay de khong tu dong khi test
			# chay cham) -> Main dau gia bang o nhap.
			var res: Dictionary = _cb.send_ws_auction_create("ca-phe", 200000, 3600)
			_check("B mo phien ban ca-phe 200.000d", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			var found := false
			for a in _main.online.ws_auctions:
				if String((a as Dictionary).get("seller_player_id", "")) == "player-b":
					_bid_auction_id = String((a as Dictionary).get("auction_id", ""))
					found = true
			if not found:
				return
			_check("Main thay phien cua B", true)
			_main._refresh_phone()
			_main._phone_bid_input.text = "500.000"
			_main._on_ws_auction_bid_pressed(_bid_auction_id)
			_check("dau gia 500.000d: toast bao da dat gia",
				_main._toast.text.begins_with("Đã đặt giá"), _main._toast.text)
			_step = 2
		2:
			var cur := 0
			for a in _main.online.ws_auctions:
				if String((a as Dictionary).get("auction_id", "")) == _bid_auction_id:
					cur = int((a as Dictionary).get("current_bid", 0))
			if cur != 500000:
				return
			_check("dau gia 500.000d: gia hien tai 500000", true)
			# Go thap hon gia tiep theo (501.000d) -> bao loi, khong gui.
			_main._phone_bid_input.text = "400000"
			_main._on_ws_auction_bid_pressed(_bid_auction_id)
			_check("dau gia thap: toast bao phai tu 501.000d tro len",
				"501.000" in _main._toast.text and "trở lên" in _main._toast.text,
				_main._toast.text)
			_step = 3
		3:
			var cur2 := 0
			for a in _main.online.ws_auctions:
				if String((a as Dictionary).get("auction_id", "")) == _bid_auction_id:
					cur2 = int((a as Dictionary).get("current_bid", 0))
			_check("dau gia thap: gia hien tai van 500000", cur2 == 500000, str(cur2))
			# De trong o nhap -> tu lay gia tiep theo 501.000d.
			_main._phone_bid_input.text = ""
			_main._on_ws_auction_bid_pressed(_bid_auction_id)
			_check("dau gia de trong: toast bao da dat gia",
				_main._toast.text.begins_with("Đã đặt giá"), _main._toast.text)
			_step = 4
		4:
			var cur3 := 0
			for a in _main.online.ws_auctions:
				if String((a as Dictionary).get("auction_id", "")) == _bid_auction_id:
					cur3 = int((a as Dictionary).get("current_bid", 0))
			if cur3 != 501000:
				return
			_check("dau gia de trong: gia hien tai 501000", true)
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase5(now: int) -> void:
	# So da go giu lai qua lan ve lai dien thoai: mo lai tab Cho thi
	# o nhap gia dau van la 501000 (gia dau vua dat); mo tab Tin nhan
	# thi o nhap so tien doi do van la 100000 (lan go sai ve mac dinh).
	_main._on_phone_tab_pressed("cho")
	_check("ve lai tab Cho: o nhap gia dau giu 501000",
		_main._phone_bid_input != null and _main._phone_bid_input.text == "501000",
		"" if _main._phone_bid_input == null else _main._phone_bid_input.text)
	_main._on_phone_tab_pressed("danh-ba-tin-nhan")
	_check("ve lai tab Tin nhan: o nhap so tien doi do giu 100000",
		_main._phone_trade_money_input != null and _main._phone_trade_money_input.text == "100000",
		"" if _main._phone_trade_money_input == null else _main._phone_trade_money_input.text)
	_finish()
