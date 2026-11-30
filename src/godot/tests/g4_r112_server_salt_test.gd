extends SceneTree
## G4 R112 — SALT NGAU NHIEN RIENG CHO HASH MAT KHAU (vong 112)
## — chay headless:
##   godot --headless --path src/godot -s res://tests/g4_r112_server_salt_test.gd
## Kiem tra: PxbServer (vong 112) — moi mat khau luu dang entry
## {"salt": <32 ky tu hex ngau nhien rieng>, "hash": SHA-256 cua
## "salt:player_id:password"}; 2 id cung mat khau cho 2 salt +
## 2 hash khac nhau; salt sinh ngau nhien (Crypto, 16 byte);
## hash salted khac hash cu vong 111 (SHA-256 cua
## "player_id:password"); entry cu dang String van verify duoc
## va TU NANG CAP len dang salted ngay khi chu id dang nhap dung
## mat khau (sai thi khong nang cap); entry ban trong state file
## (thieu khoa / thua khoa / salt sai dinh dang / hash sai dinh
## dang / kieu khac) bi bo khi nap; salted persist qua restart.
## Socket la that (khong stub). In "G4 R112 SALT TEST: n/n PASS".

const TEST_PORT := 18769
const STATE_PATH := "/tmp/pxb_r112_state.json"
const INIT_STATE_PATH := "/tmp/pxb_r112_init_state.json"
const PHASE_TIMEOUT_MS := 20000
const GLOBAL_TIMEOUT_MS := 120000

var _pass := 0
var _fail := 0
var _server: PxbServer = null
var _server2: PxbServer = null
var _server3: PxbServer = null
var _c1: WebSocketMultiplayerPeer = null
var _c2: WebSocketMultiplayerPeer = null
var _inbox1: Array = []
var _inbox2: Array = []
var _phase := 0
var _step := 0
var _phase_deadline_ms := 0
var _wait_until_ms := 0
var _started_ms := 0
var _finished := false
var _token_s1 := ""
var _token_s2 := ""
var _token_cu := ""
var _token_cu2 := ""
var _token_cu_old := ""
var _salt_cu := ""


