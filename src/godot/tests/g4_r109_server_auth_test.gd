extends SceneTree
## G4 R109 — AUTH PLAYER_ID (token server cap) — chay headless:
##   godot --headless --path src/godot -s res://tests/g4_r109_server_auth_test.gd
## Kiem tra: PxbServer (vong 109 + cap nhat vong 111 — login that
## bang mat khau) — hello dau thi server cap token 32 ky tu hex
## trong welcome; id moi BAT BUOC co password 4..64 ky tu (thieu →
## "auth-sai"); id da co + DANG ONLINE o socket khac: token dung →
## error "da-online", token sai / thieu → error "auth-sai"; id da co
## + DANG OFFLINE: token dung thi vao thang (welcome khong cap token
## moi), token sai / thieu thi CHI password dung moi duoc XOAY token
## moi (token cu het hieu luc ngay) — password sai / thieu →
## "auth-sai", KHONG xoay token; id chua co thi dang ky moi (token
## kem theo — neu co — bi bo qua, chi server moi cap); token persist
## qua restart (nap tu state file, entry ban bi bo). Client
## PxbOnline luu token tu welcome (file user:// + data()/from_data()),
## error auth-sai thi chi xoa token (giu id de noi lai kem password
## duoc xoay token moi) + phat signal ws_auth_failed, error da-online
## thi giu nguyen id + token.
## Socket la that (khong stub). In "G4 R109 AUTH TEST: n/n PASS".

const TEST_PORT := 18767
const STATE_PATH := "/tmp/pxb_r109_state.json"
const PHASE_TIMEOUT_MS := 20000
const GLOBAL_TIMEOUT_MS := 120000

var _pass := 0
var _fail := 0
var _server: PxbServer = null
var _server2: PxbServer = null
var _ca: WebSocketMultiplayerPeer = null
var _cb: WebSocketMultiplayerPeer = null
var _cc: WebSocketMultiplayerPeer = null
var _cd: WebSocketMultiplayerPeer = null
var _ce: WebSocketMultiplayerPeer = null
var _cf: WebSocketMultiplayerPeer = null
var _inbox_a: Array = []
var _inbox_b: Array = []
var _inbox_c: Array = []
var _inbox_d: Array = []
var _inbox_e: Array = []
var _inbox_f: Array = []
var _phase := 0
var _step := 0
var _phase_deadline_ms := 0
var _wait_until_ms := 0
var _mark_b := 0
var _mark_dropped := 0
var _started_ms := 0
var _finished := false
var _token_a := ""
var _token_b := ""
var _token_a2 := ""
var _online: PxbOnline = null
var _auth_fail_reason := ""
var _old_id := ""


