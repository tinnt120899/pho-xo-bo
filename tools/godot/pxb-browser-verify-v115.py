#!/usr/bin/env python3
"""Browser-verify Vong 115 — browser-verify pck V114 (9e2b8e90) bang Chromium that (Playwright).

Mo http://127.0.0.1:8221/ (src/godot-build, pck 9e2b8e90 = V114 — pck nay chua tung chay tren trinh duyet that, V114 chi verify V113), bam nut
"Bat dau choi", roi kiem 3 hanh vi tap-to-move tren pck V114 (da co test
headless g4_r113_tap_polish_test 25/25, nay kiem bang mat + toa do that):
  1. Tap o (5,1) tu spawn (4,5) Map001: BFS tranh cua (5,4) — player toi
     (5,1), map VAN 1 (khong doi map giua duong).
  2. Tap thang o cua (5,4): chuyen sang Map002 (tap cua co y thi van qua).
  3. Tap o cua (5,4) Map002 khi dang dung tren cua: ve lai Map001.
Toa do man hinh tinh tu chieu iso + camera (zoom 1.25, look-up -265):
  tile (x,y) -> world ((x-y)*32, (x+y)*16+16); man hinh game =
  (world - cam)*1.25 + (360,640); cam = world(player) + (0,-265).
Ghi console/pageerror + anh tung buoc vao hidden_files/pxb-browser-verify-v115/.
Luu y: headless swiftshader chay game cham hon thoi gian that (~4x theo
kinh nghiem cac vong truoc) nen thoi gian toi dich chi de tham chieu,
khong dung de ket luan toc do tap 0.08s/o.
"""
import json
import time
from pathlib import Path

from playwright.sync_api import sync_playwright

URL = "http://127.0.0.1:8221/"
OUT = Path("/home/hatch/workspace/goals/ph-x-b-vietnamese-2-5d-social-simulation-game"
           "/hidden_files/pxb-browser-verify-v115")
OUT.mkdir(parents=True, exist_ok=True)
CHROME = "/home/hatch/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome"

log = {"url": URL, "console": [], "pageerrors": [], "steps": []}


def step(name, ok, detail=""):
    log["steps"].append({"name": name, "ok": bool(ok), "detail": str(detail)[:500]})
    print(f"[{'OK' if ok else 'FAIL'}] {name} {detail}")


def tile_world(t):
    return ((t[0] - t[1]) * 32.0, (t[0] + t[1]) * 16.0 + 16.0)


def tile_screen(page, box, player_tile, target):
    """Toa do trang (page coords) cua o target khi camera dang bam player."""
    pw = tile_world(player_tile)
    cam = (pw[0], pw[1] - 265.0)
    tw = tile_world(target)
    gx = (tw[0] - cam[0]) * 1.25 + 360.0
    gy = (tw[1] - cam[1]) * 1.25 + 640.0
    sx = box["width"] / 720.0
    sy = box["height"] / 1280.0
    return (box["x"] + gx * sx, box["y"] + gy * sy)


def read_state(page):
    return page.evaluate(
        "() => ({tile: window.__pxb_tile || null,"
        " map: (typeof window.__pxb_map === 'number' ? window.__pxb_map : null)})")


def wait_tile(page, want_tile, want_map=None, timeout_s=60):
    t0 = time.time()
    while time.time() - t0 < timeout_s:
        st = read_state(page)
        if st["tile"] == list(want_tile) and (want_map is None or st["map"] == want_map):
            return time.time() - t0, st
        page.wait_for_timeout(500)
    return None, read_state(page)


