"""W2-02 真实桌面交互证据：用 Windows-MCP 鼠标点击图例里的图层复选框。

前置：N1 游戏窗口已启动并停在 W2-02 预览页。只操作只读 UI 开关，不碰规则/存档。
用 dsh-windows-mcp 自带 Python 运行：
  ...\\toolchain\\0.9.1\\windows-mcp\\Scripts\\python.exe windows_mcp_w2_02_driver.py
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


async def call(session: ClientSession, name: str, arguments: dict, keep_text: int = 350):
    result = await session.call_tool(name, arguments)
    texts = []
    for item in (result.content or []):
        if getattr(item, "type", None) == "text":
            texts.append(getattr(item, "text", ""))
    text = "\n".join(texts)
    print(f"--- {name} {arguments} isError={bool(result.is_error)} ---")
    if text:
        print(text[:keep_text])
    if result.is_error:
        raise RuntimeError(f"{name} failed: {text[:500]}")
    return text


async def main() -> None:
    dpi_aware()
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
            await call(session, "DisplayInventory", {}, keep_text=100)
            geom = find_game_client_rect()
            if geom is None:
                raise RuntimeError("未找到标题包含“天意纪 N1 灰盒”的可见窗口；请先启动 N1 工程。")
            ox, oy, cw, ch = geom
            print(f"CLIENT_GEOM origin=({ox},{oy}) size=({cw},{ch})")
            if (cw, ch) != (1280, 720):
                print(f"WARN expected client 1280x720, got {cw}x{ch}")

            def P(page_x: int, page_y: int) -> list[int]:
                return [ox + page_x, oy + page_y]

            async def shot(name: str) -> None:
                await asyncio.sleep(0.6)
                await call(session, "Screenshot", {"use_annotation": False, "save_path": str(EVIDENCE / name)}, keep_text=120)

            await call(session, "Move", {"loc": P(700, 520)})
            await shot("w2_02_wmcp_01_before.png")

            # 水系复选框中心（页面坐标 1280×720 下约 x=994,y=198）；点击后应取消勾选、河带消失。
            await call(session, "Click", {"loc": P(994, 198), "button": "left", "clicks": 1})
            await asyncio.sleep(0.4)
            await shot("w2_02_wmcp_02_water_off.png")

            # 标注复选框中心（约 x=928,y=326）；点击后应取消勾选、文字标签消失。
            await call(session, "Click", {"loc": P(928, 327), "button": "left", "clicks": 1})
            await asyncio.sleep(0.4)
            await shot("w2_02_wmcp_03_water_labels_off.png")

            # 恢复两个开关。
            await call(session, "Click", {"loc": P(994, 198), "button": "left", "clicks": 1})
            await asyncio.sleep(0.3)
            await call(session, "Click", {"loc": P(928, 327), "button": "left", "clicks": 1})
            await asyncio.sleep(0.4)
            await shot("w2_02_wmcp_04_restored.png")


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except BaseException as exc:
        print(f"DRIVER_ERROR {type(exc).__name__}: {exc}", file=sys.stderr)
        traceback.print_exc()
        sys.exit(1)
