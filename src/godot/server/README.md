# PXB Dedicated Server — vận hành thật (Godot headless)

Quyết Bậc 1 (`docs/godot-g4.md` §12.5, 20/11): online dùng **Godot headless
dedicated server + WebSocket** làm đường chính. Server .NET 8 trong
`src/server/` chỉ giữ làm tham chiếu, không phải đường chính.

## Chạy nhanh

```bash
# Dev — chạy foreground, Ctrl-C để dừng (cổng mặc định 8765):
bash tools/godot/run_server.sh

# Production — chạy nền, tự khởi động lại tối đa 5 lần khi crash:
bash tools/godot/run_server.sh --port 8765 --daemon
bash tools/godot/run_server.sh --port 8765 --status   # kiểm tra đang chạy không
bash tools/godot/run_server.sh --port 8765 --stop     # dừng
bash tools/godot/run_server.sh --port 8765 --restart  # dừng rồi chạy lại
```

Launcher `tools/godot/run_server.sh` (vòng 110) tự tìm binary Godot trong repo,
từ chối chạy khi cổng đã có người nghe, ghi log + state + pid vào data dir
(mặc định `~/.local/share/pho-xo-bo-server/`):

| File | Nội dung |
|---|---|
| `pxb_server_state.json` | Ngày server + sổ cái (ledger/trade/auction) + holds + token auth (vòng 82/109) — **sao lưu file này là sao lưu toàn bộ tiến trình online** |
| `server.log` | Log vào/ra/chat + mỗi lần khởi động lại sau crash |
| `server.pid` / `server.child.pid` | PID vòng lặp daemon / PID tiến trình Godot |

Chạy tay không qua launcher cũng được (cùng lệnh launcher dùng):

```bash
tools/godot/Godot_v4.7.2-stable_linux.x86_64 --headless --path src/godot \
  -s res://server/server_main.gd -- --port 8765 --state-file /duong/dan/pxb_server_state.json
```

## Giao thức JSON v1 (qua WebSocket)

Xem đầu file `pxb_server.gd` — đủ các loại gói: `hello`/`welcome` (+ `auth_token`
32 hex, vòng 109), `presence`, `chat` (giới hạn 5 tin/10 giây/người, vòng 108),
`day_sync`, `trade_offer`/`trade_accept`/`trade_decline`/`trade_cancel`,
`auction_create`/`auction_bid`/`auction_cancel`/`auction_list`,
`ledger_sync`, `shop_buy`/`shop_sell`, `gift`, `bye`. Client web bắt buộc
WebSocket (trình duyệt không mở được UDP thô).

## Client nối tới server

Client Godot (`scripts/pxb_online.gd`) nối qua `PxbOnline.connect_ws(url)`.
Bản web export chạy trên GitHub Pages nối tới server qua `wss://` — cần
reverse proxy TLS trước server (server chỉ nghe `ws://` thuần, không TLS).
Chưa có VPS cố định: chạy thử local bằng `ws://127.0.0.1:8765` hoặc LAN.

## Sao lưu + khôi phục

- Sao lưu: copy `pxb_server_state.json` trong data dir (server ghi lại sau mỗi
  thay đổi ledger/ngày nên copy lúc nào cũng được, nhưng nên copy khi server
  đang chạy ổn định).
- Khôi phục: dừng server, chép file đè lên state file cũ, chạy lại — server
  nạp lại ngày/ledger/holds/token lúc khởi động (vòng 82; test
  `g4_r82_server_persistence_test`).
- Mất state file = mất sổ cái + token: người chơi phải đăng ký lại id mới,
  token cũ hết hiệu lực.

## Sự cố thường gặp

- **Cổng đã có người nghe:** launcher báo lỗi và không chạy — kiểm tra
  `--status`, hoặc `ss -ltnp | grep 8765` để xem tiến trình nào giữ cổng.
- **Daemon chết sớm:** xem cuối `server.log` trong data dir; crash lặp lại
  quá 5 lần thì daemon dừng hẳn (ghi rõ trong log) — sửa lỗi rồi `--restart`.
- **Client báo `auth-sai`:** token trong save của client cũ/không khớp —
  client tự xóa token và xin token mới khi id đang offline (vòng 109);
  `da-online` nghĩa là id đang online ở socket khác.
- **State file bẩn:** server có cleaner bỏ entry không hợp lệ lúc nạp
  (vòng 109) — chỉ giữ id hợp lệ; đừng sửa tay file JSON khi server đang chạy.