func _check(test_name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", test_name)
	else:
		_fail += 1
		print("  FAIL ", test_name, " ", detail)


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	_check("const: salt dai 32 ky tu hex",
		PxbServer.AUTH_PASSWORD_SALT_LEN == 32)
	# Salt: sinh ngau nhien, dung dinh dang, khac nhau moi lan.
	var s1 := PxbServer._new_password_salt()
	var s2 := PxbServer._new_password_salt()
	_check("salt moi sinh dung 32 ky tu hex",
		PxbServer._valid_password_salt(s1), s1)
	_check("2 salt sinh lien tiep khac nhau", s1 != s2, s1 + " vs " + s2)
	_check("salt ngan bi loai",
		not PxbServer._valid_password_salt("abc123"))
	_check("salt chu hoa bi loai",
		not PxbServer._valid_password_salt(s1.to_upper()))
	_check("salt ky tu la bi loai",
		not PxbServer._valid_password_salt("g" + s1.substr(1)))
	# Hash salted: xac dinh theo salt, khac hash cu vong 111.
	var hs1 := PxbServer._salted_password_hash(s1, "player-a", "mat-khau-a")
	var hs1b := PxbServer._salted_password_hash(s1, "player-a", "mat-khau-a")
	var hs2 := PxbServer._salted_password_hash(s2, "player-a", "mat-khau-a")
	var hs3 := PxbServer._salted_password_hash(s1, "player-b", "mat-khau-a")
	var hs4 := PxbServer._salted_password_hash(s1, "player-a", "mat-khau-b")
	_check("hash salted dung 64 ky tu hex",
		PxbServer._valid_password_hash(hs1), hs1)
	_check("hash salted cung input cho cung ket qua", hs1 == hs1b)
	_check("doi salt thi hash salted doi", hs1 != hs2)
	_check("doi player_id thi hash salted doi", hs1 != hs3)
	_check("doi mat khau thi hash salted doi", hs1 != hs4)
	_check("hash salted khac hash cu vong 111",
		hs1 != PxbServer._password_hash("player-a", "mat-khau-a"))
	# Entry salted hop le / ban.
	var good := {"salt": s1, "hash": hs1}
	_check("entry salted dung dinh dang duoc chap nhan",
		PxbServer._valid_password_entry(good))
	_check("entry thieu salt bi loai",
		not PxbServer._valid_password_entry({"hash": hs1}))
	_check("entry thieu hash bi loai",
		not PxbServer._valid_password_entry({"salt": s1}))
	_check("entry thua khoa bi loai",
		not PxbServer._valid_password_entry({"salt": s1, "hash": hs1, "x": "1"}))
	_check("entry salt chu hoa bi loai",
		not PxbServer._valid_password_entry({"salt": s1.to_upper(), "hash": hs1}))
	_check("entry hash ngan bi loai",
		not PxbServer._valid_password_entry({"salt": s1, "hash": "abc"}))
	_check("entry salt khong phai string bi loai",
		not PxbServer._valid_password_entry({"salt": 123, "hash": hs1}))
	# _password_matches: ca 2 dang entry.
	_check("matches: entry salted + password dung",
		PxbServer._password_matches("player-a", "mat-khau-a", good))
	_check("matches: entry salted + password sai thi false",
		not PxbServer._password_matches("player-a", "sai-sai", good))
	_check("matches: entry salted + player_id sai thi false",
		not PxbServer._password_matches("player-b", "mat-khau-a", good))
	var legacy := PxbServer._password_hash("player-a", "mat-khau-a")
	_check("matches: entry cu String + password dung",
		PxbServer._password_matches("player-a", "mat-khau-a", legacy))
	_check("matches: entry cu String + password sai thi false",
		not PxbServer._password_matches("player-a", "sai-sai", legacy))
	_check("matches: entry kieu la thi false",
		not PxbServer._password_matches("player-a", "mat-khau-a", 123))
	_check("matches: entry dict rong thi false",
		not PxbServer._password_matches("player-a", "mat-khau-a", {}))
	# _store_password: luu dang salted + sinh salt moi moi lan.
	var s0 := PxbServer.new()
	s0.state_file_path = INIT_STATE_PATH
	root.add_child(s0)
	s0._store_password("id-x", "mat-khau-chung")
	var e1: Variant = s0._auth_passwords.get("id-x", {})
	var salt1 := ""
	if e1 is Dictionary:
		salt1 = String((e1 as Dictionary).get("salt", ""))
	_check("store: entry luu dang salted hop le",
		e1 is Dictionary and PxbServer._valid_password_entry(e1 as Dictionary),
		str(e1))
	_check("store: hash khop salt rieng + id + password",
		e1 is Dictionary and String((e1 as Dictionary).get("hash", "")) == PxbServer._salted_password_hash(salt1, "id-x", "mat-khau-chung"))
	s0._store_password("id-x", "mat-khau-chung")
	var e1b: Variant = s0._auth_passwords.get("id-x", {})
	var salt1b := ""
	if e1b is Dictionary:
		salt1b = String((e1b as Dictionary).get("salt", ""))
	_check("store lai: salt xoay moi (khac salt cu)",
		not salt1.is_empty() and not salt1b.is_empty() and salt1 != salt1b,
		salt1 + " vs " + salt1b)
	s0._store_password("id-y", "mat-khau-chung")
	var e2: Variant = s0._auth_passwords.get("id-y", {})
	_check("2 id cung mat khau: salt khac nhau",
		e1b is Dictionary and e2 is Dictionary \
		and String((e1b as Dictionary).get("salt", "")) != String((e2 as Dictionary).get("salt", "")))
	_check("2 id cung mat khau: hash khac nhau",
		e1b is Dictionary and e2 is Dictionary \
		and String((e1b as Dictionary).get("hash", "")) != String((e2 as Dictionary).get("hash", "")))
	s0.queue_free()
	if FileAccess.file_exists(INIT_STATE_PATH):
		DirAccess.remove_absolute(INIT_STATE_PATH)
	# Server that qua socket loopback.
	if FileAccess.file_exists(STATE_PATH):
		DirAccess.remove_absolute(STATE_PATH)
	_server = PxbServer.new()
	_server.state_file_path = STATE_PATH
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18769", bool(r.get("ok", false)), str(r))
	_check("luc dau chua co mat khau nao",
		int(_server.data().get("auth_passwords_registered", -1)) == 0)
	_c1 = WebSocketMultiplayerPeer.new()
	_c2 = WebSocketMultiplayerPeer.new()
	_check("client 1 tao ket noi", _c1.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
	_check("client 2 tao ket noi", _c2.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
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
	return false


func _phase0(now: int) -> void:
	if _c1.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
			and _c2.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_check("client 1/2 ket noi", true)
		# 2 id DANG KY CUNG MAT KHAU — salt/hash phai khac nhau.
		_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-s1",
			"name": "Mot", "password": "mat-khau-chung"})
		_send(_c2, {"type": "hello", "protocol": 1, "player_id": "player-s2",
			"name": "Hai", "password": "mat-khau-chung"})
		_wait_until_ms = now + 800
		_phase = 1
		_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	if now < _wait_until_ms:
		return
	var w1 := _find(_inbox1, "welcome")
	_token_s1 = String(w1.get("auth_token", ""))
	_check("player-s1 dang ky duoc + cap token",
		PxbServer._valid_auth_token(_token_s1), _token_s1)
	var w2 := _find(_inbox2, "welcome")
	_token_s2 = String(w2.get("auth_token", ""))
	_check("player-s2 dang ky duoc + cap token",
		PxbServer._valid_auth_token(_token_s2), _token_s2)
	_check("server dem 2 mat khau",
		int(_server.data().get("auth_passwords_registered", -1)) == 2)
	# Luu state + kiem tra file: entry salted, salt/hash khac
	# nhau giua 2 id cung mat khau, khong co plaintext.
	var sv: Dictionary = _server.save_state()
	_check("save_state ok", bool(sv.get("ok", false)), str(sv))
	_server.stop_server()
	var text := FileAccess.get_file_as_string(STATE_PATH)
	_check("state file khong chua plaintext mat khau",
		not text.contains("mat-khau-chung"), "file co plaintext!")
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		var raw: Dictionary = parsed
		var auth_pw: Dictionary = raw.get("auth_passwords", {})
		var es1: Variant = auth_pw.get("player-s1", {})
		var es2: Variant = auth_pw.get("player-s2", {})
		_check("state file: player-s1 luu dang salted",
			es1 is Dictionary and PxbServer._valid_password_entry(es1 as Dictionary),
			str(es1))
		_check("state file: player-s2 luu dang salted",
			es2 is Dictionary and PxbServer._valid_password_entry(es2 as Dictionary),
			str(es2))
		_check("cung mat khau: 2 salt khac nhau tren file",
			es1 is Dictionary and es2 is Dictionary \
			and String((es1 as Dictionary).get("salt", "")) != String((es2 as Dictionary).get("salt", "")))
		_check("cung mat khau: 2 hash khac nhau tren file",
			es1 is Dictionary and es2 is Dictionary \
			and String((es1 as Dictionary).get("hash", "")) != String((es2 as Dictionary).get("hash", "")))
		_check("hash player-s1 khop salt rieng cua no",
			es1 is Dictionary \
			and String((es1 as Dictionary).get("hash", "")) == PxbServer._salted_password_hash(String((es1 as Dictionary).get("salt", "")), "player-s1", "mat-khau-chung"))
		# Chem entry ban + entry cu dang String (di tru vong 111)
		# de kiem cleaner + nang cap o phase sau.
		auth_pw["id-thieu-hash"] = {"salt": PxbServer._new_password_salt()}
		auth_pw["id-thua-khoa"] = {"salt": PxbServer._new_password_salt(),
			"hash": PxbServer._salted_password_hash(PxbServer._new_password_salt(), "id-thua-khoa", "x"), "them": "1"}
		auth_pw["id-salt-hoa"] = {"salt": PxbServer._new_password_salt().to_upper(),
			"hash": PxbServer._salted_password_hash(PxbServer._new_password_salt(), "id-salt-hoa", "x")}
		auth_pw["id-hash-ngan"] = {"salt": PxbServer._new_password_salt(), "hash": "abc"}
		auth_pw["id-kieu-la"] = 12345
		auth_pw["id-chu-hoa"] = PxbServer._password_hash("player-s1", "mat-khau-chung").to_upper()
		auth_pw["player-cu"] = PxbServer._password_hash("player-cu", "legacy-123")
		var auth_tok: Dictionary = raw.get("auth_tokens", {})
		_token_cu_old = PxbServer.new_auth_token()
		auth_tok["player-cu"] = _token_cu_old
		raw["auth_tokens"] = auth_tok
		raw["auth_passwords"] = auth_pw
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
	_phase = 2
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	match _step:
		0:
			if now < _wait_until_ms:
				return
			# Chi giu 3 entry hop le: s1, s2 (salted) + player-cu
			# (String cu) — 6 entry ban bi bo.
			_check("restart: chi giu 3 mat khau hop le (entry ban bi bo)",
				int(_server2.data().get("auth_passwords_registered", -1)) == 3,
				str(_server2.data().get("auth_passwords_registered", -1)))
			_c1 = WebSocketMultiplayerPeer.new()
			_check("client 1 tao ket noi tren server moi",
				_c1.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
			_wait_until_ms = now + 800
			_step = 1
		1:
			if _c1.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				return
			# Entry cu: password SAI thi auth-sai + KHONG nang cap.
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-cu",
				"name": "Cu", "password": "sai-sai-sai"})
			_wait_until_ms = now + 800
			_step = 2
		2:
			if now < _wait_until_ms:
				return
			var e := _find(_inbox1, "error")
			_check("entry cu + password sai thi auth-sai",
				String(e.get("reason", "")) == "auth-sai", str(e))
			# Password DUNG thi vao + nang cap len salted.
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-cu",
				"name": "Cu", "password": "legacy-123"})
			_wait_until_ms = now + 800
			_step = 3
		3:
			if now < _wait_until_ms:
				return
			var w := _find(_inbox1, "welcome")
			_token_cu = String(w.get("auth_token", ""))
			_check("entry cu + password dung thi xoay token moi",
				PxbServer._valid_auth_token(_token_cu) and _token_cu != _token_cu_old,
				_token_cu)
			# Kiem file: player-cu nay luu dang salted.
			var sv2: Dictionary = _server2.save_state()
			_check("save_state sau nang cap ok", bool(sv2.get("ok", false)), str(sv2))
			var text := FileAccess.get_file_as_string(STATE_PATH)
			var parsed: Variant = JSON.parse_string(text)
			if parsed is Dictionary:
				var auth_pw: Dictionary = (parsed as Dictionary).get("auth_passwords", {})
				var ecu: Variant = auth_pw.get("player-cu", {})
				_check("sau nang cap: player-cu luu dang salted",
					ecu is Dictionary and PxbServer._valid_password_entry(ecu as Dictionary),
					str(ecu))
				if ecu is Dictionary:
					_salt_cu = String((ecu as Dictionary).get("salt", ""))
					_check("sau nang cap: hash khop salt moi + password cu",
						String((ecu as Dictionary).get("hash", "")) == PxbServer._salted_password_hash(_salt_cu, "player-cu", "legacy-123"))
				_check("sau nang cap: khong con entry String cu",
					not (auth_pw.get("player-cu", {}) is String))
			_c1.close()
			_wait_until_ms = now + 800
			_step = 0
			_phase = 3
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase3(now: int) -> void:
	match _step:
		0:
			if now < _wait_until_ms:
				return
			# Sau nang cap: token cu chet, password sai khong vao,
			# password dung xoay token moi (salt giu nguyen).
			_c1 = WebSocketMultiplayerPeer.new()
			_check("client 1 tao ket noi lai",
				_c1.create_client("ws://127.0.0.1:%d" % TEST_PORT) == OK)
			_wait_until_ms = now + 800
			_step = 1
		1:
			if _c1.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				return
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-cu",
				"name": "Cu", "auth_token": _token_cu_old})
			_wait_until_ms = now + 800
			_step = 2
		2:
			if now < _wait_until_ms:
				return
			var e := _find(_inbox1, "error")
			_check("sau nang cap: token cu chet",
				String(e.get("reason", "")) == "auth-sai", str(e))
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-cu",
				"name": "Cu", "password": "sai-sai-sai"})
			_wait_until_ms = now + 800
			_step = 3
		3:
			if now < _wait_until_ms:
				return
			var e2 := _find(_inbox1, "error")
			_check("sau nang cap: password sai thi auth-sai",
				String(e2.get("reason", "")) == "auth-sai", str(e2))
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-cu",
				"name": "Cu", "password": "legacy-123"})
			_wait_until_ms = now + 800
			_step = 4
		4:
			if now < _wait_until_ms:
				return
			var w := _find(_inbox1, "welcome")
			_token_cu2 = String(w.get("auth_token", ""))
			_check("sau nang cap: password dung xoay token moi",
				PxbServer._valid_auth_token(_token_cu2) and _token_cu2 != _token_cu,
				_token_cu2)
			# Salt giu nguyen qua lan xoay token (chi doi khi
			# dat lai mat khau) — kiem lai tren file.
			var sv3: Dictionary = _server2.save_state()
			_check("save_state lan 2 ok", bool(sv3.get("ok", false)), str(sv3))
			var text := FileAccess.get_file_as_string(STATE_PATH)
			var parsed: Variant = JSON.parse_string(text)
			if parsed is Dictionary:
				var auth_pw: Dictionary = (parsed as Dictionary).get("auth_passwords", {})
				var ecu: Variant = auth_pw.get("player-cu", {})
				_check("salt giu nguyen qua lan xoay token sau",
					ecu is Dictionary \
					and String((ecu as Dictionary).get("salt", "")) == _salt_cu,
					str(ecu))
			_server2.stop_server()
			_server3 = PxbServer.new()
			_server3.state_file_path = STATE_PATH
			root.add_child(_server3)
			var r3: Dictionary = _server3.start_server(TEST_PORT)
			_check("server thu 3 mo lai cong sau restart", bool(r3.get("ok", false)), str(r3))
			_wait_until_ms = now + 800
			_step = 0
			_phase = 4
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase4(now: int) -> void:
	match _step:
		0:
			if now < _wait_until_ms:
				return
			_check("restart lan 2: van giu 3 mat khau salted/cu",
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
			# Sau restart: mat khau salted van dung duoc.
			_inbox1 = []
			_send(_c1, {"type": "hello", "protocol": 1, "player_id": "player-s1",
				"name": "Mot", "password": "mat-khau-chung"})
			_wait_until_ms = now + 800
			_step = 2
		2:
			if now < _wait_until_ms:
				return
			var w := _find(_inbox1, "welcome")
			_check("sau restart lan 2: password salted van xoay token duoc",
				PxbServer._valid_auth_token(String(w.get("auth_token", ""))),
				str(w.get("auth_token", "")))
			_check("server van chay", bool(_server3.data().get("running", false)))
			_finish()


func _finish() -> void:
	if _finished:
		return
	_finished = true
	print("G4 R112 SALT TEST: %d/%d PASS" % [_pass, _pass + _fail])
	if _server != null:
		_server.stop_server()
	if _server2 != null:
		_server2.stop_server()
	if _server3 != null:
		_server3.stop_server()
	if FileAccess.file_exists(STATE_PATH):
		DirAccess.remove_absolute(STATE_PATH)
	if FileAccess.file_exists(INIT_STATE_PATH):
		DirAccess.remove_absolute(INIT_STATE_PATH)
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
