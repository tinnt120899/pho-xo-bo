#!/bin/bash
# Phố Xô Bồ — chạy PXB dedicated server (Godot headless) cho vận hành thật.
# Vòng 110: đóng gói quyết Bậc 1 ở docs/godot-g4.md §12.5 (Godot headless
# dedicated server là đường chính, thay server .NET 8) thành lệnh chạy được.
#
#   bash tools/godot/run_server.sh [--port 8765] [--data-dir DIR] [--state-file FILE]
#                                  [--tls-cert CRT --tls-key KEY]
#                                  [--daemon | --stop | --status | --restart] [--max-restarts N]
#
# Vong 116: --tls-cert + --tls-key (phai co ca 2 hoac khong co) bat
# wss:// tren server — can cho client web tren Pages (trinh duyet
# chan ws:// tu trang https). Chung chi that lay tu Let's Encrypt
# tren VPS; chung chi tu ky chi de test local.
# Mặc định: foreground (dev), cổng 8765, data dir ~/.local/share/pho-xo-bo-server
#   - state file:  $DATA_DIR/pxb_server_state.json (ngày + ledger + holds + token, vòng 82/109)
#   - log file:    $DATA_DIR/server.log
#   - pid file:    $DATA_DIR/server.pid (PID của vòng lặp daemon; child PID ở server.child.pid)
# Daemon: chạy server trong vòng lặp, crash (exit != 0) thì khởi động lại tối đa
# --max-restarts lần (mặc định 5), nghỉ 2 giây giữa các lần; dừng sạch (exit 0)
# thì không khởi động lại. Dừng bằng --stop (kill vòng lặp rồi kill child).
# Bảo vệ: từ chối chạy khi cổng đã có người nghe; --status trả 0 khi đang chạy.
set -u

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GODOT="$ROOT/tools/godot/Godot_v4.7.2-stable_linux.x86_64"

PORT=8765
DATA_DIR="${HOME:-/tmp}/.local/share/pho-xo-bo-server"
STATE_FILE=""
TLS_CERT=""
TLS_KEY=""
MODE="foreground"
MAX_RESTARTS=5

usage() {
  echo "Dung: $0 [--port N] [--data-dir DIR] [--state-file FILE] [--tls-cert CRT --tls-key KEY] [--daemon|--stop|--status|--restart] [--max-restarts N]"
  echo "  --port N         cong WebSocket (mac dinh 8765, 1..65535)"
  echo "  --data-dir DIR   thu muc state/log/pid (mac dinh ~/.local/share/pho-xo-bo-server)"
  echo "  --state-file F   file state JSON (mac dinh \$DATA_DIR/pxb_server_state.json)"
  echo "  --tls-cert CRT   chung chi TLS (PEM) — phai kem --tls-key de bat wss://"
  echo "  --tls-key KEY    khoa rieng TLS (PEM, khong mat khau) — phai kem --tls-cert"
  echo "  --daemon         chay nen (ghi pid + log, tu khoi dong lai khi crash)"
  echo "  --stop           dung daemon dang chay (cung --port/--data-dir)"
  echo "  --status         kiem tra daemon co dang chay khong (exit 0 = dang chay)"
  echo "  --restart        --stop roi --daemon"
  echo "  --max-restarts N so lan khoi dong lai toi da khi crash (mac dinh 5)"
}

