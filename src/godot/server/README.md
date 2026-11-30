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
| `pxb_server_state.json` | Ngày server + sổ cái (ledger/trade/auction) + holds + token auth (vòng 82/109) + hash mật khẩu login (vòng 111) — **sao lưu file này là sao lưu toàn bộ tiến trình online** |
| `server.log` | Log vào/ra/chat + mỗi lần khởi động lại sau crash |
| `server.pid` / `server.child.pid` | PID vòng lặp daemon / PID tiến trình Godot |

Chạy tay không qua launcher cũng được (cùng lệnh launcher dùng):

```bash
tools/godot/Godot_v4.7.2-stable_linux.x86_64 --headless --path src/godot \
  -s res://server/server_main.gd -- --port 8765 --state-file /duong/dan/pxb_server_state.json
```

## Giao thức JSON v1 (qua WebSocket)

Xem đầu file `pxb_server.gd` — đủ các loại gói: `hello`/`welcome` (+ `auth_token`
32 hex, vòng 109; + `password` login thật, vòng 111), `presence`, `chat` (giới
hạn 5 tin/10 giây/người, vòng 108),
`day_sync`, `trade_offer`/`trade_accept`/`trade_decline`/`trade_cancel`,
`auction_create`/`auction_bid`/`auction_cancel`/`auction_list`,
`ledger_sync`, `shop_buy`/`shop_sell`, `gift`, `bye`. Client web bắt buộc
WebSocket (trình duyệt không mở được UDP thô).

## Login thật (vòng 111, salt ngẫu nhiên vòng 112)

- Đăng ký id mới **bắt buộc có mật khẩu 4..64 ký tự** (`password` kèm `hello`).
  Server chỉ lưu entry `{"salt": <32 ký tự hex ngẫu nhiên riêng>, "hash":
  SHA-256 của "salt:player_id:password"}` trong state file key
  `auth_passwords` — không lưu plaintext, không log mật khẩu. Hai id dùng
  chung mật khẩu vẫn cho 2 hash khác nhau (salt khác nhau). Entry cũ dạng
  String (vòng 111, hash của `"player_id:password"`) vẫn đăng nhập được và
  tự nâng cấp lên dạng salted ngay khi chủ id nhập đúng mật khẩu; nhập sai
  thì không nâng cấp.
- Hello lại khi id đang offline: token đúng thì vào thẳng; token sai/thiếu thì
  phải có mật khẩu đúng mới được xoay token mới — mật khẩu sai/thiếu thì
  `auth-sai` và token cũ vẫn dùng được (bịt hẳn khe hở vòng 109).
- Mất mật khẩu: không có tự khôi phục — chủ server reset tay: dừng server, mở
  `pxb_server_state.json`, xóa entry của id đó trong `auth_passwords`, chạy
  lại; người chơi hello kèm mật khẩu mới thì đặt lại mật khẩu (1 lần) + xoay
  token mới. Id đăng ký trước vòng 111 (chưa có mật khẩu) cũng theo đường này.
- Client (`scripts/pxb_online.gd`): mật khẩu chỉ giữ trong bộ nhớ phiên
  (`ws_auth_password`, `set_ws_auth_password()`), **không** lưu file /
  localStorage / `data()`; nhập trong tab Tin nhắn của điện thoại trong game
  (ô mật khẩu hiện khi chưa nối chat); `auth-sai` thì client tự xóa token +
  mật khẩu trong bộ nhớ, người chơi nhập lại mật khẩu rồi nối lại.

## TLS / wss:// (vòng 116)

- Server nghe `wss://` khi chạy kèm chứng chỉ + khóa riêng (PEM):
  `bash tools/godot/run_server.sh --port 8765 --tls-cert /etc/letsencrypt/live/<ten-mien>/fullchain.pem --tls-key /etc/letsencrypt/live/<ten-mien>/privkey.pem --daemon`
  (chạy tay: thêm `--tls-cert <crt> --tls-key <key>` sau `--` của
  `server_main.gd`). Chỉ truyền 1 trong 2 thì launcher dừng ngay,
  server cũng từ chối với `tls-thieu-file`; file không đọc được thì
  `tls-cert-loi`. Không truyền TLS thì vẫn nghe `ws://` như cũ.
- Chứng chỉ thật lấy từ Let's Encrypt trên VPS (certbot, gia hạn
  90 ngày) — server đọc file lúc khởi động nên sau mỗi lần gia hạn
  phải `--restart` để nạp chứng chỉ mới. Chứng chỉ tự ký CHỈ để test
  local, không dùng trên bản thật.
- Client web trên Pages bắt buộc nối `wss://` (trình duyệt chặn
  `ws://` từ trang https — mixed content). Client Godot nối
  `wss://` thì mặc định xác minh bằng CA hệ thống
  (`TLSOptions.client()`); chỉ khi test local với chứng chỉ tự ký
  mới dùng `connect_ws(url, id, ten, mat_khau, true)` — tham số
  `tls_unsafe=true` bỏ qua xác minh chứng chỉ, KHÔNG dùng trên bản
  thật. Mật khẩu login vẫn gửi qua kênh đã mã hóa TLS.
- Test `tests/g4_r116_server_tls_test.gd` (35/35): chứng chỉ tự ký
  tạo bằng openssl vào `/tmp`, server TLS + client wss:// chat
  relay đúng, client ws:// thường và client wss:// xác minh CA đều
  không nối được cổng wss://, server thường vẫn nghe ws://.

## Client nối tới server

Client Godot (`scripts/pxb_online.gd`) nối qua `PxbOnline.connect_ws(url)`.
Bản web export chạy trên GitHub Pages nối tới server qua `wss://` (xem
mục TLS ở trên — server nay tự nghe `wss://` khi có chứng chỉ, không cần
reverse proxy riêng). Chưa có VPS cố định: chạy thử local bằng
`ws://127.0.0.1:8765` hoặc LAN, hoặc `wss://` với chứng chỉ tự ký +
`tls_unsafe=true` chỉ để test.

## Sao lưu + khôi phục

- Sao lưu: copy `pxb_server_state.json` trong data dir (server ghi lại sau mỗi
  thay đổi ledger/ngày nên copy lúc nào cũng được, nhưng nên copy khi server
  đang chạy ổn định).
- Khôi phục: dừng server, chép file đè lên state file cũ, chạy lại — server
  nạp lại ngày/ledger/holds/token lúc khởi động (vòng 82; test
  `g4_r82_server_persistence_test`).
- Mất state file = mất sổ cái + token + mật khẩu: người chơi phải đăng ký lại
  id mới, token cũ hết hiệu lực.

## Sự cố thường gặp

- **Cổng đã có người nghe:** launcher báo lỗi và không chạy — kiểm tra
  `--status`, hoặc `ss -ltnp | grep 8765` để xem tiến trình nào giữ cổng.
- **Daemon chết sớm:** xem cuối `server.log` trong data dir; crash lặp lại
  quá 5 lần thì daemon dừng hẳn (ghi rõ trong log) — sửa lỗi rồi `--restart`.
- **Client báo `auth-sai`:** token trong save của client cũ/không khớp, hoặc
  mật khẩu sai/thiếu — client tự xóa token + mật khẩu trong bộ nhớ; nhập lại
  mật khẩu đúng rồi nối lại để server xoay token mới khi id đang offline
  (vòng 111); `da-online` nghĩa là id đang online ở socket khác.
- **State file bẩn:** server có cleaner bỏ entry không hợp lệ lúc nạp
  (vòng 109) — chỉ giữ id hợp lệ; đừng sửa tay file JSON khi server đang chạy.
