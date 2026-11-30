extends SceneTree
## Vong 110 — test E2E duong chay that cua server qua launcher run_server.sh:
##   bash tools/godot/run_server.sh --port 18766 --data-dir /tmp/pxb_r110_data --daemon
##   godot --headless --path src/godot -s res://tests/g4_r110_server_launcher_test.gd -- --port 18766
##   bash tools/godot/run_server.sh --port 18766 --data-dir /tmp/pxb_r110_data --stop
## Kiem: hello kem password (V111) -> welcome + server cap auth_token 32 hex;
## players chua id minh; chat echo dung noi dung + dung id; day_sync tra
## server_day >= 1; bye + ngat sach. Timeout chung 25s -> FAIL + quit(1).
## Test nay KHONG tu mo server — harness (run_regression.sh hoac tay) phai
## khoi server truoc bang launcher, giong g4_online_server_probe.

var _client: WebSocketMultiplayerPeer = null
var _port := 18766
var _player_id := "r110-launcher"
var _pname := "R110"
var _phase := 0
var _step := 0
var _wait_until_ms := 0
var _deadline_ms := 0
var _started_ms := 0
var _finished := false
var _pass := 0
var _fail := 0
var _welcome := {}
var _chat_text := "r110-xin-chao"


func _check(p_name: String, p_cond: bool, p_detail: String = "") -> void:
	if p_cond:
		_pass += 1
	else:
		_fail += 1
		print("R110 FAIL: %s %s" % [p_name, p_detail])


func _is_hex32(s: String) -> bool:
	if s.length() != 32:
		return false
	for c in s:
		if not ((c >= "0" and c <= "9") or (c >= "a" and c <= "f")):
			return false
	return true


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--port":
				if i + 1 < args.size():
					_port = int(args[i + 1])
					i += 2
				else:
					i += 1
			"--player-id":
				if i + 1 < args.size():
					_player_id = args[i + 1]
					i += 2
				else:
					i += 1
			"--name":
				if i + 1 < args.size():
					_pname = args[i + 1]
					i += 2
				else:
					i += 1
			_:
				i += 1
	_client = WebSocketMultiplayerPeer.new()
	var err: Error = _client.create_client("ws://127.0.0.1:%d" % _port)
	if err != OK:
		_check("tao client websocket", false, str(err))
		_finish()
		return
	_deadline_ms = _started_ms + 25000


func _process(_delta: float) -> bool:
	if _finished:
		return true
	_client.poll()
	var now := Time.get_ticks_msec()
	if now > _deadline_ms:
		_check("hoan thanh truoc deadline 25s", false, "phase=%d step=%d" % [_phase, _step])
		_finish()
		return true
	match _phase:
		0:
			# Doi ket noi roi gui hello KEM password (V111: id moi bat
			# buoc co password — server cap token trong welcome).
			if _client.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
				_client.put_packet(JSON.stringify({"type": "hello", "protocol": 1,
					"player_id": _player_id, "name": _pname,
					"password": "r110-mat-khau"}).to_utf8_buffer())
				_wait_until_ms = now + 5000
				_phase = 1
		1:
			var msg := _take("welcome")
			if not msg.is_empty():
				_welcome = msg
				_check("welcome co protocol 1", int(msg.get("protocol", 0)) == 1, str(msg))
				_check("welcome cap auth_token 32 hex", _is_hex32(String(msg.get("auth_token", ""))), str(msg))
				var players: Array = msg.get("players", [])
				var found := false
				for p in players:
					if p is Dictionary and String(p.get("player_id", "")) == _player_id:
						found = true
				_check("welcome players chua id minh", found, str(players))
				_client.put_packet(JSON.stringify({"type": "chat",
					"text": _chat_text}).to_utf8_buffer())
				_wait_until_ms = now + 5000
				_phase = 2
			elif now > _wait_until_ms:
				_check("nhan welcome trong 5s", false, "khong thay welcome")
				_finish()
				return true
		2:
			var chat := _take("chat")
			if not chat.is_empty():
				_check("chat echo dung noi dung", String(chat.get("text", "")) == _chat_text, str(chat))
				_check("chat echo dung player_id", String(chat.get("player_id", "")) == _player_id, str(chat))
				_client.put_packet(JSON.stringify({"type": "day_sync"}).to_utf8_buffer())
				_wait_until_ms = now + 5000
				_phase = 3
			elif now > _wait_until_ms:
				_check("nhan chat echo trong 5s", false, "khong thay chat")
				_finish()
				return true
		3:
			var ack := _take("day_sync_ack")
			if not ack.is_empty():
				_check("day_sync_ack co server_day >= 1", int(ack.get("server_day", 0)) >= 1, str(ack))
				_client.put_packet(JSON.stringify({"type": "bye"}).to_utf8_buffer())
				_client.close()
				_finish()
				return true
			elif now > _wait_until_ms:
				_check("nhan day_sync_ack trong 5s", false, "khong thay ack")
				_finish()
				return true
	# _process tra true = thoat main loop: chi tra true khi _finish() da goi.
	return false


func _take(p_type: String) -> Dictionary:
	while _client.get_available_packet_count() > 0:
		var raw: PackedByteArray = _client.get_packet()
		var v: Variant = JSON.parse_string(raw.get_string_from_utf8())
		if v is Dictionary and String(v.get("type", "")) == p_type:
			return v
	return {}


func _finish() -> void:
	if _finished:
		return
	_finished = true
	print("G4 R110 LAUNCHER TEST: %d/%d PASS" % [_pass, _pass + _fail])
	if _fail == 0:
		print("R110 OK")
	quit(0 if _fail == 0 else 1)