port_in_use() {
  # Tra 0 neu cong dang co nguoi nghe tren 127.0.0.1.
  if command -v ss >/dev/null 2>&1; then
    ss -ltn 2>/dev/null | awk '{print $4}' | grep -qE "[:.]$1\$"
  else
    (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null
  fi
}

pid_alive() { [ -n "$1" ] && kill -0 "$1" 2>/dev/null; }

child_pid_file() { echo "$DATA_DIR/server.child.pid"; }

server_cmd() {
  local tls_args=""
  [ -n "$TLS_CERT" ] && tls_args="--tls-cert \"$TLS_CERT\" --tls-key \"$TLS_KEY\""
  echo "\"$GODOT\" --headless --path \"$ROOT/src/godot\" -s res://server/server_main.gd -- --port $PORT --state-file \"$STATE_FILE\" $tls_args"
}

do_status() {
  local pid=""
  [ -f "$DATA_DIR/server.pid" ] && pid="$(cat "$DATA_DIR/server.pid" 2>/dev/null)"
  if pid_alive "$pid"; then
    echo "PXB SERVER: dang chay (pid $pid, cong $PORT, data $DATA_DIR)"
    return 0
  fi
  echo "PXB SERVER: khong chay (cong $PORT, data $DATA_DIR)"
  return 1
}

do_stop() {
  local pid="" child=""
  [ -f "$DATA_DIR/server.pid" ] && pid="$(cat "$DATA_DIR/server.pid" 2>/dev/null)"
  [ -f "$(child_pid_file)" ] && child="$(cat "$(child_pid_file)" 2>/dev/null)"
  if ! pid_alive "$pid" && ! pid_alive "$child"; then
    echo "PXB SERVER: khong co daemon nao dang chay (cong $PORT)"
    rm -f "$DATA_DIR/server.pid" "$(child_pid_file)"
    return 0
  fi
  [ -n "$pid" ] && pid_alive "$pid" && kill "$pid" 2>/dev/null
  sleep 1
  [ -n "$child" ] && pid_alive "$child" && kill "$child" 2>/dev/null
  local waited=0
  while [ $waited -lt 5 ] && { pid_alive "$pid" || pid_alive "$child"; }; do
    sleep 1; waited=$((waited + 1))
  done
  pid_alive "$pid" && kill -9 "$pid" 2>/dev/null
  pid_alive "$child" && kill -9 "$child" 2>/dev/null
  sleep 1
  rm -f "$DATA_DIR/server.pid" "$(child_pid_file)"
  if port_in_use "$PORT"; then
    echo "PXB SERVER: da gui kill nhung cong $PORT van co nguoi nghe — kiem tra tay" >&2
    return 1
  fi
  echo "PXB SERVER: da dung (cong $PORT)"
  return 0
}

# Vong lap daemon: chay server, crash thi khoi dong lai toi da MAX_RESTARTS lan.
daemon_loop() {
  trap 'kill "$child" 2>/dev/null; exit 0' TERM INT
  local restarts=0 child=0 rc=0
  while true; do
    "$GODOT" --headless --path "$ROOT/src/godot" \
      -s res://server/server_main.gd -- --port "$PORT" --state-file "$STATE_FILE" \
      "${TLS_ARGS[@]}" \
      >> "$DATA_DIR/server.log" 2>&1 &
    child=$!
    echo "$child" > "$(child_pid_file)"
    wait "$child"
    rc=$?
    rm -f "$(child_pid_file)"
    echo "$(date '+%Y-%m-%d %H:%M:%S') PXB SERVER: server thoat exit=$rc (restarts=$restarts/$MAX_RESTARTS)" >> "$DATA_DIR/server.log"
    if [ "$rc" -eq 0 ]; then
      exit 0
    fi
    if [ "$restarts" -ge "$MAX_RESTARTS" ]; then
      echo "$(date '+%Y-%m-%d %H:%M:%S') PXB SERVER: het luot khoi dong lai, dung han" >> "$DATA_DIR/server.log"
      exit "$rc"
    fi
    restarts=$((restarts + 1))
    sleep 2
  done
}

while [ $# -gt 0 ]; do
  case "$1" in
    --port) PORT="$2"; shift 2 ;;
    --data-dir) DATA_DIR="$2"; shift 2 ;;
    --state-file) STATE_FILE="$2"; shift 2 ;;
    --tls-cert) TLS_CERT="$2"; shift 2 ;;
    --tls-key) TLS_KEY="$2"; shift 2 ;;
    --daemon) MODE="daemon"; shift ;;
    --stop) MODE="stop"; shift ;;
    --status) MODE="status"; shift ;;
    --restart) MODE="restart"; shift ;;
    --foreground) MODE="foreground"; shift ;;
    --max-restarts) MAX_RESTARTS="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Tham so la: $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$PORT" in
  ''|*[!0-9]*) echo "Cong phai la so: $PORT" >&2; exit 2 ;;
esac
if [ "$PORT" -lt 1 ] || [ "$PORT" -gt 65535 ]; then
  echo "Cong ngoai khoang 1..65535: $PORT" >&2; exit 2
