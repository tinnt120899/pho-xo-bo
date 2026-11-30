#!/bin/bash
# Chay toan bo regression Godot (104 suite trong list + server_test + probe = 106 muc,
# cong 11 suite vong r78-r86 + diag/transfer do vong 86 them vao = 115 suite) + ghi ~/workspace/regression-move.log.
# Vong 89: them g4_r89_cleanup_test (don 9 console 404 + trung UID
# atlas-map003/004/005).
# Vong 88: them g4_r88_substats_hud_test (hien 4 chi so phu len HUD +
# tab Ban than).
# Vong 87: them g4_r87_shortcourse_stat_test (noi pending_stat_gain
# khoa ngan han vao PxbStats).
# Vong 86: them g4_r78_owned_ledger_test, g4_r80_stall_hold_server_test,
# g4_r81_server_day_test, g4_r82_server_persistence_test,
# g4_r83_server_persistence_trades_test, g4_r84_server_persistence_logs_test,
# g4_r85_chat_history_ui_test, g4_r86_shop_sell_test, g4_diag_craft_test,
# g4_diag_return_test, g4_transfer_move_test (truoc day chay rieng ngoai script).
# Vong 62: them g4_r61_map002_bg_test (vong 61 quen them vao list — log
# rerun r61 chay rieng) + g4_r62_night_ground_test.
# Vong 65: them g4_r65_label_signs_test (luot tach tranh bien sap).
# Vong 66: them g4_r66_label_other_npc_test (nhan tranh dau NPC khac).
# Vong 71: them g4_online_auction_test (dau gia qua WS).
# Vong 72: them g4_online_ledger_test (so cai server cho dau gia).
# Vong 73: them g4_online_trade_ledger_test (so cai server cho trade).
# Vong 74: them g4_r74_phone_online_ui_test (UI trade/dau gia trong dien thoai).
# Vong 75: them g4_r75_phone_amount_input_test (o nhap so trong dien thoai).
# Vong 76: them g4_r76_ledger_authoritative_test (so cai authoritative: kep tien/mon, stale sync, spend guard).
# Vong 69: them g4_online_trade_test (trade doi do qua WS).
# Vong 110: them g4_r110_server_launcher_test (E2E qua launcher
# run_server.sh: daemon + stop; cong 18766, data rieng /tmp/pxb_r110_data).
# Vong 111: them g4_r108_server_chat_rate_test + g4_r109_server_auth_test
# (2 test vong truoc quen them vao list — log V110 khong co dong nao
# cua chung) + g4_r111_server_login_test.
# Vong 118: them g4_r118_label_edge_test (le mep PHAI nhan 16 -> 28px,
# trai giu 16: "Goc phe lieu cho" Map002 het cham mep phai; moi nhan
# hotspot/craft/door trong [16, 692] tren Map001/002/003).
# Vong 116: them g4_r116_server_tls_test (server nghe wss:// khi
# truyen cert + key; client wss:// tls_unsafe noi duoc cert tu ky,
# mac dinh xac minh CA thi tu choi; ws:// khong noi duoc cong wss://;
# cong 18769 TLS + 18770 thuong).
# Vong 114: them g4_r114_door_tap_test (tap o cua khi dang dung tren cua).
# Vong 113: them g4_r113_tap_polish_test (tap-to-move nhanh 0.08s/o +
# BFS tranh cua chuyen map + toast khi chi co duong xuyen cua).
# Vong 112: them g4_r112_server_salt_test (salt ngau nhien rieng:
# entry {"salt","hash"}, 2 id cung mat khau cho 2 hash khac nhau,
# entry cu String tu nang cap khi dang nhap dung, entry ban bi bo).
# Vong 111: them g4_r111_server_login_test (login that bang mat khau:
# id moi bat buoc co password, id offline chi mat khau dung moi duoc
# xoay token; cong 18768, state rieng /tmp/pxb_r111_state.json).
# Vong 10b: 2 test online can xu ly rieng — g4_online_server_test tu
# mo cong 18765 (FAIL neu cong ban), g4_online_server_probe can
# server that dang chay — nen chay server_test truoc (khong server),
# roi khoi server that chay probe, roi tat server.
# Dung: bash tools/godot/run_regression.sh
set -u
cd "$(dirname "$0")/../.." || exit 1
G=./tools/godot/Godot_v4.7.2-stable_linux.x86_64
LOG=~/workspace/regression-move.log
: > "$LOG"
ok=0; fail=0; failed=""
run_one() {
  local name="$1"
  local out rc
  out=$(timeout 120 "$G" --headless --path src/godot -s "res://tests/${name}.gd" 2>&1)
  rc=$?
  if [ $rc -eq 0 ]; then
    ok=$((ok+1)); echo "OK   $name :: $(echo "$out" | grep -E "PASS" | tail -1)" >> "$LOG"
  else
    fail=$((fail+1)); failed="$failed $name"
    echo "FAIL $name (exit $rc) :: " >> "$LOG"
    echo "$out" | grep -E "FAIL|TIMEOUT" | head -5 >> "$LOG"
  fi
}
for t in artpass_test artpass12_test g1_playtest g1_selftest g2_economy_education_test g2_hotspot_test g2_inventory_crafting_test g2_jobs_test g2_marketbattle_test g2_online_test g2_phonehub_test g2_savecloud_test g2_selftest g2_social_titles_story_test g2_tools_test g2_ui_wiring2_test g2_ui_wiring_test g3_playtest g4_artpass3_test g4_artpass4_test g4_artpass5_test g4_artpass7_test g4_artpass8_test g4_battle_ai_test g4_battle_anim_test g4_battle_hold_benefits_test g4_battle_main_test g4_battle_names_test g4_battle_save_test g4_battle_scene_test g4_coord_wasd_test g4_debug_toggle_test g4_dpad_test g4_focus_none_test g4_move_input_test g4_online_trade_test g4_online_trade_apply_test g4_online_trade_ledger_test g4_r74_phone_online_ui_test g4_r75_phone_amount_input_test g4_r76_ledger_authoritative_test g4_r77_server_shop_buy_test g4_r78_owned_ledger_test g4_r80_stall_hold_server_test g4_r81_server_day_test g4_r82_server_persistence_test g4_r83_server_persistence_trades_test g4_r84_server_persistence_logs_test g4_r85_chat_history_ui_test g4_r86_shop_sell_test g4_r87_shortcourse_stat_test g4_r88_substats_hud_test g4_r89_cleanup_test g4_r108_server_chat_rate_test g4_r109_server_auth_test g4_r111_server_login_test g4_r112_server_salt_test g4_r113_tap_polish_test g4_r114_door_tap_test g4_r116_server_tls_test g4_r118_label_edge_test g4_diag_craft_test g4_diag_return_test g4_transfer_move_test g4_online_auction_test g4_online_ledger_test g4_online_ws_client_test g4_polish_test g4_r11_dbg_test g4_r14_tap_test g4_r15_label_world_test g4_r16_map001_rebuild_test g4_r17_sky_test g4_r18_walkcycle_test g4_r19_lighting_test g4_r20_map002_ground_test g4_r22_npc_walk_test g4_r23_stall_test g4_r24_smoke_sign_test g4_r25_npc_walk_map003_test g4_r26_npc_walk_map004_test g4_r27_npc_walk_map005_test g4_r28_npc_walk_map006_test g4_r29_npc_walk_map007_test g4_r30_npc_walk_map008_test g4_r31_npc_walk_map009_test g4_r32_npc_walk_map010_test g4_r33_npc_walk_map011_test g4_r34_npc_walk_map012_test g4_r35_npc_walk_map013_test g4_r36_npc_walk_map014_test g4_r37_npc_walk_map015_test g4_r38_npc_walk_map016_test g4_r39_npc_walk_map017_test g4_r40_npc_walk_map018_test g4_r41_stall_sprite_test g4_r42_stall_sprite_test g4_r43_workshop_tile_test g4_r44_benxe_tile_test g4_r45_map005_tile_test g4_r48_map006_tile_test g4_r49_map007_tile_test g4_r50_map008_tile_test g4_r51_map009_tile_test g4_r52_map010_tile_test g4_r53_map011_tile_test g4_r54_map012_tile_test g4_r55_map013_tile_test g4_r56_map014_tile_test g4_r57_map015_tile_test g4_r58_map016_tile_test g4_r59_map017_tile_test g4_r60_map018_tile_test g4_r61_map002_bg_test g4_r62_night_ground_test g4_r63_char_scale_test g4_r63_stall_night_test g4_r64_label_polish_test g4_r65_label_signs_test g4_r66_label_other_npc_test g4_r68_can_challenge_test v6_geometry_probe v6_overlay_test; do
  run_one "$t"
