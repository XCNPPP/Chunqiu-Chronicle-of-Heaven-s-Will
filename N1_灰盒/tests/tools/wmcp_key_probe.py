"""Follow-up keyboard probe for the W2-01 map preview window (Windows-MCP only)."""
import asyncio
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import windows_mcp_driver as d

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client


async def main() -> None:
    d.dpi_aware()
    d.EVIDENCE.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    env["ANONYMIZED_TELEMETRY"] = "false"
    env["WINDOWS_MCP_DISABLE_FLASH"] = "1"
    env["WINDOWS_MCP_SCREENSHOT_SCALE"] = "0.75"
    params = StdioServerParameters(
        command=d.WMCP_EXE,
        args=["serve", "--exclude-tools", "App,PowerShell,FileSystem"],
        env=env,
    )
    async with stdio_client(params) as (read, write):
        async with ClientSession(read, write) as session:
            await session.initialize()
            geom = d.find_game_client_rect()
            if geom is None:
                raise RuntimeError("game window not found")
            ox, oy, cw, ch = geom

            def P(local_x: int, local_y: int) -> list[int]:
                return [ox + local_x, oy + local_y]

            await d.call(session, "Snapshot", {"use_vision": False, "use_ui_tree": False})
            await d.call(session, "Click", {"loc": P(700, 420), "button": "left", "clicks": 1})
            await asyncio.sleep(0.4)
            await d.call(session, "Screenshot", {"use_annotation": False, "save_path": str(d.EVIDENCE / "wmcp_key_00_focus.png")}, keep_text=300)
            for idx, shortcut in enumerate(["w", "W", "up", "left"], start=1):
                try:
                    await d.call(session, "Shortcut", {"shortcut": shortcut})
                    await asyncio.sleep(0.7)
                    await d.call(session, "Screenshot", {"use_annotation": False, "save_path": str(d.EVIDENCE / f"wmcp_key_0{idx}_{shortcut}.png")}, keep_text=300)
                except Exception as exc:
                    print(f"KEY_WARN {shortcut}: {exc}")


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except BaseException as exc:
        print(f"PROBE_ERROR {type(exc).__name__}: {exc}", file=sys.stderr)
        sys.exit(1)