func _check(test_name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", test_name)
	else:
		_fail += 1
		print("  FAIL ", test_name, " ", detail)


func _on_auth_fail(reason: String) -> void:
	_auth_fail_reason = reason


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	_check("const: token dai 32 ky tu hex", PxbServer.AUTH_TOKEN_LEN == 32)
	# Sinh token: dung dinh dang + khong trung nhau.
	var t1 := PxbServer.new_auth_token()
	var t2 := PxbServer.new_auth_token()
	_check("new_auth_token dung 32 ky tu hex",
		PxbServer._valid_auth_token(t1), t1)
	_check("2 token sinh lien nhau khac nhau", t1 != t2)
	_check("token ngan bi loai", not PxbServer._valid_auth_token("abc123"))
	_check("token dai 33 ky tu bi loai",
		not PxbServer._valid_auth_token(t1 + "a"))
	_check("token chu hoa bi loai",
		not PxbServer._valid_auth_token(t1.to_upper()))
	_check("token ky tu la bi loai",
		not PxbServer._valid_auth_token("g" + t1.substr(1)))
	_check("token rong bi loai", not PxbServer._valid_auth_token(""))
	# Client-level: PxbOnline luu token tu welcome + xu ly loi auth.
	_online = PxbOnline.new()
	root.add_child(_online)
	_online.ws_auth_failed.connect(_on_auth_fail)
	_online._handle_ws_message({"type": "welcome", "peer_id": 7,
		"players": [], "auth_token": t1})
	_check("client luu token tu welcome", _online.ws_auth_token == t1)
	_check("client ghi token xuong file",
		FileAccess.file_exists("user://pxb_auth_token.txt"))
	_online._handle_ws_message({"type": "welcome", "peer_id": 7,
		"players": []})
	_check("welcome khong token thi giu token cu",
		_online.ws_auth_token == t1)
	_online._handle_ws_message({"type": "welcome", "peer_id": 7,
		"players": [], "auth_token": "xyz"})
	_check("welcome token ban thi bo qua, giu token cu",
		_online.ws_auth_token == t1)
	_online.ws_auth_token = t1
	var d := _online.data()
	_check("data() co ws_auth_token", String(d.get("ws_auth_token", "")) == t1)
	var o2 := PxbOnline.new()
	root.add_child(o2)
	o2.from_data(d)
	_check("from_data() khoi phuc token", o2.ws_auth_token == t1)
	o2.from_data({"ws_auth_token": "xyz"})
	_check("from_data() token ban thi giu token cu", o2.ws_auth_token == t1)
	o2.from_data({})
	_check("from_data({}) giu token cu", o2.ws_auth_token == t1)
	_check("ensure_ws_auth_token() khoi phuc tu file",
		o2.ensure_ws_auth_token() == t1)
	# Loi auth-sai: phat signal + chi xoa token, GIU id de noi lai
	# kem password duoc server xoay token moi (vong 111 — khong
	# dang ky id moi).
	_old_id = "player-cu-123"
	_online.ws_player_id = _old_id
	_online.ws_auth_token = t1
	_auth_fail_reason = ""
	_online._handle_ws_message({"type": "error", "reason": "auth-sai"})
	_check("error auth-sai phat signal ws_auth_failed",
		_auth_fail_reason == "auth-sai", _auth_fail_reason)
	_check("auth-sai thi giu id cu",
		_online.ws_player_id == _old_id, _online.ws_player_id)
	_check("auth-sai thi xoa token", _online.ws_auth_token.is_empty())
	_check("auth-sai thi xoa file token",
		not FileAccess.file_exists("user://pxb_auth_token.txt"))
	# Loi da-online: phat signal NHUNG giu nguyen id + token.
	_online.ws_player_id = "player-giu-456"
	_online.ws_auth_token = t2
	_auth_fail_reason = ""
	_online._handle_ws_message({"type": "error", "reason": "da-online"})
	_check("error da-online phat signal ws_auth_failed",
		_auth_fail_reason == "da-online", _auth_fail_reason)
	_check("da-online thi giu id", _online.ws_player_id == "player-giu-456")
	_check("da-online thi giu token", _online.ws_auth_token == t2)
	o2.queue_free()
	# Server that qua socket loopback (persistence bat de test vong 6).
	if FileAccess.file_exists(STATE_PATH):
		DirAccess.remove_absolute(STATE_PATH)
	_server = PxbServer.new()
	_server.state_file_path = STATE_PATH
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18767", bool(r.get("ok", false)), str(r))
	_check("luc dau chua co id dang ky",
		int(_server.data().get("auth_registered", -1)) == 0)
	_ca = WebSocketMultiplayerPeer.new()
	_cb = WebSocketMultiplayerPeer.new()
	_cc = WebSocketMultiplayerPeer.new()
	_check("client A tao ket noi", _ca.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
	_check("client B tao ket noi", _cb.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
	_check("client C tao ket noi", _cc.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
	_phase = 0
	_phase_deadline_ms = _started_ms + PHASE_TIMEOUT_MS


func _process(_delta: float) -> bool:
	if _finished:
		return true
	_server.poll()
	if _server2 != null:
		_server2.poll()
	_drain(_ca, _inbox_a)
	_drain(_cb, _inbox_b)
	_drain(_cc, _inbox_c)
	_drain(_cd, _inbox_d)
	_drain(_ce, _inbox_e)
	_drain(_cf, _inbox_f)
	var now := Time.get_ticks_msec()
	if now > _started_ms + GLOBAL_TIMEOUT_MS:
		_check("global timeout 120s (khong treo)", false,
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
			and _cb.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
			and _cc.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_check("client A/B/C ket noi", true)
		_send(_ca, {"type": "hello", "protocol": 1, "player_id": "player-a", "name": "An", "password": "mat-khau-a"})
		_send(_cb, {"type": "hello", "protocol": 1, "player_id": "player-b", "name": "Bình", "password": "mat-khau-b"})
		_phase = 1
		_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	var wa := _find(_inbox_a, "welcome")
	var wb := _find(_inbox_b, "welcome")
	if wa.is_empty() or wb.is_empty():
		return
	_token_a = String(wa.get("auth_token", ""))
	_token_b = String(wb.get("auth_token", ""))
	_check("welcome A cap token dung dinh dang",
		PxbServer._valid_auth_token(_token_a), _token_a)
	_check("welcome B cap token dung dinh dang",
		PxbServer._valid_auth_token(_token_b), _token_b)
	_check("token A va B khac nhau", _token_a != _token_b)
	_check("server dem 2 id dang ky",
		int(_server.data().get("auth_registered", -1)) == 2)
	_check("server dem 2 nguoi choi", _server.player_count() == 2)
	# C thu gia mao A (dang online) + dang ky id moi kem token tu che.
	_mark_dropped = _server.dropped_packets
	_send(_cc, {"type": "hello", "protocol": 1, "player_id": "player-a",
		"name": "Ke gia mao", "auth_token": "00000000000000000000000000000000"})
	_send(_cc, {"type": "hello", "protocol": 1, "player_id": "player-a",
		"name": "Ke gia mao"})
	_send(_cc, {"type": "hello", "protocol": 1, "player_id": "player-c",
		"name": "Ke gia mao", "auth_token": _token_a, "password": "mat-khau-c"})
	_wait_until_ms = now + 800
	_phase = 2
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	if now < _wait_until_ms:
		return
	var errs := _count_type(_inbox_c, "error")
	_check("2 hello gia mao A dang online deu bi tu choi", errs == 2, "got=%d" % errs)
	var reasons: Array = []
	for m in _inbox_c:
		if m is Dictionary and String(m.get("type", "")) == "error":
			reasons.append(String(m.get("reason", "")))
	_check("ca 2 loi deu la auth-sai",
		reasons.count("auth-sai") == 2, str(reasons))
	var wc := _find(_inbox_c, "welcome")
	_check("id moi kem token tu che van dang ky duoc",
		not wc.is_empty())
	_check("token cap cho id moi khac token tu che",
		String(wc.get("auth_token", "")) != _token_a
		and PxbServer._valid_auth_token(String(wc.get("auth_token", ""))),
		str(wc.get("auth_token", "")))
	_check("server dem 3 id dang ky",
		int(_server.data().get("auth_registered", -1)) == 3)
	_check("server dem 3 nguoi choi", _server.player_count() == 3)
	_check("dropped_packets tang 2",
		_server.dropped_packets - _mark_dropped == 2)
	# C (dang la player-c) hello dung token cua A nhung A dang
	# online → da-online.
	_inbox_c = []
	_send(_cc, {"type": "hello", "protocol": 1, "player_id": "player-a",
		"name": "An", "auth_token": _token_a})
	_wait_until_ms = now + 800
	_phase = 3
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase3(now: int) -> void:
	if now < _wait_until_ms:
		return
	var err := _find(_inbox_c, "error")
	_check("cung id dang online + token dung thi bao da-online",
		String(err.get("reason", "")) == "da-online", str(err))
	_check("C van la player-c (khong cuop duoc id A)",
		_server.player_count() == 3)
	# A ngat — C noi lai bang token cu thi vao duoc.
	_ca.close()
	_wait_until_ms = now + 800
	_step = 0
	_phase = 4
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase4(now: int) -> void:
	match _step:
		0:
			if now < _wait_until_ms:
				return
			# Presence moi phai la 2 nguoi KHONG co player-a (B + C);
			# tin presence 2 nguoi cu (A + B) khong tinh.
			var pres := _find_presence_without(_inbox_b, 2, "player-a")
			if pres.is_empty():
				return
			_check("A roi: B nhan presence 2 nguoi (B + C)", true)
			_check("server dem 2 nguoi choi", _server.player_count() == 2)
			_send(_cc, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "auth_token": _token_a})
			_wait_until_ms = now + 800
			_step = 1
		1:
			if now < _wait_until_ms:
				return
			var w := _find(_inbox_c, "welcome")
			_check("noi lai bang token cu thi nhan welcome", not w.is_empty())
			_check("welcome noi lai khong cap token moi",
				String(w.get("auth_token", "")) == "", str(w.get("auth_token", "")))
			_check("server dem 2 nguoi choi (C nhu player-a + B)", _server.player_count() == 2)
			_mark_b = _inbox_b.size()
			_send(_cc, {"type": "chat", "text": "xin-chao-lai"})
			_wait_until_ms = now + 800
			_step = 2
		2:
			if now < _wait_until_ms:
				return
			_check("C chat duoc sau khi vao lai bang token",
				not _find_chat(_inbox_b, "xin-chao-lai").is_empty())
			# Luu state + chem them entry ban vao file, roi restart.
			var sv: Dictionary = _server.save_state()
			_check("save_state ok", bool(sv.get("ok", false)), str(sv))
			_check("file state ton tai", FileAccess.file_exists(STATE_PATH))
			_server.stop_server()
			var text := FileAccess.get_file_as_string(STATE_PATH)
			var parsed: Variant = JSON.parse_string(text)
			if parsed is Dictionary:
				var raw: Dictionary = parsed
				var auth: Dictionary = raw.get("auth_tokens", {})
				auth["id-xau"] = "xyz"
				auth[""] = _token_a
				auth["id-hoa"] = "AB12AB12AB12AB12AB12AB12AB12AB12"
				raw["auth_tokens"] = auth
				var f := FileAccess.open(STATE_PATH, FileAccess.WRITE)
				f.store_string(JSON.stringify(raw))
				f.close()
			_server2 = PxbServer.new()
			_server2.state_file_path = STATE_PATH
			root.add_child(_server2)
			var r2: Dictionary = _server2.start_server(TEST_PORT)
			_check("server moi mo lai cong sau restart", bool(r2.get("ok", false)), str(r2))
			_wait_until_ms = now + 800
			_step = 3
		3:
			if now < _wait_until_ms:
				return
			_check("restart: chi giu 3 id hop le (entry ban bi bo)",
				int(_server2.data().get("auth_registered", -1)) == 3,
				str(_server2.data().get("auth_registered", -1)))
			_cd = WebSocketMultiplayerPeer.new()
			_ce = WebSocketMultiplayerPeer.new()
			_check("client D tao ket noi", _cd.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
			_check("client E tao ket noi", _ce.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
			# Dat lai _step = 0 — phase 4 ket thuc o _step 3, khong
			# dat lai thi phase 5 chay thang buoc 3 (bo qua buoc
			# xoay token cua D).
			_step = 0
			_phase = 5
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase5(now: int) -> void:
	# Tren server moi (sau restart): D hello player-a KHONG token
	# nhung CO password dung (A dang offline — C cu da ngat theo
	# server cu) → xoay token moi (vong 111: khong password thi
	# auth-sai, khong xoay); E hello player-a bang token CU →
	# auth-sai.
	match _step:
		0:
			if _cd.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED \
					or _ce.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				return
			_send(_cd, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "password": "mat-khau-a"})
			_wait_until_ms = now + 800
			_step = 1
		1:
			if now < _wait_until_ms:
				return
			var w := _find(_inbox_d, "welcome")
			_check("id offline hello khong token nhung co password dung thi vao duoc", not w.is_empty())
			_token_a2 = String(w.get("auth_token", ""))
			_check("server xoay token moi (khac token cu)",
				PxbServer._valid_auth_token(_token_a2) and _token_a2 != _token_a,
				_token_a2)
			_send(_ce, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "auth_token": _token_a})
			_wait_until_ms = now + 800
			_step = 2
		2:
			if now < _wait_until_ms:
				return
			var err := _find(_inbox_e, "error")
			_check("token cu sau khi xoay thi bi auth-sai",
				String(err.get("reason", "")) == "auth-sai", str(err))
			_cd.close()
			_wait_until_ms = now + 800
			_step = 3
		3:
			if now < _wait_until_ms:
				return
			_cf = WebSocketMultiplayerPeer.new()
			_check("client F tao ket noi", _cf.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
			_step = 0
			_phase = 6
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase6(now: int) -> void:
	# F hello player-a bang token MOI (da xoay) → vao duoc;
	# hello player-b bang token sai → auth-sai.
	match _step:
		0:
			if _cf.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				return
			_inbox_f = []
			_send(_cf, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "auth_token": _token_a2})
			_wait_until_ms = now + 800
			_step = 1
		1:
			if now < _wait_until_ms:
				return
			var w := _find(_inbox_f, "welcome")
			_check("sau restart: token moi (da xoay) van vao duoc", not w.is_empty())
			_check("sau restart: khong cap token moi",
				String(w.get("auth_token", "")) == "")
			# auth-sai sau restart: E hello player-a (F dang online)
			# bang token sai → auth-sai (nhanh online khong xet
			# password — token sai la du; id offline + token sai +
			# password sai thi auth-sai, xem r111).
			_inbox_e = []
			_send(_ce, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "auth_token": "11111111111111111111111111111111"})
			_wait_until_ms = now + 800
			_step = 2
		2:
			if now < _wait_until_ms:
				return
			var err := _find(_inbox_e, "error")
			_check("sau restart: token sai vao id dang online thi auth-sai",
				String(err.get("reason", "")) == "auth-sai", str(err))
			_check("server van chay", bool(_server2.data().get("running", false)))
			_finish()


func _phase7(now: int) -> void:
	pass


func _finish() -> void:
	if _finished:
		return
	_finished = true
	print("G4 R109 AUTH TEST: %d/%d PASS" % [_pass, _pass + _fail])
	if _server != null:
		_server.stop_server()
	if _server2 != null:
		_server2.stop_server()
	if FileAccess.file_exists(STATE_PATH):
		DirAccess.remove_absolute(STATE_PATH)
	if FileAccess.file_exists("user://pxb_auth_token.txt"):
		DirAccess.remove_absolute("user://pxb_auth_token.txt")
	if FileAccess.file_exists("user://pxb_player_id.txt"):
		DirAccess.remove_absolute("user://pxb_player_id.txt")
	quit(0 if _fail == 0 else 1)


func _send(c: WebSocketMultiplayerPeer, d: Dictionary) -> void:
	c.put_packet(JSON.stringify(d).to_utf8_buffer())


func _drain(c: WebSocketMultiplayerPeer, inbox: Array) -> void:
	if c == null:
		return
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


# Presence co dung count nguoi va KHONG chua player_id cho truoc
# (de phan biet tin presence moi voi tin cu cung so nguoi).
func _find_presence_without(inbox: Array, count: int, missing_id: String) -> Dictionary:
	for m in inbox:
		if m is Dictionary and String(m.get("type", "")) == "presence":
			var plist: Array = m.get("players", [])
			if plist.size() != count:
				continue
			var has := false
			for p in plist:
				if p is Dictionary and String(p.get("player_id", "")) == missing_id:
					has = true
			if not has:
				return m
	return {}
