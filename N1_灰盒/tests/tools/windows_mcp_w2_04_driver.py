"""W2-04 真实桌面取证：用官方 Windows-MCP 走 8 页导航与地图跨页状态保留。

前置：先用 Godot 启动 N1 工程（本脚本只定位已显示的“天意纪 N1 灰盒”窗口，不自行启动/结束进程）。
覆盖：
- 默认打开 map，截默认地图页；
- 真实点击左侧导航依次到 7 个非地图页并逐页截图（共 8 页）；
- 设置页点击占位区域并发送真实键盘字母 a/b/c，验证页面无可输入控件（无可见变化）；
- 回地图页点击“雍邑”实体打开详情卡、关闭“标注”层、滚轮放大到 2×；
- 切到政务/官员页后再切回地图：详情卡、选中、2× 相机、标注层关闭状态都在；
- 点“清除选择”按钮取消选中后截图。
- 真实键盘 Tab/Space 与 Tab/Enter 切换导航（验证键盘可操作，不只鼠标）。

仅注入真实鼠标/键盘事件；不触碰规则、存档或网络。截图后续由外部裁成 960×540 纯游戏窗口。
运行：
  ...\\toolchain\\0.9.1\\windows-mcp\\Scripts\\python.exe tests/tools/windows_mcp_w2_04_driver.py
"""
import asyncio
import ctypes
from ctypes import wintypes
import os
import sys
from pathlib import Path

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

WMCP_EXE = r"C:\Users\tez\.dsh\dsh-windows-mcp\toolchain\0.9.1\windows-mcp\Scripts\windows-mcp.exe"
TITLE_PART = "天意纪 N1 灰盒"
EVIDENCE = (
    Path(__file__).resolve().parents[2]
    / "docs"
    / "W2_2D灰盒地图与只读界面"
    / "steps"
    / "W2-04_只读主界面骨架"
    / "evidence"
)

NAV_CENTERS = {
    "overview": (104, 153),
    "map": (104, 202),
    "granary": (104, 251),
    "finance": (104, 300),
    "officials": (104, 349),
    "council": (104, 398),
    "history": (104, 447),
    "settings": (104, 496),
}
TOWN_QIN = (280, 349)       # 雍邑（占位），1× 时位于地图左侧，无遮挡
LABELS_CHECK = (962, 407)   # 图例“标注”复选框中心
MAP_CENTER = (744, 397)     # W2-04 嵌入地图视口中心（用于 2× 滚轮锚点）
CLEAR_BTN = (579, 538)      # 详情卡“清除选择”按钮中心（选中后出现）


def dpi_aware() -> None:
    try:
        ctypes.windll.shcore.SetProcessDpiAwareness(2)
    except Exception:
        try:
            ctypes.windll.user32.SetProcessDPIAware()
        except Exception:
            pass


def find_game_rect() -> tuple[int, int, int, int] | None:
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


async def call(session: ClientSession, name: str, arguments: dict, keep_text: int = 120):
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
            await call(session, "DisplayInventory", {}, keep_text=80)
            geom = find_game_rect()
            if geom is None:
                raise RuntimeError("未找到标题包含“天意纪 N1 灰盒”的可见窗口；请先启动 N1 工程。")
            ox, oy, cw, ch = geom
            print(f"CLIENT_GEOM origin=({ox},{oy}) size=({cw},{ch})")
            if (cw, ch) != (1280, 720):
                raise RuntimeError(f"预期客户区 1280×720，实际 {cw}×{ch}")

            def P(page: tuple[int, int]) -> list[int]:
                return [ox + page[0], oy + page[1]]

            async def move(page: tuple[int, int], wait: float = 0.35) -> None:
                await call(session, "Move", {"loc": P(page)})
                await asyncio.sleep(wait)

            async def click(page: tuple[int, int], wait: float = 0.5) -> None:
                await call(session, "Click", {"loc": P(page), "button": "left", "clicks": 1})
                await asyncio.sleep(wait)

            async def scroll(page: tuple[int, int], direction: str, wait: float = 0.6) -> None:
                await call(session, "Scroll", {"loc": P(page), "direction": direction, "wheel_times": 1})
                await asyncio.sleep(wait)

            async def shortcut(key: str, wait: float = 0.3) -> None:
                await call(session, "Shortcut", {"shortcut": key})
                await asyncio.sleep(wait)

            async def shot(name: str) -> None:
                path = EVIDENCE / name
                if path.exists():
                    path.unlink()
                await asyncio.sleep(0.45)
                await call(session, "Screenshot", {"use_annotation": False, "save_path": str(path)}, keep_text=80)

            # 01 默认地图页。
            await shot("w2_04_wmcp_01_default_map.png")

            # 02–08 真实点击左侧导航到每个非地图页（按 01..08 顺序，不经过地图中间态截图）。
            page_shots = [
                ("overview", "w2_04_wmcp_02_overview.png"),
                ("granary", "w2_04_wmcp_03_granary.png"),
                ("finance", "w2_04_wmcp_04_finance.png"),
                ("officials", "w2_04_wmcp_05_officials.png"),
                ("council", "w2_04_wmcp_06_council.png"),
                ("history", "w2_04_wmcp_07_history.png"),
                ("settings", "w2_04_wmcp_08_settings.png"),
            ]
            for pid, name in page_shots:
                await click(NAV_CENTERS[pid])
                await shot(name)

            # 设置页只读：点击两张占位卡区域并发送真实键盘字母，不应出现输入变化/可聚焦输入框。
            await click((500, 310), 0.25)
            await shortcut("a")
            await shortcut("b")
            await shortcut("c")
            await shot("w2_04_wmcp_09_settings_after_typing.png")

            # 回地图：点“雍邑”打开详情卡。
            await click(NAV_CENTERS["map"])
            await move(TOWN_QIN, 0.3)
            await click(TOWN_QIN)
            await shot("w2_04_wmcp_10_map_selected_town_qin.png")

            # 关闭“标注”层并在地图中心滚轮放大到 2×。
            await click(LABELS_CHECK)
            await move(MAP_CENTER, 0.3)
            await scroll(MAP_CENTER, "up")
            await shot("w2_04_wmcp_11_map_zoomed2_labels_off.png")

            # 切到“官员”页再切回地图：旧地图页隐藏后状态必须保留。
            await click(NAV_CENTERS["officials"])
            await shot("w2_04_wmcp_12_officials_after_map.png")
            await click(NAV_CENTERS["map"])
            await shot("w2_04_wmcp_13_map_restored_selection_zoom2.png")

            # 点击详情卡的“清除选择”按钮：只清选中/详情卡，不影响相机/图层；随后截图。
            await click(CLEAR_BTN)
            await shot("w2_04_wmcp_14_map_cleared.png")

            # 真实键盘：点击当前地图导航使其获得焦点 → Tab 到下一个（粮仓）→ Space 激活；
            # 再 Tab 到财政 → Enter 激活。截图由当前高亮页验证。
            await click(NAV_CENTERS["map"])
            await shortcut("tab")
            await shortcut("space")
            await shot("w2_04_wmcp_15_key_tab_space_granary.png")
            await shortcut("tab")
            await shortcut("enter")
            await shot("w2_04_wmcp_16_key_tab_enter_finance.png")

            # 回地图页，保持客户端在默认地图上结束。
            await click(NAV_CENTERS["map"])
            print("DRIVER_DONE 16 screenshots saved")


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except Exception as exc:
        print(f"DRIVER_ERROR: {exc}", file=sys.stderr)
        raise