fi
case "$MAX_RESTARTS" in
  ''|*[!0-9]*) echo "max-restarts phai la so: $MAX_RESTARTS" >&2; exit 2 ;;
esac
# Vong 116: TLS phai co ca cert + key, thieu 1 thi dung ngay (server
# cung kiem tra lai va bao "tls-thieu-file", nhung launcher dung som
# de khoi khoi dong daemon vo ich).
if { [ -n "$TLS_CERT" ] && [ -z "$TLS_KEY" ]; } || { [ -z "$TLS_CERT" ] && [ -n "$TLS_KEY" ]; }; then
  echo "TLS can ca --tls-cert va --tls-key (chi co 1)" >&2; exit 2
fi
if [ -n "$TLS_CERT" ]; then
  [ -f "$TLS_CERT" ] || { echo "Khong tim thay chung chi TLS: $TLS_CERT" >&2; exit 2; }
  [ -f "$TLS_KEY" ] || { echo "Khong tim thay khoa TLS: $TLS_KEY" >&2; exit 2; }
fi
# Vong 116: mang doi so TLS (chi co khi ca cert + key deu co) —
# dung array de duong dan co khoang trang van dung (khong dung
# ${VAR:+...} vi dau nhay trong expansion thanh ky tu that).
# Dat SAU vong parse tham so moi co gia tri TLS_CERT/TLS_KEY.
TLS_ARGS=()
if [ -n "$TLS_CERT" ]; then TLS_ARGS=(--tls-cert "$TLS_CERT" --tls-key "$TLS_KEY"); fi

[ -x "$GODOT" ] || { echo "Khong tim thay binary Godot: $GODOT" >&2; exit 2; }
[ -f "$ROOT/src/godot/server/server_main.gd" ] || { echo "Khong tim thay server_main.gd" >&2; exit 2; }
mkdir -p "$DATA_DIR" || { echo "Khong tao duoc data dir: $DATA_DIR" >&2; exit 2; }
[ -z "$STATE_FILE" ] && STATE_FILE="$DATA_DIR/pxb_server_state.json"

case "$MODE" in
  status)
    do_status; exit $? ;;
  stop)
    do_stop; exit $? ;;
  restart)
    do_stop || exit $?
    MODE="daemon"
    ;;
esac

if port_in_use "$PORT"; then
  echo "Cong $PORT da co nguoi nghe — server dang chay roi hoac cong bi chiem" >&2
  exit 2
fi

if [ "$MODE" = "daemon" ]; then
  if [ -f "$DATA_DIR/server.pid" ] && pid_alive "$(cat "$DATA_DIR/server.pid" 2>/dev/null)"; then
    echo "Daemon da chay (pid $(cat "$DATA_DIR/server.pid"))" >&2
    exit 2
  fi
  echo "$(date '+%Y-%m-%d %H:%M:%S') PXB SERVER: khoi dong daemon (cong $PORT)" >> "$DATA_DIR/server.log"
  daemon_loop >> "$DATA_DIR/server.log" 2>&1 &
  echo $! > "$DATA_DIR/server.pid"
  # Doi server that su nghe cong (toi da 15 giay).
  for _i in $(seq 1 30); do
    sleep 0.5
    if port_in_use "$PORT"; then
      echo "PXB SERVER: daemon dang chay (pid $(cat "$DATA_DIR/server.pid"), cong $PORT, log $DATA_DIR/server.log)"
      exit 0
    fi
    pid_alive "$(cat "$DATA_DIR/server.pid" 2>/dev/null)" || {
      echo "PXB SERVER: daemon chet som — xem log $DATA_DIR/server.log" >&2
      tail -5 "$DATA_DIR/server.log" >&2
      exit 1
    }
  done
  echo "PXB SERVER: het 15 giay ma cong $PORT chua nghe — xem log $DATA_DIR/server.log" >&2
  exit 1
fi

# Foreground (dev): chay thang, Ctrl-C dung.
echo "PXB SERVER: chay foreground (cong $PORT, state $STATE_FILE)"
exec "$GODOT" --headless --path "$ROOT/src/godot" \
  -s res://server/server_main.gd -- --port "$PORT" --state-file "$STATE_FILE" \
  "${TLS_ARGS[@]}"
