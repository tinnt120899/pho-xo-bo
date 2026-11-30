extends SceneTree
## G4 R111 — LOGIN THAT BANG MAT KHAU (bit khe ho claim id offline
## cua vong 109) — chay headless:
##   godot --headless --path src/godot -s res://tests/g4_r111_server_login_test.gd
## Kiem tra: PxbServer (vong 111) — id moi BAT BUOC co password
## 4..64 ky tu (thieu / ngan qua / dai qua → error "auth-sai",
## khong dang ky); id da co + DANG ONLINE: nhu vong 109 (token
## dung → "da-online", token sai → "auth-sai"); id da co + DANG
## OFFLINE: token dung thi vao thang, token sai / thieu thi CHI
## mat khau dung moi duoc xoay token moi — mat khau sai / thieu
## → "auth-sai" va KHONG xoay token (token cu van dung duoc);
## mat khau luu dang SHA-256 cua "player_id:password" (khong
## plaintext), persist qua restart (nap tu state file, entry ban
## bi bo); id cu chua co mat khau (di tru truoc vong 111): hello
## khong token kem password hop le thi DAT mat khau do 1 lan +
## xoay token moi, khong kem password → "auth-sai". Client
## PxbOnline: mat khau chi trong bo nho (khong vao data() / file /
## localStorage), set_ws_auth_password() validate 4..64, auth-sai
## thi xoa ca token + mat khau (giu id).
## Socket la that (khong stub). In "G4 R111 LOGIN TEST: n/n PASS".

const TEST_PORT := 18768
const STATE_PATH := "/tmp/pxb_r111_state.json"
const PHASE_TIMEOUT_MS := 20000
const GLOBAL_TIMEOUT_MS := 120000

