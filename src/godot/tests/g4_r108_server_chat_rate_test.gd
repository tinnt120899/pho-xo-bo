extends SceneTree
## G4 R108 — GIOI HAN TOC DO CHAT (anti-spam) — chay headless:
##   godot --headless --path src/godot -s res://tests/g4_r108_server_chat_rate_test.gd
## Kiem tra: PxbServer (vong 108) — 5 tin / 10 giay / nguoi: tin
## thu 6+ trong cua so bi bo (khong broadcast, khong vao chat_log),
## dem chat_rate_limited + dropped_packets, gui rieng
## chat_rate_limited cho nguoi gui (toi da 1 lan / cua so), cua so
## cua moi nguoi doc lap, het cua so thi gui lai duoc, ngat ket noi
## thi xoa cua so (noi lai duoc 5 tin moi). Client PxbOnline nhan
## chat_rate_limited thi phat signal ws_chat_rate_limited.
## Socket la that (khong stub). In "G4 R108 CHAT RATE TEST: n/n PASS".

const TEST_PORT := 18766
const PHASE_TIMEOUT_MS := 20000
const GLOBAL_TIMEOUT_MS := 90000

var _pass := 0
var _fail := 0
var _server: PxbServer = null
var _ca: WebSocketMultiplayerPeer = null
var _cb: WebSocketMultiplayerPeer = null
var _ca2: WebSocketMultiplayerPeer = null
var _inbox_a: Array = []
var _inbox_b: Array = []
var _inbox_a2: Array = []
var _phase := 0
var _step := 0
var _phase_deadline_ms := 0
var _wait_until_ms := 0
var _mark_b := 0
var _mark_a := 0
var _mark_dropped := 0
var _mark_rate := 0
var _first_chat_ms := 0
var _started_ms := 0
var _finished := false
var _rate_got := -1
var _online: PxbOnline = null


