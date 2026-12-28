"""W2-03 真实桌面交互证据：用官方 Windows-MCP 操作 W2-03 只读地图页。

覆盖（至少）：
- hover 田野 → click 打开详情卡
- 卡片内点击/拖拽不穿透；空白点击清除；Esc 清除
- 依次点击 town / project / official / army / convoy 五类 + 上面的 field（共 6 类）
- 图例点击不误选地图；关闭聚落层后点击原位置不再命中；重开后命中
- 已选实体所在层关闭：详情卡保留 + 隐藏提示 + 高亮收起；重开后恢复
- 在 town 标记上滚轮 1×→2×→3× 并点击同一点，命中同一实体
- QA P1 回归：选中 town 后 2× 平移，使实体出现在卡片左缘外极近处；悬停命中时
  tooltip 不得压住卡片标题/类别（无安全位置则隐藏）

仅注入真实鼠标/键盘事件；不触碰规则、存档或网络。
用 dsh-windows-mcp 自带 Python 运行：
  ...\\toolchain\\0.9.1\\windows-mcp\\Scripts\\python.exe windows_mcp_w2_03_driver.py
截图由外部按 960×540 裁成纯游戏窗口后入 evidence。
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
EVIDENCE = (
    Path(__file__).resolve().parents[2]
    / "docs"
    / "W2_2D灰盒地图与只读界面"
    / "steps"
    / "W2-03_点选与悬停只读详情"
    / "evidence"
)

# 页面坐标（1280×720 客户区，W2-03 布局实测）：
# MapHost pos=(33,101) size=(1214,556)，默认中心 (896,512) zoom=1。
FIELD = (528, 587)       # field_chu_01，economy 层
TOWN = (720, 203)        # town_jin，settlements 层
PROJECT = (528, 267)     # project_academy，projects 层
OFFICIAL = (720, 235)    # official_situ，settlements 层
ARMY = (816, 235)        # army_north，military 层
CONVOY = (304, 427)      # convoy_wei，flows 层
BLANK = (866, 501)       # 地图内空地（不在实体 12px 命中半径内、不在叠层/卡片下）
CARD_CLICK = (200, 300)  # 卡片内部（默认卡片 rect ≈ 47..435, 115..500）
CARD_DRAG_FROM = (230, 240)
CARD_DRAG_TO = (285, 290)

# 图例 CheckBox 的实测中心（MapPreviewScreen，1280×720）。
CHECK_SETTLEMENTS = (1002, 251)  # 聚落
CHECK_LABELS = (942, 326)        # 标注（备用定位）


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


async def call(session: ClientSession, name: str, arguments: dict, keep_text: int = 180):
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
            await call(session, "DisplayInventory", {}, keep_text=100)
            geom = find_game_client_rect()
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

            async def click(page: tuple[int, int], wait: float = 0.45) -> None:
                await call(session, "Click", {"loc": P(page), "button": "left", "clicks": 1})
                await asyncio.sleep(wait)

            async def scroll(page: tuple[int, int], direction: str, wait: float = 0.6) -> None:
                await call(session, "Scroll", {"loc": P(page), "direction": direction, "wheel_times": 1})
                await asyncio.sleep(wait)

            async def press_esc(wait: float = 0.5) -> None:
                await call(session, "Shortcut", {"shortcut": "esc"})
                await asyncio.sleep(wait)

            async def shot(name: str) -> None:
                path = EVIDENCE / name
                if path.exists():
                    path.unlink()
                await asyncio.sleep(0.45)
                await call(session, "Screenshot", {"use_annotation": False, "save_path": str(path)}, keep_text=100)

            # 01 hover：悬停田野，只应出现 tooltip、不选中。
            await move(FIELD, 0.6)
            await shot("w2_03_wmcp_01_hover_field.png")

            # 02 点击打开田野详情卡。
            await click(FIELD)
            await shot("w2_03_wmcp_02_detail_field.png")

            # 03 卡片内部点击 + 拖拽，不得穿透到地图（不清选中、不移动镜头、不新选）。
            await click(CARD_CLICK)
            await call(
                session,
                "Move",
                {"from_loc": P(CARD_DRAG_FROM), "loc": P(CARD_DRAG_TO), "drag": True, "duration": 0.6},
            )
            await asyncio.sleep(0.55)
            await shot("w2_03_wmcp_03_card_inside_click_drag.png")

            # 04 地图空地点：清除选择。
            await click(BLANK)
            await shot("w2_03_wmcp_04_blank_click_cleared.png")

            # 05–08 连续点击不同实体（卡片已开时，后续目标都在卡片外）。
            await click(TOWN)
            await shot("w2_03_wmcp_05_detail_town.png")
            await click(PROJECT)
            await shot("w2_03_wmcp_06_detail_project.png")
            await click(OFFICIAL)
            await shot("w2_03_wmcp_07_detail_official.png")
            await click(ARMY)
            await shot("w2_03_wmcp_08_detail_army.png")

            # 09 convoy 的目标点会被卡片挡住：先空白清除，再从无卡片状态点击 convoy。
            await click(BLANK)
            await click(CONVOY)
            await shot("w2_03_wmcp_09_detail_convoy.png")

            # 10 Esc 清除。
            await press_esc(0.6)
            await shot("w2_03_wmcp_10_esc_cleared.png")

            # 11 关闭聚落层，再点击 town 原位置：不应命中任何实体。
            await click(CHECK_SETTLEMENTS)
            await move(TOWN, 0.25)
            await click(TOWN)
            await shot("w2_03_wmcp_11_layer_off_click_no_selection.png")

            # 12 重开聚落层 → 点击 town → 命中并显示详情。
            await click(CHECK_SETTLEMENTS)
            await click(TOWN)
            await shot("w2_03_wmcp_12_layer_on_select_town.png")

            # 13 已选 town 时关闭聚落层：详情卡应保留 + 隐藏提示 + 高亮收起。
            await click(CHECK_SETTLEMENTS)
            await shot("w2_03_wmcp_13_selected_layer_off_card_kept.png")

            # 14 重开聚落层：高亮与详情恢复正常。
            await click(CHECK_SETTLEMENTS)
            await shot("w2_03_wmcp_14_selected_layer_on_restored.png")

            # 清掉选中，便于 2×/3× 命中同一实体测试；用空地点击让焦点回到地图。
            await click(BLANK)
            await move(TOWN, 0.3)

            # 15 滚轮上滚一档 1×→2×（在 town 标记上做锚点），点击同一点仍是 town。
            await scroll(TOWN, "up")
            await click(TOWN)
            await shot("w2_03_wmcp_15_zoom2_same_town.png")

            # 16 再上滚一档 2×→3×，同一点点击仍是 town。
            await scroll(TOWN, "up")
            await click(TOWN)
            await shot("w2_03_wmcp_16_zoom3_same_town.png")

            # 收尾：回 1× 并清除选择（不改变任何规则/存档）。
            await scroll(TOWN, "down")
            await scroll(TOWN, "down")
            await click(BLANK)
            await shot("w2_03_wmcp_17_final_cleared.png")

            # 18 QA P1 回归（qa-w2-03 首轮 FAIL 的精确场景）：选中 town → 2× →
            # 两次平移让 pasture_mid 出现在卡片左缘外约 4px；真实鼠标悬停该点。
            # 修复后 tooltip 必须避开卡片/图例（四向都无位时隐藏），不能盖住标题/类别。
            await click(TOWN)
            await move((640, 379), 0.3)
            await scroll((640, 379), "up")
            await call(session, "Move", {"from_loc": P((733, 501)), "loc": P((755, 201)), "drag": True, "duration": 0.6})
            await asyncio.sleep(0.5)
            await call(session, "Move", {"from_loc": P((733, 501)), "loc": P((733, 201)), "drag": True, "duration": 0.6})
            await asyncio.sleep(0.5)
            await move((43, 131), 0.8)
            await shot("w2_03_wmcp_18_p1_near_card_hover.png")
            print("DRIVER_DONE 18 screenshots saved")


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except BaseException as exc:
        print(f"DRIVER_ERROR {type(exc).__name__}: {exc}", file=sys.stderr)
        traceback.print_exc()
        sys.exit(1)
