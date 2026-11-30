extends SceneTree
## G4 R90 CHAT DEDUPE TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r90_chat_dedupe_test.gd
## Kiem tra sua nhan doi lich su chat khi noi lai (vong 90, G4
## §112.3 muc 4 — phat hien V90 pha 1 tren trinh duyet that: sau
## restart server + noi lai, tab Tin nhan hien "v90 xin chao" 2
## lan trong khi chat_log server chi co 1 muc). Nguyen nhan:
## client van giu ws_chat_log cu khi chi ngat roi noi lai (khong
## mo lai game), server gui lai chat_history chua chinh cac tin
## da nhan truc tiep, handler cu append mu. Sua: PxbOnline bo
## qua tin lich su da co trong log (khop player_id + name +
## text + at_ms), ke ca trung nhau trong cung 1 goi lich su.
## Dung server Godot that qua loopback + scene Main that + 1
## client doi tac that. In "G4 R90 CHAT DEDUPE TEST: n/n PASS".

const TEST_PORT := 18790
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
var _wait_frame := 0 # frame phai dat toi truoc khi ket luan 1 phase cho tin ve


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
	print("G4 R90 CHAT DEDUPE TEST: %d/%d PASS" % [_pass, _pass + _fail])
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
	_check("server mo cong 18790", bool(r.get("ok", false)), str(r))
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


func _phase0(now: int) -> void:
	if _frame < 3:
		return
	var ra: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT,
		"player-main", "Mình", "mat-khau-test")
	_check("Main noi WS cong 18790", bool(ra.get("ok", false)), str(ra))
	var rb: Dictionary = _cb.connect_ws("ws://127.0.0.1:%d" % TEST_PORT,
		"player-b", "Bình", "mat-khau-test")
	_check("doi tac B noi WS cong 18790", bool(rb.get("ok", false)), str(rb))
	_phase = 1
	_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase1(now: int) -> void:
	if not _main.online.is_ws_connected() or not _cb.is_ws_connected():
		return
	if not _has_player(_main.online.ws_players, "player-b"):
		return
	match _step:
		0:
			var r1: Dictionary = _cb.send_ws_chat("Tin mot dedupe")
			_check("B gui chat 1", bool(r1.get("ok", false)), str(r1))
			var r2: Dictionary = _cb.send_ws_chat("Tin hai dedupe")
			_check("B gui chat 2", bool(r2.get("ok", false)), str(r2))
			_step = 1
		1:
			if _main.online.ws_chat_log.size() != 2:
				return
			_check("Main nhan du 2 tin chat truc tiep",
				_log_texts() == ["Tin mot dedupe", "Tin hai dedupe"],
				str(_log_texts()))
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase2(now: int) -> void:
	# HOI QUY BUG V90: ngat + noi lai MA KHONG xoa log (nhu
	# nguoi choi that sau restart server) — server gui lai
	# chat_history 2 tin cu, log phai VAN 2, khong nhan doi.
	match _step:
		0:
			_check("truoc khi ngat: log co 2 tin",
				_main.online.ws_chat_log.size() == 2,
				str(_main.online.ws_chat_log.size()))
			_main.online.disconnect_ws()
			_step = 1
		1:
			if _main.online.is_ws_connected():
				return
			var ra: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT,
				"player-main", "Mình", "mat-khau-test")
			_check("Main noi lai WS (giu nguyen log)", bool(ra.get("ok", false)), str(ra))
			# Cho welcome + chat_history ve xong moi ket luan:
			# doi 90 frame (~1,5s) ke tu luc bam noi lai.
			_wait_frame = _frame + 90
			_step = 2
		2:
			if _frame < _wait_frame:
				return
			_check("noi lai giu log: lich su khong nhan doi (van 2 tin)",
				_log_texts() == ["Tin mot dedupe", "Tin hai dedupe"],
				str(_log_texts()))
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase3(now: int) -> void:
	match _step:
		0:
			# Tin moi that sau khi noi lai van them binh thuong.
			var r3: Dictionary = _cb.send_ws_chat("Tin ba sau noi lai")
			_check("B gui chat 3 sau khi Main noi lai", bool(r3.get("ok", false)), str(r3))
			_step = 1
		1:
			if _main.online.ws_chat_log.size() != 3:
				return
			_check("tin moi them dung 1 lan, thu tu giu nguyen",
				_log_texts() == ["Tin mot dedupe", "Tin hai dedupe", "Tin ba sau noi lai"],
				str(_log_texts()))
			# Goi lich su gia lap truc tiep: 2 ban sao cua tin 1
			# trong cung 1 goi + 1 tin moi that -> chi tin moi
			# duoc them, log len 4, khong co ban sao nao.
			var m1: Dictionary = _main.online.ws_chat_log[0]
			_main.online._handle_ws_message({
				"type": "chat_history",
				"messages": [
					m1.duplicate(),
					m1.duplicate(),
					{"player_id": "player-b", "name": "Bình",
						"text": "Tin bon tu lich su", "at_ms": 999999001},
				]})
			_check("goi lich su co ban sao: chi them tin moi, khong nhan doi",
				_log_texts() == ["Tin mot dedupe", "Tin hai dedupe",
					"Tin ba sau noi lai", "Tin bon tu lich su"],
				str(_log_texts()))
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


func _phase4(now: int) -> void:
	# UI: tab Tin nhan hien moi tin dung 1 lan.
	_main._open_phone()
	_main._on_phone_tab_pressed("danh-ba-tin-nhan")
	var content: String = _main._phone_content.text
	_check("tab Tin nhan hien tin 1 dung 1 lan",
		content.count("Tin mot dedupe") == 1, content.left(400))
	_check("tab Tin nhan hien tin 3 dung 1 lan",
		content.count("Tin ba sau noi lai") == 1, content.left(400))
	_check("tab Tin nhan hien tin 4 dung 1 lan",
		content.count("Tin bon tu lich su") == 1, content.left(400))
	_main._close_phone()
	_finish()