func _check(test_name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", test_name)
	else:
		_fail += 1
		print("  FAIL ", test_name, " ", detail)


func _on_rate(ms: int) -> void:
	_rate_got = ms


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	_check("const: toi da 5 tin / cua so", PxbServer.CHAT_RATE_MAX == 5)
	_check("const: cua so 10 giay", PxbServer.CHAT_RATE_WINDOW_MS == 10000)
	# Client-level: PxbOnline nhan chat_rate_limited thi phat signal.
	_online = PxbOnline.new()
	root.add_child(_online)
	_online.ws_chat_rate_limited.connect(_on_rate)
	_online._handle_ws_message({"type": "chat_rate_limited",
		"retry_after_ms": 3500})
	_check("client phat signal ws_chat_rate_limited 3500", _rate_got == 3500)
	_rate_got = -1
	_online._handle_ws_message({"type": "chat_rate_limited"})
	_check("client thieu retry_after_ms thi 0", _rate_got == 0)
	_online._handle_ws_message({"type": "chat_rate_limited",
		"retry_after_ms": -50})
	_check("client retry_after_ms am thi kep ve 0", _rate_got == 0)
	_server = PxbServer.new()
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18766", bool(r.get("ok", false)), str(r))
	_check("luc dau chat_rate_limited = 0", _server.chat_rate_limited == 0)
	_ca = WebSocketMultiplayerPeer.new()
	_cb = WebSocketMultiplayerPeer.new()
	_check("client A tao ket noi", _ca.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
	_check("client B tao ket noi", _cb.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
	_phase = 0
	_phase_deadline_ms = _started_ms + PHASE_TIMEOUT_MS


func _process(_delta: float) -> bool:
	if _finished:
		return true
	_server.poll()
	_drain(_ca, _inbox_a)
	_drain(_cb, _inbox_b)
	if _ca2 != null:
		_drain(_ca2, _inbox_a2)
	var now := Time.get_ticks_msec()
	if now > _started_ms + GLOBAL_TIMEOUT_MS:
		_check("global timeout 90s (khong treo)", false,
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
	if _ca.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
			and _cb.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_check("client A ket noi", true)
		_check("client B ket noi", true)
		_send(_ca, {"type": "hello", "protocol": 1, "player_id": "player-a", "name": "An", "password": "mat-khau-test"})
		_send(_cb, {"type": "hello", "protocol": 1, "player_id": "player-b", "name": "Bình", "password": "mat-khau-test"})
		_phase = 1
		_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	var wa := _find(_inbox_a, "welcome")
	var wb := _find(_inbox_b, "welcome")
	if wa.is_empty() or wb.is_empty():
		return
	_check("A nhan welcome, peer_id > 0", int(wa.get("peer_id", 0)) > 0)
	_check("welcome B co 2 nguoi choi", (wb.get("players", []) as Array).size() == 2)
	# A gui 5 tin lien nhau — dung han muc, phai qua het.
	_first_chat_ms = Time.get_ticks_msec()
	for i in range(1, 6):
		_send(_ca, {"type": "chat", "text": "spam-%d" % i})
	_wait_until_ms = now + 800
	_step = 0
	_phase = 2
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	if now < _wait_until_ms:
		return
	_check("B nhan du 5 tin cua A", _count_chat(_inbox_b, "player-a") == 5,
		"got=%d" % _count_chat(_inbox_b, "player-a"))
	_check("A nhan echo du 5 tin", _count_chat(_inbox_a, "player-a") == 5)
	_check("server dem 5 tin chat", int(_server.data().get("chat_count", -1)) == 5)
	# A gui them 3 tin ngay trong cua so — phai bi chan het.
	_mark_b = _inbox_b.size()
	_mark_a = _inbox_a.size()
	_mark_dropped = _server.dropped_packets
	_mark_rate = _server.chat_rate_limited
	for i in range(6, 9):
		_send(_ca, {"type": "chat", "text": "spam-%d" % i})
	_wait_until_ms = now + 800
	_phase = 3
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase3(now: int) -> void:
	if now < _wait_until_ms:
		return
	_check("3 tin vuot khong toi B", _inbox_b.size() == _mark_b,
		"inbox_b=%d mark=%d" % [_inbox_b.size(), _mark_b])
	_check("3 tin vuot khong echo ve A", _inbox_a.size() == _mark_a + 1,
		"inbox_a=%d mark=%d" % [_inbox_a.size(), _mark_a])
	_check("server dem 3 tin bi chan", _server.chat_rate_limited - _mark_rate == 3,
		"got=%d" % (_server.chat_rate_limited - _mark_rate))
	_check("dropped_packets tang 3", _server.dropped_packets - _mark_dropped == 3)
	_check("server dem 5 tin chat (khong them)", int(_server.data().get("chat_count", -1)) == 5)
	var notice := _find(_inbox_a, "chat_rate_limited")
	_check("A nhan 1 thong bao chat_rate_limited", not notice.is_empty())
	_check("thong bao ghi dung max 5", int(notice.get("max", -1)) == 5)
	_check("thong bao ghi dung window 10000", int(notice.get("window_ms", -1)) == 10000)
	var retry := int(notice.get("retry_after_ms", -1))
	_check("retry_after_ms trong (0, 10000]", retry > 0 and retry <= 10000,
		"got=%d" % retry)
	_check("chi 1 thong bao trong cua so (khong spam lai)",
		_count_type(_inbox_a, "chat_rate_limited") == 1)
	_check("data() co chat_rate_limited >= 3",
		int(_server.data().get("chat_rate_limited", -1)) >= 3)
	# Cua so cua B doc lap — B gui 1 tin van qua.
	_mark_a = _inbox_a.size()
	_send(_cb, {"type": "chat", "text": "b-ok"})
	_wait_until_ms = now + 600
	_phase = 4
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase4(now: int) -> void:
	if now < _wait_until_ms:
		return
	_check("tin cua B toi A (cua so doc lap)", not _find_chat(_inbox_a, "b-ok").is_empty())
	_check("tin cua B vao chat_log", int(_server.data().get("chat_count", -1)) == 6)
	# Doi het cua so 10 giay ke tu tin dau cua A roi gui lai.
	_wait_until_ms = _first_chat_ms + PxbServer.CHAT_RATE_WINDOW_MS + 500
	_phase = 5
	_phase_deadline_ms = _wait_until_ms + PHASE_TIMEOUT_MS


func _phase5(now: int) -> void:
	if now < _wait_until_ms:
		return
	_mark_b = _inbox_b.size()
	_send(_ca, {"type": "chat", "text": "after-window"})
	_wait_until_ms = now + 800
	_phase = 6
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase6(now: int) -> void:
	if now < _wait_until_ms:
		return
	_check("het cua so: tin moi toi B", not _find_chat(_inbox_b, "after-window").is_empty())
	_check("server dem 7 tin chat", int(_server.data().get("chat_count", -1)) == 7)
	# A ngat ket noi — cua so bi xoa; noi lai thi duoc 5 tin moi.
	_ca.close()
	_wait_until_ms = now + 800
	_phase = 7
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase7(now: int) -> void:
	match _step:
		0:
			if now < _wait_until_ms:
				return
			var pres := _find_presence(_inbox_b, 1)
			if pres.is_empty():
				return
			_check("A roi: B nhan presence 1 nguoi", true)
			_check("server dem 1 nguoi choi", _server.player_count() == 1)
			_ca2 = WebSocketMultiplayerPeer.new()
			_ca2.create_client("ws://127.0.0.1:%d" % TEST_PORT)
			_step = 1
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS
		1:
			if _ca2.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
				_send(_ca2, {"type": "hello", "protocol": 1,
					"player_id": "player-a", "name": "An", "password": "mat-khau-test"})
				_wait_until_ms = now + 800
				_step = 2
		2:
			if now < _wait_until_ms:
				return
			var w := _find(_inbox_a2, "welcome")
			_check("A noi lai nhan welcome", not w.is_empty())
			_mark_b = _inbox_b.size()
			for i in range(1, 6):
				_send(_ca2, {"type": "chat", "text": "re-%d" % i})
			_wait_until_ms = now + 800
			_step = 3
		3:
			if now < _wait_until_ms:
				return
			_check("noi lai: 5 tin moi deu toi B (cua so sach)",
				_count_chat(_inbox_b, "player-a") == 5 + 1 + 5,
				"got=%d (5 spam + 1 after-window + 5 re)" % _count_chat(_inbox_b, "player-a"))
			_check("server dem 2 nguoi choi (A2+B)",
				_server.player_count() == 2)
			_check("server van chay", bool(_server.data().get("running", false)))
			_finish()


func _finish() -> void:
	if _finished:
		return
	_finished = true
	print("G4 R108 CHAT RATE TEST: %d/%d PASS" % [_pass, _pass + _fail])
	_server.stop_server()
	quit(0 if _fail == 0 else 1)


func _send(c: WebSocketMultiplayerPeer, d: Dictionary) -> void:
	c.put_packet(JSON.stringify(d).to_utf8_buffer())


func _drain(c: WebSocketMultiplayerPeer, inbox: Array) -> void:
	c.poll()
	while c.get_available_packet_count() > 0:
		var raw: PackedByteArray = c.get_packet()
		var v: Variant = JSON.parse_string(raw.get_string_from_utf8())
		if v is Dictionary:
			inbox.append(v)


func _find(inbox: Array, mtype: String) -> Dictionary:
	for m in inbox:
		if m is Dictionary and String(m.get("type", "")) == mtype:
			return m
	return {}


func _find_chat(inbox: Array, text: String) -> Dictionary:
	for m in inbox:
		if m is Dictionary and String(m.get("type", "")) == "chat" \
				and String(m.get("text", "")) == text:
			return m
	return {}


func _count_chat(inbox: Array, player_id: String) -> int:
	var n := 0
	for m in inbox:
		if m is Dictionary and String(m.get("type", "")) == "chat" \
				and String(m.get("player_id", "")) == player_id:
			n += 1
	return n


func _count_type(inbox: Array, mtype: String) -> int:
	var n := 0
	for m in inbox:
		if m is Dictionary and String(m.get("type", "")) == mtype:
			n += 1
	return n


func _find_presence(inbox: Array, count: int) -> Dictionary:
	for m in inbox:
		if m is Dictionary and String(m.get("type", "")) == "presence":
			var plist: Array = m.get("players", [])
			if plist.size() == count:
				return m
	return {}