done
# Online: server_test tu mo cong (khong server nao dang chay).
run_one g4_online_server_test
# Probe: can server that.
"$G" --headless --path src/godot -s res://server/server_main.gd -- --port 18765 > /tmp/pxb_server_reg.log 2>&1 &
SRV=$!
sleep 6
out=$(timeout 120 "$G" --headless --path src/godot -s res://tests/g4_online_server_probe.gd -- --port 18765 --player-id probe-a --name "Probe A" --chat "hello" 2>&1)
kill $SRV 2>/dev/null
if echo "$out" | grep -q "PROBE OK"; then
  ok=$((ok+1)); echo "OK   g4_online_server_probe :: PROBE OK" >> "$LOG"
else
  fail=$((fail+1)); failed="$failed g4_online_server_probe"
  echo "FAIL g4_online_server_probe :: " >> "$LOG"
  echo "$out" | tail -3 >> "$LOG"
fi
# Vong 110: probe qua launcher run_server.sh (daemon + stop), cong 18766.
bash tools/godot/run_server.sh --port 18766 --data-dir /tmp/pxb_r110_data --daemon > /tmp/pxb_r110_launcher.log 2>&1
sleep 2
out=$(timeout 120 "$G" --headless --path src/godot -s res://tests/g4_r110_server_launcher_test.gd -- --port 18766 2>&1)
bash tools/godot/run_server.sh --port 18766 --data-dir /tmp/pxb_r110_data --stop >> /tmp/pxb_r110_launcher.log 2>&1
if echo "$out" | grep -q "R110 OK"; then
  ok=$((ok+1)); echo "OK   g4_r110_server_launcher_test :: R110 OK" >> "$LOG"
else
  fail=$((fail+1)); failed="$failed g4_r110_server_launcher_test"
  echo "FAIL g4_r110_server_launcher_test :: " >> "$LOG"
  echo "$out" | tail -3 >> "$LOG"
fi
echo "REGRESSION: $ok OK, $fail FAIL:$failed" >> "$LOG"
echo "REGRESSION: $ok OK, $fail FAIL:$failed"
