extends SceneTree
## G4 R85 CHAT HISTORY UI TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r85_chat_history_ui_test.gd
## Kiem tra noi Main hien lich su chat sau khi hello lai (vong 85,
## G4 §106.6 muc 3): server gui lai chat_history sau welcome (vong
## 83) — luc _on_ws_status_changed lam tuoi dien thoai thi lich su
## chua ve toi nen tab Tin nhan van cu; handler moi
## _on_ws_chat_history_received phai lam tuoi ngay neu dien thoai
## dang mo tab Tin nhan, khong thi bao chua doc; KHONG them tin vao
## log lan nua (PxbOnline da them truoc khi phat signal).
## Dung server Godot that qua loopback + scene Main that + 1 client
## doi tac that. In "G4 R85 CHAT HISTORY UI TEST: n/n PASS".

const TEST_PORT := 18787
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
	print("G4 R85 CHAT HISTORY UI TEST: %d/%d PASS" % [_pass, _pass + _fail])
	quit(0 if _fail == 0 else 1)


func _has_player(players: Array, pid: String) -> bool:
	for p in players:
		if String((p as Dictionary).get("player_id", "")) == pid:
			return true
	return false


func _log_texts() -> Array[String]:
	var out: Array[String] = []
	for m in _main.online.ws_chat_log:
		out.append(String((m as Dictionary).get("text", "")))
	return out


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	_server = PxbServer.new()
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18787", bool(r.get("ok", false)), str(r))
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
	var ra: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT,
		"player-main", "Mình", "mat-khau-test")
	_check("Main noi WS cong 18787", bool(ra.get("ok", false)), str(ra))
	var rb: Dictionary = _cb.connect_ws("ws://127.0.0.1:%d" % TEST_PORT,
		"player-b", "Bình", "mat-khau-test")
	_check("doi tac B noi WS cong 18787", bool(rb.get("ok", false)), str(rb))
	_phase = 1
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	if not _main.online.is_ws_connected() or not _cb.is_ws_connected():
		return
	if not _has_player(_main.online.ws_players, "player-b"):
		return
	match _step:
		0:
			var r1: Dictionary = _cb.send_ws_chat("Chao buoi sang")
			_check("B gui chat 1", bool(r1.get("ok", false)), str(r1))
			var r2: Dictionary = _cb.send_ws_chat("Chieu nay gap nhau nhe")
			_check("B gui chat 2", bool(r2.get("ok", false)), str(r2))
			_step = 1
		1:
			if _main.online.ws_chat_log.size() != 2:
				return
			_check("Main nhan du 2 tin chat truc tiep",
				_log_texts() == ["Chao buoi sang", "Chieu nay gap nhau nhe"],
				str(_log_texts()))
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	_main._open_phone()
	_main._on_phone_tab_pressed("danh-ba-tin-nhan")
	_check("tab Tin nhan hien tin 1 (co so)",
		"Chao buoi sang" in _main._phone_content.text,
		_main._phone_content.text.left(300))
	_check("tab Tin nhan hien tin 2 (co so)",
		"Chieu nay gap nhau nhe" in _main._phone_content.text,
		_main._phone_content.text.left(300))
	_phase = 3
	_step = 0
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase3(now: int) -> void:
	match _step:
		0:
			# Gia lap phien moi: xoa log cuc bo (nhu client vua mo
			# lai game), dien thoai VAN MO tab Tin nhan — noi dung
			# luc nay phai trong (stale) cho toi khi lich su ve.
			_main.online.ws_chat_log = []
			_main._refresh_phone()
			_check("xoa log + lam tuoi: tab het tin cu",
				"Chao buoi sang" not in _main._phone_content.text,
				_main._phone_content.text.left(200))
			_check("xoa log + lam tuoi: tab bao chua co tin",
				"(chưa có tin nhắn nào" in _main._phone_content.text,
				_main._phone_content.text.left(200))
			_main.online.disconnect_ws()
			_step = 1
		1:
			if _main.online.is_ws_connected():
				return
			_check("Main da ngat WS truoc khi noi lai", true)
			var ra: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT,
				"player-main", "Mình", "mat-khau-test")
			_check("Main noi lai WS", bool(ra.get("ok", false)), str(ra))
			_step = 2
		2:
			# Cho lich su ve (server gui chat_history sau welcome).
			# Luc nay handler vong 85 phai lam tuoi dien thoai —
			# noi dung tab phai co lai 2 tin cu ma khong can doi
			# tab hay co tin moi.
			if _main.online.ws_chat_log.size() != 2:
				return
			_check("noi lai: lich su ve du 2 tin, khong nhan doi",
				_log_texts() == ["Chao buoi sang", "Chieu nay gap nhau nhe"],
				str(_log_texts()))
			_check("noi lai: tab Tin nhan DANG MO tu lam tuoi, hien lai tin 1",
				"Chao buoi sang" in _main._phone_content.text,
				_main._phone_content.text.left(300))
			_check("noi lai: tab Tin nhan DANG MO tu lam tuoi, hien lai tin 2",
				"Chieu nay gap nhau nhe" in _main._phone_content.text,
				_main._phone_content.text.left(300))
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase4(now: int) -> void:
	match _step:
		0:
			# Handler don le, dien thoai DONG: chi bao chua doc,
			# khong doi noi dung (log khong them tin — PxbOnline
			# moi la noi them tin vao log).
			_main._close_phone()
			_check("truoc khi goi truc tiep: chua doc tab Tin nhan = 0",
				_main.phonehub.unread_count("danh-ba-tin-nhan") == 0,
				str(_main.phonehub.unread_count("danh-ba-tin-nhan")))
			var before: int = _main.online.ws_chat_log.size()
			_main._on_ws_chat_history_received([{
				"player_id": "player-b", "name": "Bình",
				"text": "Tin lich su goi truc tiep"}])
			_check("goi truc tiep handler: bao chua doc +1",
				_main.phonehub.unread_count("danh-ba-tin-nhan") == 1,
				str(_main.phonehub.unread_count("danh-ba-tin-nhan")))
			_check("goi truc tiep handler: KHONG them tin vao log",
				_main.online.ws_chat_log.size() == before,
				str(_main.online.ws_chat_log.size()))
			_step = 1
		1:
			_main._open_phone()
			_main._on_phone_tab_pressed("danh-ba-tin-nhan")
			_check("mo tab Tin nhan xoa chua doc",
				_main.phonehub.unread_count("danh-ba-tin-nhan") == 0)
			_main._close_phone()
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase5(now: int) -> void:
	match _step:
		0:
			# End-to-end, dien thoai DONG: ngat + xoa log + noi lai
			# -> lich su ve -> phai co badge chua doc.
			_main.online.disconnect_ws()
			_main.online.ws_chat_log = []
			_step = 1
		1:
			if _main.online.is_ws_connected():
				return
			var ra: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT,
				"player-main", "Mình", "mat-khau-test")
			_check("noi lai lan 2 (dien thoai dong)", bool(ra.get("ok", false)), str(ra))
			_step = 2
		2:
			if _main.online.ws_chat_log.size() != 2:
				return
			_check("noi lai lan 2: lich su ve du 2 tin",
				_log_texts() == ["Chao buoi sang", "Chieu nay gap nhau nhe"],
				str(_log_texts()))
			_check("noi lai lan 2, dien thoai dong: co badge chua doc",
				_main.phonehub.unread_count("danh-ba-tin-nhan") >= 1,
				str(_main.phonehub.unread_count("danh-ba-tin-nhan")))
			_step = 3
		3:
			_main._open_phone()
			_main._on_phone_tab_pressed("danh-ba-tin-nhan")
			_check("mo tab sau lich su: hien lai tin 1",
				"Chao buoi sang" in _main._phone_content.text,
				_main._phone_content.text.left(300))
			_check("mo tab sau lich su: hien lai tin 2",
				"Chieu nay gap nhau nhe" in _main._phone_content.text,
				_main._phone_content.text.left(300))
			_check("mo tab sau lich su: xoa chua doc",
				_main.phonehub.unread_count("danh-ba-tin-nhan") == 0)
			_finish()
