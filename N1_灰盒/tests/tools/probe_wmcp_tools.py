"""List tools exposed by the locally installed Windows-MCP server (stdio)."""
import asyncio
import json
import os

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

WMCP_EXE = r"C:\Users\tez\.dsh\dsh-windows-mcp\toolchain\0.9.1\windows-mcp\Scripts\windows-mcp.exe"


async def main() -> None:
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
            tools = await session.list_tools()
            for tool in tools.tools:
                schema = tool.input_schema or {}
                props = schema.get("properties", {})
                required = schema.get("required", [])
                print(f"{tool.name}: {tool.description.splitlines()[0] if tool.description else ''}")
                print("  required=" + ",".join(required))
                for key, meta in props.items():
                    print(f"  - {key}: {meta.get('type', meta.get('anyOf', ''))} {meta.get('description', '')[:110]}")


if __name__ == "__main__":
    asyncio.run(main())
