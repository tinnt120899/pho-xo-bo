extends SceneTree
## G4 R78 OWNED LEDGER TEST — chay headless, khong can trinh duyet:
##   godot --headless --path src/godot -s res://tests/g4_r78_owned_ledger_test.gd
## Kiem tra vong 78 (G4 §99.5 muc 3 — dua owned vao ledger):
## server giu owned {item_id: count} trong entry ledger, hop nhat
## theo max(server, client) khi sync + cong mon khi shop_buy ok,
## tra owned trong ledger_sync_ack / shop_buy_ack; client gui
## owned kem ledger_sync + ap ack.owned lam chuan cho
## economy.owned (Main._apply_server_owned); server cu khong gui
## owned thi client giu owned local. Socket that, server
## PxbServer that qua loopback cong 18778, client A tho + client
## C tho (chua dong bo) + client D tho (may moi, cung player_id)
## + scene Main that. In "G4 R78 OWNED LEDGER TEST: n/n PASS".

const TEST_PORT := 18778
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
var _ca: PxbOnline = null
var _cd: PxbOnline = null
var _inv_a: PxbInventory = null
var _eco_a: PxbEconomy = null
var _inv_d: PxbInventory = null
var _eco_d: PxbEconomy = null
var _sync_acks_a := 0
var _last_a_sync_ack := {}
var _sync_acks_d := 0
var _last_d_sync_ack := {}
var _sync_acks_main := 0
var _last_main_sync_ack := {}
var _shop_acks_main := 0
var _last_main_shop_ack := {}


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
	print("G4 R78 OWNED LEDGER TEST: %d/%d PASS" % [_pass, _pass + _fail])
	quit(0 if _fail == 0 else 1)


func _on_ca_sync_ack(ack: Dictionary) -> void:
	_sync_acks_a += 1
	_last_a_sync_ack = ack


func _on_cd_sync_ack(ack: Dictionary) -> void:
	_sync_acks_d += 1
	_last_d_sync_ack = ack


func _on_main_sync_ack(ack: Dictionary) -> void:
	_sync_acks_main += 1
	_last_main_sync_ack = ack


func _on_main_shop_ack(ack: Dictionary) -> void:
	_shop_acks_main += 1
	_last_main_shop_ack = ack


func _send_raw(c: PxbOnline, payload: Dictionary) -> bool:
	if c.ws_peer == null:
		return false
	return c.ws_peer.put_packet(JSON.stringify(payload).to_utf8_buffer()) == OK


func _ledger_of(player_id: String) -> Dictionary:
	var e: Variant = _server.ledger.get(player_id, {})
	if e is Dictionary:
		return e
	return {}


func _ledger_money(player_id: String) -> int:
	return int((_ledger_of(player_id)).get("money", -1))


func _ledger_owned(player_id: String) -> Dictionary:
	var o: Variant = (_ledger_of(player_id)).get("owned", null)
	if o is Dictionary:
		return o
	return {}