def main():
    with sync_playwright() as pw:
        browser = pw.chromium.launch(
            executable_path=CHROME,
            headless=True,
            args=["--no-sandbox", "--disable-dev-shm-usage",
                  "--enable-unsafe-swiftshader", "--use-angle=swiftshader",
                  "--disable-gpu-sandbox"],
        )
        page = browser.new_page(viewport={"width": 720, "height": 1280})
        page.on("console", lambda m: log["console"].append(f"{m.type}: {m.text}"[:500]))
        page.on("pageerror", lambda e: log["pageerrors"].append(str(e)[:500]))

        page.goto(URL, wait_until="load", timeout=60000)
        page.wait_for_selector("#canvas", timeout=30000)
        started = False
        for _i in range(24):
            page.wait_for_timeout(5000)
            started = page.evaluate(
                "() => { const c = document.querySelector('#canvas');"
                " return c && c.width > 100; }")
            if started:
                break
        step("engine-start", started)
        started_game = False
        for _attempt in range(3):
            try:
                page.wait_for_selector("#start-btn:not([disabled])", timeout=120000)
            except Exception as e:
                step("start-btn-enabled", False, str(e)[:200])
                break
            page.click("#start-btn")
            page.wait_for_timeout(5000)
            started_game = page.evaluate(
                "() => { const o = document.querySelector('#start-overlay');"
                " return window.__pxb_start === true && (!o || o.style.display === 'none'"
                " || getComputedStyle(o).display === 'none'); }")
            if started_game:
                break
            page.wait_for_timeout(5000)
        step("start-pressed", started_game)
        page.wait_for_timeout(3000)
        st0 = read_state(page)
        step("spawn-tile-4-5-map1", st0["tile"] == [4, 5] and st0["map"] == 1, str(st0))
        page.screenshot(path=str(OUT / "01-v115-spawn.png"))

        box = page.evaluate(
            "() => { const r = document.querySelector('#canvas').getBoundingClientRect();"
            " return {x: r.x, y: r.y, width: r.width, height: r.height}; }")
        step("canvas-box", box["width"] > 100, str(box))

        # 1. Tap (5,1): duong ngan nhat cu xuyen cua (5,4).
        x, y = tile_screen(page, box, (4, 5), (5, 1))
        t0 = time.time()
        page.mouse.click(x, y)
        dt, st1 = wait_tile(page, (5, 1), want_map=1, timeout_s=60)
        step("tap-5-1-arrive-no-transfer",
             dt is not None and st1["map"] == 1,
             f"tile={st1['tile']} map={st1['map']} sau {dt if dt is None else round(dt, 1)}s"
             f" (wall, swiftshader cham)")
        page.wait_for_timeout(1500)
        page.screenshot(path=str(OUT / "02-v115-after-tap-5-1.png"))

        # 2. Tap thang o cua (5,4) tu (5,1) -> sang Map002.
        st = read_state(page)
        x, y = tile_screen(page, box, tuple(st["tile"]), (5, 4))
        page.mouse.click(x, y)
        dt, st2 = wait_tile(page, (5, 4), want_map=2, timeout_s=60)
        step("tap-door-to-map2",
             dt is not None and st2["map"] == 2,
             f"tile={st2['tile']} map={st2['map']} sau {dt if dt is None else round(dt, 1)}s")
        page.wait_for_timeout(1500)
        page.screenshot(path=str(OUT / "03-v115-map002.png"))

        # 3a. Di khoi cua xuong (5,5) roi tap cua (5,4) tu o ke ben.
        page.wait_for_timeout(5000)
        page.keyboard.press("s")
        dt, st2b = wait_tile(page, (5, 5), want_map=2, timeout_s=60)
        step("step-off-door-to-5-5", dt is not None, f"tile={st2b['tile']} map={st2b['map']}")
        page.wait_for_timeout(3000)
        st = read_state(page)
        x, y = tile_screen(page, box, tuple(st["tile"]), (5, 4))
        page.mouse.click(x, y)
        dt, st3 = wait_tile(page, (5, 4), want_map=1, timeout_s=60)
        step("tap-door-adjacent-back-to-map1",
             dt is not None and st3["map"] == 1,
             f"tile={st3['tile']} map={st3['map']} sau {dt if dt is None else round(dt, 1)}s")
        page.wait_for_timeout(1500)
        page.screenshot(path=str(OUT / "04-v115-back-map001.png"))

        # 3b. Dang dung tren cua (5,4) Map001: tap dung o do (lap lai
        # truong hop FAIL o vong truoc, nhung cho camera lang 5s).
        page.wait_for_timeout(5000)
        st = read_state(page)
        x, y = tile_screen(page, box, tuple(st["tile"]), (5, 4))
        page.mouse.click(x, y)
        dt, st4 = wait_tile(page, (5, 4), want_map=2, timeout_s=60)
        step("tap-own-door-tile-to-map2",
             dt is not None and st4["map"] == 2,
             f"tile={st4['tile']} map={st4['map']} sau {dt if dt is None else round(dt, 1)}s")
        page.wait_for_timeout(1500)
        page.screenshot(path=str(OUT / "05-v115-own-tile-map002.png"))

        errors = [c for c in log["console"] if c.startswith("error")]
        step("console-errors-0", len(errors) == 0, f"{len(errors)} errors")
        step("pageerrors-0", len(log["pageerrors"]) == 0, f"{len(log['pageerrors'])} pageerrors")
        (OUT / "console-v115.json").write_text(
            json.dumps(log, ensure_ascii=False, indent=1), encoding="utf-8")
        browser.close()


if __name__ == "__main__":
    main()