var _pass := 0
var _fail := 0
var _server: PxbServer = null
var _server2: PxbServer = null
var _server3: PxbServer = null
var _c1: WebSocketMultiplayerPeer = null
var _c2: WebSocketMultiplayerPeer = null
var _c3: WebSocketMultiplayerPeer = null
var _inbox1: Array = []
var _inbox2: Array = []
var _inbox3: Array = []
var _phase := 0
var _step := 0
var _phase_deadline_ms := 0
var _wait_until_ms := 0
var _started_ms := 0
var _finished := false
var _token_a := ""
var _token_a2 := ""
var _token_b := ""
var _token_cu := ""
var _token_cu2 := ""
var _token_cu_old := "" # token chem vao file cho player-cu (di tru)
var _online: PxbOnline = null
var _auth_fail_reason := ""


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
	# Mat khau hop le: 4..64 ky tu.
	_check("const: password dai 4..64",
		PxbServer.AUTH_PASSWORD_MIN_LEN == 4 \
		and PxbServer.AUTH_PASSWORD_MAX_LEN == 64)
	_check("password 3 ky tu bi loai",
		not PxbServer._valid_password("abc"))
	_check("password 4 ky tu duoc chap nhan",
		PxbServer._valid_password("abcd"))
	_check("password 64 ky tu duoc chap nhan",
		PxbServer._valid_password("a".repeat(64)))
	_check("password 65 ky tu bi loai",
		not PxbServer._valid_password("a".repeat(65)))
	_check("password rong bi loai", not PxbServer._valid_password(""))
	# Hash: xac dinh + dung 64 ky tu hex + muoi theo player_id.
	var h1 := PxbServer._password_hash("player-a", "mat-khau-a")
	var h1b := PxbServer._password_hash("player-a", "mat-khau-a")
	var h2 := PxbServer._password_hash("player-a", "mat-khau-b")
	var h3 := PxbServer._password_hash("player-b", "mat-khau-a")
	_check("hash dung 64 ky tu hex",
		PxbServer._valid_password_hash(h1), h1)
	_check("hash cung input cho cung ket qua", h1 == h1b)
	_check("doi mat khau thi hash doi", h1 != h2)
	_check("doi player_id thi hash doi (muoi theo id)", h1 != h3)
	_check("hash ngan bi loai",
		not PxbServer._valid_password_hash("abc123"))
	_check("hash chu hoa bi loai",
		not PxbServer._valid_password_hash(h1.to_upper()))
	_check("hash ky tu la bi loai",
		not PxbServer._valid_password_hash("g" + h1.substr(1)))
	# Client-level: mat khau chi trong bo nho, validate 4..64.
	_online = PxbOnline.new()
	root.add_child(_online)
	_online.ws_auth_failed.connect(_on_auth_fail)
	_check("set password ngan thi false + xoa cu",
		not _online.set_ws_auth_password("abc") \
		and _online.ws_auth_password.is_empty())
	_check("set password hop le thi true + giu trong bo nho",
		_online.set_ws_auth_password("mat-khau-1") \
		and _online.ws_auth_password == "mat-khau-1")
	_online.clear_ws_auth_password()
	_check("clear_ws_auth_password xoa mat khau",
		_online.ws_auth_password.is_empty())
	# data() KHONG co mat khau — mat khau khong luu kho ben.
	_online.set_ws_auth_password("mat-khau-1")
	var d := _online.data()
	_check("data() khong co ws_auth_password",
		not d.has("ws_auth_password"))
	var o2 := PxbOnline.new()
	root.add_child(o2)
	o2.from_data(d)
	_check("from_data() khong khoi phuc mat khau",
		o2.ws_auth_password.is_empty())
	# Loi auth-sai: phat signal + xoa ca token + mat khau, GIU id.
	_online.ws_player_id = "player-giu-789"
	_online.ws_auth_token = PxbServer.new_auth_token()
	_online.set_ws_auth_password("mat-khau-1")
	_auth_fail_reason = ""
	_online._handle_ws_message({"type": "error", "reason": "auth-sai"})
	_check("error auth-sai phat signal ws_auth_failed",
		_auth_fail_reason == "auth-sai", _auth_fail_reason)
	_check("auth-sai thi giu id cu",
		_online.ws_player_id == "player-giu-789", _online.ws_player_id)
	_check("auth-sai thi xoa token", _online.ws_auth_token.is_empty())
	_check("auth-sai thi xoa mat khau trong bo nho",
		_online.ws_auth_password.is_empty())
	o2.queue_free()
	# Server that qua socket loopback.
	if FileAccess.file_exists(STATE_PATH):
		DirAccess.remove_absolute(STATE_PATH)
	_server = PxbServer.new()
	_server.state_file_path = STATE_PATH
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18768", bool(r.get("ok", false)), str(r))
	_check("luc dau chua co id dang ky",
		int(_server.data().get("auth_registered", -1)) == 0)
	_check("luc dau chua co mat khau nao",
		int(_server.data().get("auth_passwords_registered", -1)) == 0)
	_c1 = WebSocketMultiplayerPeer.new()
	_c2 = WebSocketMultiplayerPeer.new()
	_c3 = WebSocketMultiplayerPeer.new()
	_check("client 1 tao ket noi", _c1.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
	_check("client 2 tao ket noi", _c2.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
	_check("client 3 tao ket noi", _c3.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
	_phase = 0
	_phase_deadline_ms = _started_ms + PHASE_TIMEOUT_MS


func _process(_delta: float) -> bool:
	if _finished:
		return true
	_server.poll()
	if _server2 != null:
		_server2.poll()
	if _server3 != null:
		_server3.poll()
	_drain(_c1, _inbox1)
	_drain(_c2, _inbox2)
	_drain(_c3, _inbox3)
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
	if _c1.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
			and _c2.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
			and _c3.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_check("client 1/2/3 ket noi", true)
		# Id moi KHONG password → tu choi; id moi CO password →
		# dang ky; id moi password NGAN → tu choi.
		_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-a", "name": "An"})
		_send(_c2, {"type": "hello", "protocol": 1, "player_id": "player-b",
			"name": "Bình", "password": "mat-khau-b"})
		_send(_c3, {"type": "hello", "protocol": 1, "player_id": "player-c",
			"name": "Chi", "password": "abc"})
		_wait_until_ms = now + 800
		_phase = 1
		_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	if now < _wait_until_ms:
		return
	var e1 := _find(_inbox1, "error")
	_check("id moi khong password thi auth-sai",
		String(e1.get("reason", "")) == "auth-sai", str(e1))
	var wb := _find(_inbox2, "welcome")
	_token_b = String(wb.get("auth_token", ""))
	_check("id moi co password thi dang ky + cap token",
		PxbServer._valid_auth_token(_token_b), _token_b)
	var e3 := _find(_inbox3, "error")
	_check("id moi password ngan (3 ky tu) thi auth-sai",
		String(e3.get("reason", "")) == "auth-sai", str(e3))
	_check("server chi dem 1 id dang ky",
		int(_server.data().get("auth_registered", -1)) == 1)
	_check("server chi dem 1 mat khau",
		int(_server.data().get("auth_passwords_registered", -1)) == 1)
	_check("server dem 1 nguoi choi", _server.player_count() == 1)
	# Dang ky player-a bang password; c3 gia mao A dang online.
	_inbox1 = []
	_inbox3 = []
	_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-a",
		"name": "An", "password": "mat-khau-a"})
	_wait_until_ms = now + 800
	_phase = 2
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	if now < _wait_until_ms:
		return
	var wa := _find(_inbox1, "welcome")
	_token_a = String(wa.get("auth_token", ""))
	_check("dang ky player-a bang password thi cap token",
		PxbServer._valid_auth_token(_token_a), _token_a)
	_check("token A va B khac nhau", _token_a != _token_b)
	_check("server dem 2 id dang ky",
		int(_server.data().get("auth_registered", -1)) == 2)
	_check("server dem 2 mat khau",
		int(_server.data().get("auth_passwords_registered", -1)) == 2)
	_check("server dem 2 nguoi choi", _server.player_count() == 2)
	# A dang online: c3 hello A bang password SAI (khong token)
	# → auth-sai (khong duoc vao, khong xoay token).
	_send(_c3, {"type": "hello", "protocol": 1, "player_id": "player-a",
		"name": "Ke gia mao", "password": "sai-sai-sai"})
	_wait_until_ms = now + 800
	_phase = 3
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase3(now: int) -> void:
	if now < _wait_until_ms:
		return
	var err := _find(_inbox3, "error")
	_check("id dang online + password sai thi auth-sai",
		String(err.get("reason", "")) == "auth-sai", str(err))
	# A ngat — c3 hello A khong token khong password → auth-sai
	# (KHONG xoay token nhu vong 109); token cu van dung duoc.
	_c1.close()
	_wait_until_ms = now + 800
	_step = 0
	_phase = 4
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase4(now: int) -> void:
	match _step:
		0:
			if now < _wait_until_ms:
				return
			# Presence [B] (1 nguoi, khong co A) da co tu luc B
			# hello truoc A nen khong phan biet duoc — cho truc
			# tiep server dem con 1 nguoi (A ngat that).
			if _server.player_count() != 1:
				return
			_check("A roi: server dem 1 nguoi choi", true)
			_inbox3 = []
			_send(_c3, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "Ke gia mao"})
			_wait_until_ms = now + 800
			_step = 1
		1:
			if now < _wait_until_ms:
				return
			var e := _find(_inbox3, "error")
			_check("id offline hello khong token khong password thi auth-sai",
				String(e.get("reason", "")) == "auth-sai", str(e))
			_check("khong co welcome nao bi lot", _find(_inbox3, "welcome").is_empty())
			# Token cu van dung duoc — chung to khong bi xoay.
			_c1 = WebSocketMultiplayerPeer.new()
			_check("client 1 tao ket noi lai",
				_c1.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
			_wait_until_ms = now + 800
			_step = 2
		2:
			if _c1.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				return
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "auth_token": _token_a})
			_wait_until_ms = now + 800
			_step = 3
		3:
			if now < _wait_until_ms:
				return
			var w := _find(_inbox1, "welcome")
			_check("token cu van vao duoc sau khi bi hello khong password",
				not w.is_empty())
			_check("welcome noi lai khong cap token moi",
				String(w.get("auth_token", "")) == "", str(w.get("auth_token", "")))
			_c1.close()
			_wait_until_ms = now + 800
			_step = 4
		4:
			if now < _wait_until_ms:
				return
			# Hello bang password SAI cung khong xoay token.
			_inbox3 = []
			_send(_c3, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "Ke gia mao", "password": "sai-sai-sai"})
			_wait_until_ms = now + 800
			_step = 5
		5:
			if now < _wait_until_ms:
				return
			var e2 := _find(_inbox3, "error")
			_check("id offline + password sai thi auth-sai",
				String(e2.get("reason", "")) == "auth-sai", str(e2))
			_c1 = WebSocketMultiplayerPeer.new()
			_check("client 1 tao ket noi lai lan 2",
				_c1.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
			_wait_until_ms = now + 800
			_step = 6
		6:
			if _c1.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				return
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "auth_token": _token_a})
			_wait_until_ms = now + 800
			_step = 7
		7:
			if now < _wait_until_ms:
				return
			var w2 := _find(_inbox1, "welcome")
			_check("token cu van vao duoc sau khi bi hello password sai",
				not w2.is_empty())
			_c1.close()
			_wait_until_ms = now + 800
			_step = 0
			_phase = 5
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase5(now: int) -> void:
	match _step:
		0:
			if now < _wait_until_ms:
				return
			# Mat khau DUNG thi xoay token moi; token cu chet ngay.
			_inbox3 = []
			_send(_c3, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "password": "mat-khau-a"})
			_wait_until_ms = now + 800
			_step = 1
		1:
			if now < _wait_until_ms:
				return
			var w := _find(_inbox3, "welcome")
			_token_a2 = String(w.get("auth_token", ""))
			_check("id offline + password dung thi xoay token moi",
				PxbServer._valid_auth_token(_token_a2) and _token_a2 != _token_a,
				_token_a2)
			_c1 = WebSocketMultiplayerPeer.new()
			_check("client 1 tao ket noi lai lan 3",
				_c1.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
			_wait_until_ms = now + 800
			_step = 2
		2:
			if _c1.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				return
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "auth_token": _token_a})
			_wait_until_ms = now + 800
			_step = 3
		3:
			if now < _wait_until_ms:
				return
			var e := _find(_inbox1, "error")
			_check("token cu sau khi xoay thi bi auth-sai",
				String(e.get("reason", "")) == "auth-sai", str(e))
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "auth_token": _token_a2})
			_wait_until_ms = now + 800
			_step = 4
		4:
			if now < _wait_until_ms:
				return
			# c3 dang giu player-a (sau khi xoay token o buoc 1)
			# — phai ngat c3 truoc thi c1 moi vao duoc bang token
			# moi; neu khong server tra da-online (dung luat).
			_c3.close()
			_wait_until_ms = now + 800
			_step = 5
		5:
			if now < _wait_until_ms:
				return
			if _server.player_count() != 1:
				return
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "auth_token": _token_a2})
			_wait_until_ms = now + 800
			_step = 6
		6:
			if now < _wait_until_ms:
				return
			var w2 := _find(_inbox1, "welcome")
			_check("token moi (da xoay) vao duoc", not w2.is_empty())
			_check("token moi khong cap lai",
				String(w2.get("auth_token", "")) == "")
			# A dang online (c1): c3 moi hello A bang token moi → da-online.
			_c3 = WebSocketMultiplayerPeer.new()
			_check("client 3 tao ket noi lai",
				_c3.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
			_wait_until_ms = now + 800
			_step = 7
		7:
			if _c3.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				return
			_inbox3 = []
			_send(_c3, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "auth_token": _token_a2})
			_wait_until_ms = now + 800
			_step = 8
		8:
			if now < _wait_until_ms:
				return
			var e2 := _find(_inbox3, "error")
			_check("id dang online + token dung thi da-online",
				String(e2.get("reason", "")) == "da-online", str(e2))
			# Luu state + chem them entry ban + entry di tru
			# (player-cu co token nhung chua co mat khau), restart.
			var sv: Dictionary = _server.save_state()
			_check("save_state ok", bool(sv.get("ok", false)), str(sv))
			_check("file state ton tai", FileAccess.file_exists(STATE_PATH))
			_server.stop_server()
			var text := FileAccess.get_file_as_string(STATE_PATH)
			_check("state file khong chua plaintext mat khau",
				not text.contains("mat-khau-a") and not text.contains("mat-khau-b"),
				"file co plaintext!")
			var parsed: Variant = JSON.parse_string(text)
			if parsed is Dictionary:
				var raw: Dictionary = parsed
				var auth_pw: Dictionary = raw.get("auth_passwords", {})
				# Vong 112: entry luu dang salted {"salt","hash"} —
				# hash phai khop salt rieng + player_id + password.
				var entry_a: Variant = auth_pw.get("player-a", {})
				_check("state file luu dung entry salted cua player-a",
					entry_a is Dictionary \
					and PxbServer._valid_password_entry(entry_a as Dictionary) \
					and String((entry_a as Dictionary).get("hash", "")) == PxbServer._salted_password_hash(String((entry_a as Dictionary).get("salt", "")), "player-a", "mat-khau-a"),
					str(entry_a))
				auth_pw["id-xau"] = "xyz"
				auth_pw[""] = PxbServer._password_hash("id-xau", "mat-khau-x")
				auth_pw["id-hoa"] = PxbServer._password_hash("player-a", "mat-khau-a").to_upper()
				raw["auth_passwords"] = auth_pw
				var auth_tok: Dictionary = raw.get("auth_tokens", {})
				_token_cu_old = PxbServer.new_auth_token()
				auth_tok["player-cu"] = _token_cu_old
				raw["auth_tokens"] = auth_tok
				var f := FileAccess.open(STATE_PATH, FileAccess.WRITE)
				f.store_string(JSON.stringify(raw))
				f.close()
			_server2 = PxbServer.new()
			_server2.state_file_path = STATE_PATH
			root.add_child(_server2)
			var r2: Dictionary = _server2.start_server(TEST_PORT)
			_check("server moi mo lai cong sau restart", bool(r2.get("ok", false)), str(r2))
			_wait_until_ms = now + 800
			_step = 0
			_phase = 6
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase6(now: int) -> void:
	match _step:
		0:
			if now < _wait_until_ms:
				return
			_check("restart: chi giu 2 mat khau hop le (entry ban bi bo)",
				int(_server2.data().get("auth_passwords_registered", -1)) == 2,
				str(_server2.data().get("auth_passwords_registered", -1)))
			_check("restart: dem 3 id dang ky (them player-cu)",
				int(_server2.data().get("auth_registered", -1)) == 3,
				str(_server2.data().get("auth_registered", -1)))
			# c1/c3 ket noi lai tren server moi (socket cu da chet
			# theo server cu — tao moi).
			_c1 = WebSocketMultiplayerPeer.new()
			_c3 = WebSocketMultiplayerPeer.new()
			_check("client 1 tao ket noi tren server moi",
				_c1.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
			_check("client 3 tao ket noi tren server moi",
				_c3.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
			_wait_until_ms = now + 800
			_step = 1
		1:
			if _c1.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED \
					or _c3.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				return
			# Di tru: player-cu chua co mat khau — hello khong
			# token khong password → auth-sai.
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-cu",
				"name": "Cu"})
			_wait_until_ms = now + 800
			_step = 2
		2:
			if now < _wait_until_ms:
				return
			var e := _find(_inbox1, "error")
			_check("id di tru khong password thi auth-sai",
				String(e.get("reason", "")) == "auth-sai", str(e))
			# Hello kem password hop le thi DAT mat khau 1 lan +
			# xoay token moi.
			_inbox3 = []
			_send(_c3, {"type": "hello", "protocol": 1, "player_id": "player-cu",
				"name": "Cu", "password": "legacy-123"})
			_wait_until_ms = now + 800
			_step = 3
		3:
			if now < _wait_until_ms:
				return
			var w := _find(_inbox3, "welcome")
			_token_cu = String(w.get("auth_token", ""))
			_check("id di tru + password hop le thi dat mat khau + cap token",
				PxbServer._valid_auth_token(_token_cu), _token_cu)
			_check("server dem 3 mat khau sau khi dat mat khau di tru",
				int(_server2.data().get("auth_passwords_registered", -1)) == 3)
			_c3.close()
			_wait_until_ms = now + 800
			_step = 4
		4:
			if now < _wait_until_ms:
				return
			# Token cu cua player-cu (chem vao file) chet sau khi
			# dat mat khau; password sai cung khong vao duoc.
			# (Doc token cu tu bien _token_cu_old — file state
			# tren dia co the da bi server tu ghi de sau restart.)
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-cu",
				"name": "Cu", "auth_token": _token_cu_old})
			_wait_until_ms = now + 800
			_step = 5
		5:
			if now < _wait_until_ms:
				return
			var e2 := _find(_inbox1, "error")
			_check("token cu cua id di tru chet sau khi dat mat khau",
				String(e2.get("reason", "")) == "auth-sai", str(e2))
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-cu",
				"name": "Cu", "password": "sai-sai-sai"})
			_wait_until_ms = now + 800
			_step = 6
		6:
			if now < _wait_until_ms:
				return
			var e3 := _find(_inbox1, "error")
			_check("id di tru + password sai thi auth-sai",
				String(e3.get("reason", "")) == "auth-sai", str(e3))
			# Password dung thi xoay token moi (lan 2).
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-cu",
				"name": "Cu", "password": "legacy-123"})
			_wait_until_ms = now + 800
			_step = 7
		7:
			if now < _wait_until_ms:
				return
			var w2 := _find(_inbox1, "welcome")
			_token_cu2 = String(w2.get("auth_token", ""))
			_check("id di tru + password dung thi xoay token moi",
				PxbServer._valid_auth_token(_token_cu2) and _token_cu2 != _token_cu,
				_token_cu2)
			# Luu state server2, restart lan 2 de kiem password
			# persist (player-a + player-cu).
			var sv2: Dictionary = _server2.save_state()
			_check("save_state lan 2 ok", bool(sv2.get("ok", false)), str(sv2))
			_server2.stop_server()
			_server3 = PxbServer.new()
			_server3.state_file_path = STATE_PATH
			root.add_child(_server3)
			var r3: Dictionary = _server3.start_server(TEST_PORT)
			_check("server thu 3 mo lai cong sau restart", bool(r3.get("ok", false)), str(r3))
			_wait_until_ms = now + 800
			_step = 0
			_phase = 7
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase7(now: int) -> void:
	match _step:
		0:
			if now < _wait_until_ms:
				return
			_check("restart lan 2: van giu 3 mat khau",
				int(_server3.data().get("auth_passwords_registered", -1)) == 3,
				str(_server3.data().get("auth_passwords_registered", -1)))
			_c1 = WebSocketMultiplayerPeer.new()
			_check("client 1 tao ket noi tren server thu 3",
				_c1.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
			_wait_until_ms = now + 800
			_step = 1
		1:
			if _c1.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				return
			# Sau restart: mat khau van dung duoc (persist).
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-a",
				"name": "An", "password": "mat-khau-a"})
			_wait_until_ms = now + 800
			_step = 2
		2:
			if now < _wait_until_ms:
				return
			var w := _find(_inbox1, "welcome")
			_check("sau restart lan 2: password van xoay token duoc",
				PxbServer._valid_auth_token(String(w.get("auth_token", ""))),
				str(w.get("auth_token", "")))
			_check("server van chay", bool(_server3.data().get("running", false)))
			_finish()


func _finish() -> void:
	if _finished:
		return
	_finished = true
	print("G4 R111 LOGIN TEST: %d/%d PASS" % [_pass, _pass + _fail])
	if _server != null:
		_server.stop_server()
	if _server2 != null:
		_server2.stop_server()
	if _server3 != null:
		_server3.stop_server()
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