func _init() -> void:
	_started_ms = Time.get_ticks_msec()
	# Unit thuan (khong can mang): snapshot owned + lam sach ack.
	var eco_u := PxbEconomy.new()
	eco_u.owned.append("ao-dai")
	eco_u.owned.append("ao-dai")
	eco_u.owned.append("xe-sang")
	var snap := PxbOnline._owned_snapshot_from(eco_u)
	_check("snapshot owned dem trung: ao-dai x2 + xe-sang x1",
		int(snap.get("ao-dai", -1)) == 2 and int(snap.get("xe-sang", -1)) == 1
		and snap.size() == 2, str(snap))
	eco_u.free()
	var clean_o := PxbOnline._clean_owned_dict({
		"ao-dai": 2, "khong-co-mon": 5, "xe-sang": -1, "": 1,
		"phong-tro": 100, "chung-cu-mini": 3})
	_check("clean owned: giu mon catalog hop le, bo mon la/am/>99/rong",
		int(clean_o.get("ao-dai", -1)) == 2 and int(clean_o.get("chung-cu-mini", -1)) == 3
		and not clean_o.has("khong-co-mon") and not clean_o.has("xe-sang")
		and not clean_o.has("") and not clean_o.has("phong-tro"), str(clean_o))
	_check("clean owned: khong phai dict -> {}",
		PxbOnline._clean_owned_dict("ao-dai").is_empty())
	var ack_no_owned := PxbOnline._clean_ledger_sync_ack({"money": 1,
		"items": {}, "reserved": 0, "clamped_money": false,
		"clamped_items": {}, "stale": false})
	_check("clean sync ack: thieu owned -> owned_present=false",
		not bool(ack_no_owned.get("owned_present", true))
		and (ack_no_owned.get("owned", null) as Dictionary).is_empty())
	var ack_owned := PxbOnline._clean_ledger_sync_ack({"money": 1,
		"items": {}, "reserved": 0, "clamped_money": false,
		"clamped_items": {}, "stale": false,
		"owned": {"ao-dai": 2, "khong-co-mon": 1}})
	_check("clean sync ack: co owned -> present=true + loc mon la",
		bool(ack_owned.get("owned_present", false))
		and int((ack_owned.get("owned", {}) as Dictionary).get("ao-dai", -1)) == 2
		and not (ack_owned.get("owned", {}) as Dictionary).has("khong-co-mon"), str(ack_owned))
	_check("clean sync ack: owned khong phai dict -> bo goi",
		PxbOnline._clean_ledger_sync_ack({"money": 1, "items": {},
			"reserved": 0, "clamped_money": false, "clamped_items": {},
			"stale": false, "owned": "ao-dai"}).is_empty())
	var sack_no_owned := PxbOnline._clean_shop_buy_ack({"req_id": 7,
		"ok": true, "item_id": "ao-dai", "price_paid": 2000000,
		"fame_gained": 0, "money": 3000000, "reserved": 0, "reason": ""})
	_check("clean shop ack: thieu owned -> owned_present=false",
		not bool(sack_no_owned.get("owned_present", true)))
	var sack_owned := PxbOnline._clean_shop_buy_ack({"req_id": 7,
		"ok": true, "item_id": "ao-dai", "price_paid": 2000000,
		"fame_gained": 0, "money": 3000000, "reserved": 0, "reason": "",
		"owned": {"ao-dai": 1, "chung-cu-mini": 1}})
	_check("clean shop ack: co owned -> present=true + du 2 mon",
		bool(sack_owned.get("owned_present", false))
		and (sack_owned.get("owned", {}) as Dictionary).size() == 2, str(sack_owned))
	_check("clean shop ack: owned khong phai dict -> bo goi",
		PxbOnline._clean_shop_buy_ack({"req_id": 7, "ok": true,
			"item_id": "ao-dai", "price_paid": 2000000, "fame_gained": 0,
			"money": 3000000, "reserved": 0, "reason": "",
			"owned": 5}).is_empty())
	_server = PxbServer.new()
	root.add_child(_server)
	var r: Dictionary = _server.start_server(TEST_PORT)
	_check("server mo cong 18778", bool(r.get("ok", false)), str(r))
	var ps: PackedScene = load("res://Main.tscn")
	_main = ps.instantiate()
	root.add_child(_main)
	_ca = PxbOnline.new()
	root.add_child(_ca)
	_cd = PxbOnline.new()
	root.add_child(_cd)
	_inv_a = PxbInventory.new()
	_eco_a = PxbEconomy.new()
	_ca.trade_inventory = _inv_a
	_ca.trade_economy = _eco_a
	_inv_d = PxbInventory.new()
	_eco_d = PxbEconomy.new()
	_cd.trade_inventory = _inv_d
	_cd.trade_economy = _eco_d
	# Tat auto-sync o client A + Main de dieu khien thoi diem sync
	# tay (Main thi tat o _phase0 — _ready cua Main chua chay
	# trong _init nen _main.online con null).
	_ca.ws_ledger_auto_sync = false
	_cd.ws_ledger_auto_sync = false
	_ca.ws_ledger_sync_acked.connect(_on_ca_sync_ack)
	_cd.ws_ledger_sync_acked.connect(_on_cd_sync_ack)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _finished:
		return
	_frame += 1
	_server.poll()
	_ca.poll_ws()
	_cd.poll_ws()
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
		6:
			_phase6(now)


