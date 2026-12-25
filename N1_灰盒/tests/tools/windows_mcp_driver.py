"""Drive the running N1 W2-01 Godot window through the installed Windows-MCP server.

This script is only for manual desktop acceptance evidence. It does not touch game
state or saves; inputs are real synthesized mouse/keyboard events issued by the
official windows-mcp tool server over MCP stdio.

Run with the Python interpreter bundled with dsh-windows-mcp:
  ...\\toolchain\\0.9.1\\windows-mcp\\Scripts\\python.exe windows_mcp_driver.py
"""
import asyncio
import ctypes
from ctypes import wintypes
import os
import sys
import traceback
from pathlib import Path

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

WMCP_EXE = r"C:\Users\tez\.dsh\dsh-windows-mcp\toolchain\0.9.1\windows-mcp\Scripts\windows-mcp.exe"
TITLE_PART = "天意纪 N1 灰盒"
EVIDENCE = Path(__file__).resolve().parents[2] / "docs" / "W2_2D灰盒地图与只读界面" / "evidence"


def dpi_aware() -> None:
    try:
        ctypes.windll.shcore.SetProcessDpiAwareness(2)
    except Exception:
        try:
            ctypes.windll.user32.SetProcessDPIAware()
        except Exception:
            pass


def find_game_client_rect() -> tuple[int, int, int, int] | None:
    user32 = ctypes.windll.user32
    found = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def enum_proc(hwnd, _lparam):
        if not user32.IsWindowVisible(hwnd):
            return True
        length = user32.GetWindowTextLengthW(hwnd)
        if length <= 0:
            return True
        buf = ctypes.create_unicode_buffer(length + 1)
        user32.GetWindowTextW(hwnd, buf, length + 1)
        title = buf.value
        if TITLE_PART in title:
            found.append((int(hwnd), title))
        return True

    user32.EnumWindows(enum_proc, 0)
    if not found:
        return None
    hwnd, title = found[0]
    rect = wintypes.RECT()
    user32.GetClientRect(hwnd, ctypes.byref(rect))
    origin = wintypes.POINT(0, 0)
    user32.ClientToScreen(hwnd, ctypes.byref(origin))
    w = rect.right - rect.left
    h = rect.bottom - rect.top
    print(f"GAME_WINDOW hwnd={hwnd} title={title!r} client=({origin.x},{origin.y},{w},{h})")
    return int(origin.x), int(origin.y), int(w), int(h)


async def call(session: ClientSession, name: str, arguments: dict, keep_text: int = 900):
    result = await session.call_tool(name, arguments)
    texts = []
    for item in (result.content or []):
        if getattr(item, "type", None) == "text":
            texts.append(getattr(item, "text", ""))
    text = "\n".join(texts)
    print(f"\n--- {name} {arguments} ---")
    if text:
        print(text[:keep_text])
    print(f"--- end {name} (isError={bool(result.is_error)}) ---")
    if result.is_error:
        raise RuntimeError(f"{name} failed: {text[:500]}")
    return text


def fresh_path(name: str) -> str:
    path = EVIDENCE / name
    if path.exists():
        path = EVIDENCE / f"{path.stem}_{int(path.stat().st_mtime)}_{path.suffix}"
    return str(path)


async def main() -> None:
    dpi_aware()
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    env["ANONYMIZED_TELEMETRY"] = "false"
    env["WINDOWS_MCP_DISABLE_FLASH"] = "1"
    env["WINDOWS_MCP_SCREENSHOT_SCALE"] = "0.75"
    params = StdioServerParameters(
        command=WMCP_EXE,
        args=["serve", "--exclude-tools", "App,PowerShell,FileSystem"],
        env=env,
    )
    async with stdio_client(params) as (read, write):
        async with ClientSession(read, write) as session:
            await session.initialize()
            await call(session, "DisplayInventory", {})
            geom = find_game_client_rect()
            if geom is None:
                raise RuntimeError("未找到标题包含“天意纪 N1 灰盒”的可见窗口；请先启动 N1 工程。")
            ox, oy, cw, ch = geom
            print(f"CLIENT_GEOM origin=({ox},{oy}) size=({cw},{ch})")
            if (cw, ch) != (1280, 720):
                print(f"WARN expected client 1280x720, got {cw}x{ch}")

            def P(local_x: int, local_y: int) -> list[int]:
                return [ox + local_x, oy + local_y]

            await call(session, "Move", {"loc": P(900, 400)})
            await asyncio.sleep(0.4)
            await call(session, "Screenshot", {"use_annotation": False, "save_path": fresh_path("windows_mcp_01_before.png")}, keep_text=300)

            # 1) 悬停在右上图例叠层上：应拦截事件，不改变“光标：移入地图查看”。
            await call(session, "Move", {"loc": P(1100, 180)})
            await asyncio.sleep(0.5)
            await call(session, "Screenshot", {"use_annotation": False, "save_path": fresh_path("windows_mcp_02_overlay_hover.png")}, keep_text=300)

            # 2) 真实鼠标拖动（非 CUA，经 Windows-MCP Move drag）。
            await call(session, "Move", {"from_loc": P(320, 320), "loc": P(500, 430), "drag": True, "duration": 0.8})
            await asyncio.sleep(0.7)
            await call(session, "Screenshot", {"use_annotation": False, "save_path": fresh_path("windows_mcp_03_after_drag.png")}, keep_text=300)

            # 3) 真实滚轮：1× -> 2× -> 3× -> 2×（同一点上/下滚）。
            await call(session, "Scroll", {"loc": P(430, 360), "direction": "up", "wheel_times": 1})
            await asyncio.sleep(0.7)
            await call(session, "Screenshot", {"use_annotation": False, "save_path": fresh_path("windows_mcp_04_after_wheel_up1.png")}, keep_text=300)
            await call(session, "Scroll", {"loc": P(430, 360), "direction": "up", "wheel_times": 1})
            await asyncio.sleep(0.7)
            await call(session, "Screenshot", {"use_annotation": False, "save_path": fresh_path("windows_mcp_05_after_wheel_up2.png")}, keep_text=300)
            await call(session, "Scroll", {"loc": P(430, 360), "direction": "down", "wheel_times": 1})
            await asyncio.sleep(0.7)
            await call(session, "Screenshot", {"use_annotation": False, "save_path": fresh_path("windows_mcp_06_after_wheel_down1.png")}, keep_text=300)

            # 4) 真实点击（应只更新“点击：格 (x, y) · 仅发坐标”，不触发任何玩法）。
            await call(session, "Click", {"loc": P(560, 380), "button": "left", "clicks": 1})
            await asyncio.sleep(0.6)
            await call(session, "Screenshot", {"use_annotation": False, "save_path": fresh_path("windows_mcp_07_after_click.png")}, keep_text=300)

            # 5) 键盘平移：先真实点击地图拿焦点，再按 w。
            await call(session, "Click", {"loc": P(560, 380), "button": "left", "clicks": 1})
            await asyncio.sleep(0.3)
            try:
                await call(session, "Shortcut", {"shortcut": "w"})
                await asyncio.sleep(0.6)
                await call(session, "Screenshot", {"use_annotation": False, "save_path": fresh_path("windows_mcp_08_after_key_w.png")}, keep_text=300)
            except Exception as exc:
                print(f"KEY_WARN {exc}")


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except BaseException as exc:
        print(f"DRIVER_ERROR {type(exc).__name__}: {exc}", file=sys.stderr)
        traceback.print_exc()
        sys.exit(1)
