extends SceneTree
## G4 ONLINE TLS (wss://) selftest — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r116_server_tls_test.gd
## Kiem tra (vong 116): PxbServer nghe wss:// khi truyen cert + key
## (TLSOptions.server), tu choi khi thieu 1 file / file khong doc
## duoc; PxbOnline noi wss:// bang chung chi tu ky khi
## tls_unsafe=true, mac dinh (xac minh CA) thi khong noi duoc chung
## chi tu ky; client ws:// thuong khong noi duoc cong wss://; server
## khong truyen TLS van nghe ws:// nhu cu; chat A -> B qua wss://
## van relay dung. Chung chi tu ky tao bang openssl vao /tmp (chi
## de test, khong commit vao repo). In "G4 R116 SERVER TLS TEST: n/n PASS".

const TLS_PORT := 18769
const PLAIN_PORT := 18770
const CERT_DIR := "/tmp/pxb_r116_tls"
const CERT_PATH := "/tmp/pxb_r116_tls/cert.pem"
const KEY_PATH := "/tmp/pxb_r116_tls/key.pem"
const PHASE_TIMEOUT_MS := 10000
const GLOBAL_TIMEOUT_MS := 60000

var _pass := 0
var _fail := 0
var _server: PxbServer = null
var _plain_server: PxbServer = null
var _ca: PxbOnline = null
var _cb: PxbOnline = null
var _cc: PxbOnline = null
var _ce: PxbOnline = null
var _cd: PxbOnline = null
var _phase := 0
var _step := 0
var _phase_deadline_ms := 0
var _wait_until_ms := 0
var _mark_log_b := 0
var _started_ms := 0
var _finished := false


