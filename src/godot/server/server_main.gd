extends SceneTree
## Phố Xô Bồ — chạy PXB dedicated server headless:
##   godot --headless --path src/godot -s res://server/server_main.gd -- --port 8765
## Mặc định cổng 8765 khi không truyền --port. Server chạy cho tới
## khi bị kill hoặc hết --quit-after N (cờ của engine, để test).
## --state-file <duong-dan> (tuy chon, vong 82): file JSON luu
## ngay + ledger + holds; mac dinh user://pxb_server_state.json.
## --tls-cert <crt> --tls-key <key> (tuy chon, vong 116): bat TLS,
## server nghe wss:// thay cho ws:// — can cho client web tren
## Pages (trinh duyet chan ws:// tu trang https). Chung chi that
## lay tu Let's Encrypt tren VPS; tu ky chi de test local.
## Log 1 dòng khi có người vào/ra/chat để quan sát bằng mắt thường.

var _server: PxbServer = null


func _init() -> void:
	var port := PxbServer.DEFAULT_PORT
	var state_file := ""
	var tls_cert := ""
	var tls_key := ""
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if args[i] == "--port" and i + 1 < args.size():
			port = int(args[i + 1])
			i += 2
		elif args[i] == "--state-file" and i + 1 < args.size():
			state_file = args[i + 1]
			i += 2
		elif args[i] == "--tls-cert" and i + 1 < args.size():
			tls_cert = args[i + 1]
			i += 2
		elif args[i] == "--tls-key" and i + 1 < args.size():
			tls_key = args[i + 1]
			i += 2
		else:
			i += 1
	_server = PxbServer.new()
	# Vong 82: server that LUON bat persistence (mac dinh
	# user://pxb_server_state.json hoac --state-file) — restart
	# thi nap lai ngay/ledger/holds. Test khong dat thi khong bat.
	_server.state_file_path = state_file if not state_file.is_empty() else PxbServer.STATE_FILE_DEFAULT
	root.add_child(_server)
	_server.peer_joined.connect(_on_peer_joined)
	_server.peer_left.connect(_on_peer_left)
	_server.chat_received.connect(_on_chat_received)
	var res: Dictionary = _server.start_server(port, tls_cert, tls_key)
	if not bool(res.get("ok", false)):
		printerr("PXB SERVER: khong khoi dong duoc: ", res)
		quit(1)
		return
	var scheme := "wss" if bool(res.get("tls", false)) else "ws"
	print("PXB SERVER: listening %s://0.0.0.0:%d protocol=%d state=%s" % [scheme, port, PxbServer.PROTOCOL_VERSION, _server.state_file()])


func _on_peer_joined(peer_id: int, player_id: String) -> void:
	print("PXB SERVER: + peer %d (%s), dang online: %d" % [peer_id, player_id, _server.player_count()])


func _on_peer_left(peer_id: int, player_id: String) -> void:
	print("PXB SERVER: - peer %d (%s), dang online: %d" % [peer_id, player_id, _server.player_count()])


func _on_chat_received(msg: Dictionary) -> void:
	print("PXB SERVER: chat [%s] %s" % [String(msg.get("name", "?")), String(msg.get("text", ""))])