func _phase0(now: int) -> void:
	if _frame < 3:
		return
	match _step:
		0:
			# _ready cua Main da chay (frame >= 3): tat auto-sync
			# cua Main + noi dem ack + seed owned offline TRUOC
			# khi noi WS (mo phong mua local offline).
			_main.online.ws_ledger_auto_sync = false
			_main.online.ws_ledger_sync_acked.connect(_on_main_sync_ack)
			_main.online.ws_shop_buy_acked.connect(_on_main_shop_ack)
			_check("seed tui A: com-tam x3", _inv_a.add("com-tam", 3))
			_eco_a.money = 5000000
			_main.jobs.gold = 1000000000
			_main.economy.money = 1000000000
			_main.economy.owned.append("ao-dai")
			_check("Main owned offline: ao-dai x1 truoc khi noi",
				_main.economy.owned_count("ao-dai") == 1)
			var ra: Dictionary = _ca.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-a", "An", "mat-khau-test")
			_check("client A noi WS cong 18778", bool(ra.get("ok", false)), str(ra))
			var rm: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-main", "Mình", "mat-khau-test")
			_check("Main noi WS cong 18778", bool(rm.get("ok", false)), str(rm))
			_step = 1
		1:
			if not (_ca.is_ws_connected() and _main.online.is_ws_connected()):
				return
			if _server.ledger.size() < 2:
				return
			if _sync_acks_main < 1:
				return
			_check("2 client deu hello + welcome", _ca.ws_players.size() == 2 and _main.online.ws_players.size() == 2)
			_check("ledger A: 5 trieu + com-tam 3, owned trong",
				_ledger_money("player-a") == 5000000 and _ledger_owned("player-a").is_empty())
			_check("ledger Main: 1 ti + owned ao-dai x1 (hop nhat tu sync)",
				_ledger_money("player-main") == 1000000000
				and int(_ledger_owned("player-main").get("ao-dai", -1)) == 1, str(_ledger_owned("player-main")))
			_check("ack sync Main co owned_present + ao-dai x1",
				bool(_last_main_sync_ack.get("owned_present", false))
				and int((_last_main_sync_ack.get("owned", {}) as Dictionary).get("ao-dai", -1)) == 1, str(_last_main_sync_ack))
			_check("Main authoritative owned ao-dai x1",
				int(_main.online.ws_ledger_authoritative_owned.get("ao-dai", -1)) == 1)
			_check("Main baseline owned ao-dai x1",
				int(_main.online._ws_ledger_last_owned.get("ao-dai", -1)) == 1)
			_phase = 1
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (1) Mua qua server: chung-cu-mini 800 trieu — ack owned phai
# co ca ao-dai (cu) + chung-cu-mini (moi); ledger + Main ap theo.
func _phase1(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _main.buy_item("chung-cu-mini")
			_check("Main mua chung-cu-mini -> cho-may-chu", String(res.get("reason", "")) == "cho-may-chu", str(res))
			_step = 1
		1:
			if _shop_acks_main < 1:
				return
			var ack := _last_main_shop_ack
			_check("ack ok + price 800 trieu", bool(ack.get("ok", false)) and int(ack.get("price_paid", -1)) == 800000000, str(ack))
			_check("ack owned_present + du ao-dai + chung-cu-mini",
				bool(ack.get("owned_present", false))
				and int((ack.get("owned", {}) as Dictionary).get("ao-dai", -1)) == 1
				and int((ack.get("owned", {}) as Dictionary).get("chung-cu-mini", -1)) == 1, str(ack))
			_check("Main owned: ao-dai x1 + chung-cu-mini x1",
				_main.economy.owned_count("ao-dai") == 1 and _main.economy.owned_count("chung-cu-mini") == 1)
			_check("ledger Main owned khop ack",
				_ledger_owned("player-main") == (ack.get("owned", {}) as Dictionary), str(_ledger_owned("player-main")))
			_check("Main authoritative owned khop ack",
				_main.online.ws_ledger_authoritative_owned == (ack.get("owned", {}) as Dictionary))
			_phase = 2
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (2) Sync tho tu A voi owned ban: server loc mon la/am/>99,
# hop nhat max; ack tra owned sach ve cho A.
func _phase2(now: int) -> void:
	match _step:
		0:
			_check("gui tho sync A kem owned ban",
				_send_raw(_ca, {"type": "ledger_sync", "money": 5000000,
					"items": {"com-tam": 3}, "base_money": 5000000,
					"owned": {"ao-dai": 2, "khong-co-mon": 5, "xe-sang": -1,
						"": 1, "phong-tro": 100, "chung-cu-mini": 3}}))
			_step = 1
		1:
			if _sync_acks_a < 2:
				return
			var ack := _last_a_sync_ack
			_check("ack A owned sach: ao-dai x2 + chung-cu-mini x3, khong mon la",
				int((ack.get("owned", {}) as Dictionary).get("ao-dai", -1)) == 2
				and int((ack.get("owned", {}) as Dictionary).get("chung-cu-mini", -1)) == 3
				and not (ack.get("owned", {}) as Dictionary).has("khong-co-mon")
				and not (ack.get("owned", {}) as Dictionary).has("xe-sang")
				and not (ack.get("owned", {}) as Dictionary).has("phong-tro"), str(ack))
			_check("ledger A owned khop ack",
				_ledger_owned("player-a") == (ack.get("owned", {}) as Dictionary))
			_check("ledger Main owned khong bi sync cua A lam lech",
				int(_ledger_owned("player-main").get("ao-dai", -1)) == 1
				and int(_ledger_owned("player-main").get("chung-cu-mini", -1)) == 1)
			_phase = 3
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (3) Sync STALE van tra owned server + khong ghi de owned.
func _phase3(now: int) -> void:
	match _step:
		0:
			var entry: Dictionary = _server.ledger["player-main"]
			entry["money"] = int(entry.get("money", 0)) + 1000
			_server.ledger["player-main"] = entry
			_check("set ledger Main +1000d (mo phong quyet toan chen)",
				_ledger_money("player-main") == 200001000)
			var res: Dictionary = _main.online.send_ws_ledger_sync()
			_check("Main gui sync bang base cu -> gui ok", bool(res.get("ok", false)), str(res))
			_step = 1
		1:
			# Main da co 2 ack sync: #1 luc noi (phase 0) + #2
			# pre-sync truoc khi mua (phase 1) — ack stale nay
			# la #3.
			if _sync_acks_main < 3:
				return
			var ack := _last_main_sync_ack
			_check("ack stale=true + money server 200001000",
				bool(ack.get("stale", false)) and int(ack.get("money", -1)) == 200001000, str(ack))
			_check("ack stale van co owned day du",
				bool(ack.get("owned_present", false))
				and int((ack.get("owned", {}) as Dictionary).get("ao-dai", -1)) == 1
				and int((ack.get("owned", {}) as Dictionary).get("chung-cu-mini", -1)) == 1, str(ack))
			_check("ledger Main owned khong doi sau stale",
				int(_ledger_owned("player-main").get("ao-dai", -1)) == 1
				and int(_ledger_owned("player-main").get("chung-cu-mini", -1)) == 1)
			_check("Main owned van du 2 mon sau stale",
				_main.economy.owned_count("ao-dai") == 1 and _main.economy.owned_count("chung-cu-mini") == 1)
			_phase = 4
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (4) May moi (client D, cung player_id, owned trong): sync len
# thi server tra lai owned da nho — khong mat tai san khi doi may.
# Vong 109: 1 id chi online 1 socket, nen D chi vao duoc khi Main
# da ngat, va phai kem dung token cua Main (mo phong khoi phuc
# token tu save tren may moi); xong D ngat de Main noi lai bang
# chinh token do truoc khi sang phase 5.
func _phase4(now: int) -> void:
	match _step:
		0:
			_eco_d.money = _ledger_money("player-main")
			_check("D seed vi = tien ledger Main 200001000",
				_eco_d.money == 200001000)
			_main.online.disconnect_ws()
			_check("Main ngat de D (may moi) vao thay",
				not _main.online.is_ws_connected())
			_step = 1
		1:
			if _server.player_count() != 1:
				return
			# Chi con A online — Main da roi khoi presence.
			_cd.ws_auth_token = _main.online.ws_auth_token
			_check("D co token cua Main (khoi phuc tu save)",
				PxbOnline._valid_auth_token(_cd.ws_auth_token))
			var rd: Dictionary = _cd.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-main", "Mình-máy-mới", "mat-khau-test")
			_check("client D noi WS cong 18778 (cung player-main)", bool(rd.get("ok", false)), str(rd))
			_step = 2
		2:
			if not _cd.is_ws_connected():
				return
			if _sync_acks_d < 1:
				return
			var ack := _last_d_sync_ack
			_check("ack D co owned day du tu server",
				bool(ack.get("owned_present", false))
				and int((ack.get("owned", {}) as Dictionary).get("ao-dai", -1)) == 1
				and int((ack.get("owned", {}) as Dictionary).get("chung-cu-mini", -1)) == 1, str(ack))
			_check("D authoritative owned khop server",
				_cd.ws_ledger_authoritative_owned == (ack.get("owned", {}) as Dictionary))
			_check("ledger Main owned van nguyen sau sync cua D",
				int(_ledger_owned("player-main").get("ao-dai", -1)) == 1
				and int(_ledger_owned("player-main").get("chung-cu-mini", -1)) == 1)
			_check("ledger Main tien van 200001000 (D khong ghi de)",
				_ledger_money("player-main") == 200001000)
			_cd.disconnect_ws()
			_step = 3
		3:
			if _server.player_count() != 1:
				return
			# Chi con A online — D da roi, Main noi lai duoc.
			var rm: Dictionary = _main.online.connect_ws("ws://127.0.0.1:%d" % TEST_PORT, "player-main", "Mình", "mat-khau-test")
			_check("Main noi lai WS cong 18778", bool(rm.get("ok", false)), str(rm))
			_step = 4
		4:
			if not _main.online.is_ws_connected():
				return
			_check("Main noi lai: presence 2 nguoi (A + Main)",
				_main.online.ws_players.size() == 2)
			_phase = 5
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (5) Mua lap lai: Main mua ao-dai lan 2 — owned dem len x2 o
# ca ack, ledger va Main.
func _phase5(now: int) -> void:
	match _step:
		0:
			var res: Dictionary = _main.buy_item("ao-dai")
			_check("Main mua ao-dai lan 2 -> cho-may-chu", String(res.get("reason", "")) == "cho-may-chu", str(res))
			_step = 1
		1:
			if _shop_acks_main < 2:
				return
			var ack := _last_main_shop_ack
			_check("ack ok ao-dai gia 2 trieu", bool(ack.get("ok", false)) and int(ack.get("price_paid", -1)) == 2000000, str(ack))
			_check("ack owned ao-dai x2 + chung-cu-mini x1",
				int((ack.get("owned", {}) as Dictionary).get("ao-dai", -1)) == 2
				and int((ack.get("owned", {}) as Dictionary).get("chung-cu-mini", -1)) == 1, str(ack))
			_check("Main owned ao-dai x2", _main.economy.owned_count("ao-dai") == 2)
			_check("ledger Main owned ao-dai x2",
				int(_ledger_owned("player-main").get("ao-dai", -1)) == 2)
			_check("Main vi ve 198001000", _main.jobs.gold == 198001000)
			_phase = 6
			_step = 0
			_phase_deadline_ms = now + PHASE_TIMEOUT_MS


# (6) reset_state xoa authoritative owned + baseline; xong.
func _phase6(now: int) -> void:
	match _step:
		0:
			_main.online.reset_state()
			_check("reset_state Main: authoritative owned rong",
				_main.online.ws_ledger_authoritative_owned.is_empty())
			_check("reset_state Main: baseline owned rong",
				_main.online._ws_ledger_last_owned.is_empty())
			_ca.reset_state()
			_check("reset_state A: authoritative owned rong",
				_ca.ws_ledger_authoritative_owned.is_empty())
			_check("server shop_log 2 lan mua thanh cong", _server.shop_log.size() == 2)
			_check("server data() co shop_buy_count 2", int(_server.data().get("shop_buy_count", -1)) == 2)
			_finish()