func _check(test_name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", test_name)
	else:
		_fail += 1
		print("  FAIL ", test_name, " ", detail)


func _make_cert() -> bool:
	DirAccess.make_dir_recursive_absolute(CERT_DIR)
	var out: Array = []
	var rc: int = OS.execute("openssl", ["req", "-x509", "-newkey", "rsa:2048",
		"-keyout", KEY_PATH, "-out", CERT_PATH, "-days", "1", "-nodes",
		"-subj", "/CN=localhost"], out, true, true)
	return rc == 0 and FileAccess.file_exists(CERT_PATH) and FileAccess.file_exists(KEY_PATH)


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	_check("tao chung chi tu ky bang openssl", _make_cert())
	_server = PxbServer.new()
	root.add_child(_server)
	var r_half: Dictionary = _server.start_server(TLS_PORT, CERT_PATH, "")
	_check("chi truyen cert (thieu key) thi loi tls-thieu-file",
		not bool(r_half.get("ok", false)) and String(r_half.get("reason", "")) == "tls-thieu-file", str(r_half))
	var r_bad: Dictionary = _server.start_server(TLS_PORT, "/tmp/pxb_r116_tls/khong-co.pem", KEY_PATH)
	_check("cert khong ton tai thi loi tls-cert-loi",
		not bool(r_bad.get("ok", false)) and String(r_bad.get("reason", "")) == "tls-cert-loi", str(r_bad))
	var r: Dictionary = _server.start_server(TLS_PORT, CERT_PATH, KEY_PATH)
	_check("server TLS mo cong 18769", bool(r.get("ok", false)), str(r))
	_check("start_server tra tls=true", bool(r.get("tls", false)), str(r))
	_check("server ghi nho tls_enabled", _server.tls_enabled)
	_ca = PxbOnline.new()
	root.add_child(_ca)
	_cb = PxbOnline.new()
	root.add_child(_cb)
	var ra: Dictionary = _ca.connect_ws("wss://127.0.0.1:%d" % TLS_PORT, "player-tls-a", "An", "mat-khau-test", true)
	_check("client A connect_ws wss:// tls_unsafe tao socket", bool(ra.get("ok", false)), str(ra))
	var rb: Dictionary = _cb.connect_ws("wss://127.0.0.1:%d" % TLS_PORT, "player-tls-b", "Bình", "mat-khau-test", true)
	_check("client B connect_ws wss:// tls_unsafe tao socket", bool(rb.get("ok", false)), str(rb))
	_cc = PxbOnline.new()
	root.add_child(_cc)
	var rc: Dictionary = _cc.connect_ws("ws://127.0.0.1:%d" % TLS_PORT, "player-tls-c", "Chi", "mat-khau-test")
	_check("client C connect_ws ws:// toi cong wss:// van tao socket", bool(rc.get("ok", false)), str(rc))
	_ce = PxbOnline.new()
	root.add_child(_ce)
	var re: Dictionary = _ce.connect_ws("wss://127.0.0.1:%d" % TLS_PORT, "player-tls-e", "Em", "mat-khau-test")
	_check("client E connect_ws wss:// mac dinh (xac minh CA) tao socket", bool(re.get("ok", false)), str(re))
	_check("luc dau A chua ws_connected", not _ca.is_ws_connected())
	_check("gui chat khi chua noi thi loi", String(_ca.send_ws_chat("alo").get("reason", "")) == "chua-ket-noi-ws")
	_phase = 0
	_phase_deadline_ms = _started_ms + PHASE_TIMEOUT_MS


func _process(_delta: float) -> bool:
	if _finished:
		return true
	_server.poll()
	if _plain_server != null:
		_plain_server.poll()
	_ca.poll_ws()
	_cb.poll_ws()
	_cc.poll_ws()
	_ce.poll_ws()
	if _cd != null:
		_cd.poll_ws()
	var now := Time.get_ticks_msec()
	if now > _started_ms + GLOBAL_TIMEOUT_MS:
		_check("global timeout 60s (khong treo)", false,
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
	return false


func _phase0(now: int) -> void:
	if _ca.is_ws_connected() and _cb.is_ws_connected():
		_check("A ws_connected qua wss://", true)
		_check("B ws_connected qua wss://", true)
		_check("A thay 2 nguoi online", _ca.ws_players.size() == 2)
		_check("server dem 2 nguoi choi", _server.player_count() == 2)
		_check("C ws:// toi cong wss:// khong ket noi", not _cc.is_ws_connected())
		_check("E wss:// xac minh CA tu choi cert tu ky", not _ce.is_ws_connected())
		_mark_log_b = _cb.ws_chat_log.size()
		var res: Dictionary = _ca.send_ws_chat("HELLO-TLS-116")
		_check("A gui chat qua wss:// ok", bool(res.get("ok", false)), str(res))
		_phase = 1
		_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	var chat_b := _find_chat(_cb.ws_chat_log, "HELLO-TLS-116")
	var chat_a := _find_chat(_ca.ws_chat_log, "HELLO-TLS-116")
	if chat_b.is_empty() or chat_a.is_empty():
		return
	_check("B nhan chat cua A qua wss://", true)
	_check("chat B ghi dung player_id", String(chat_b.get("player_id", "")) == "player-tls-a")
	_check("chat B ghi dung ten", String(chat_b.get("name", "")) == "An")
	_check("A nhan echo chat cua minh", true)
	_check("log B tang 1 tin", _cb.ws_chat_log.size() == _mark_log_b + 1)
	# Server khong truyen TLS van nghe ws:// nhu cu (hoi quy).
	_plain_server = PxbServer.new()
	root.add_child(_plain_server)
	var rp: Dictionary = _plain_server.start_server(PLAIN_PORT)
	_check("server thuong mo cong 18770", bool(rp.get("ok", false)), str(rp))
	_check("server thuong tra tls=false", not bool(rp.get("tls", false)), str(rp))
	_check("server thuong tls_enabled=false", not _plain_server.tls_enabled)
	_cd = PxbOnline.new()
	root.add_child(_cd)
	var rd: Dictionary = _cd.connect_ws("ws://127.0.0.1:%d" % PLAIN_PORT, "player-plain-d", "Dung", "mat-khau-test")
	_check("client D connect_ws ws:// thuong tao socket", bool(rd.get("ok", false)), str(rd))
	_phase = 2
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	if not _cd.is_ws_connected():
		return
	_check("D ws_connected qua ws:// thuong", true)
	_check("server thuong dem 1 nguoi choi", _plain_server.player_count() == 1)
	_check("server TLS van dem 2 nguoi", _server.player_count() == 2)
	_wait_until_ms = now + 500
	_step = 0
	_phase = 3
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase3(now: int) -> void:
	if now < _wait_until_ms:
		return
	match _step:
		0:
			_server.stop_server()
			_check("stop_server tat tls_enabled", not _server.tls_enabled)
			_step = 1
			_wait_until_ms = now + 800
		1:
			_check("A mat ket noi sau khi server TLS dung", not _ca.is_ws_connected())
			_check("B mat ket noi sau khi server TLS dung", not _cb.is_ws_connected())
			_check("D van noi server thuong", _cd.is_ws_connected())
			_finish()


func _finish() -> void:
	if _finished:
		return
	_finished = true
	print("G4 R116 SERVER TLS TEST: %d/%d PASS" % [_pass, _pass + _fail])
	if _plain_server != null:
		_plain_server.stop_server()
	_server.stop_server()
	quit(0 if _fail == 0 else 1)


func _find_chat(log: Array, text: String) -> Dictionary:
	for m in log:
		if m is Dictionary and String(m.get("text", "")) == text:
			return m
	return {}
