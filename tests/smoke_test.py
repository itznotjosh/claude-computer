"""Drive the claude-computer MCP server like Claude would, and check each tool."""
import asyncio
import base64
import json
import sys

from mcp import ClientSession
from mcp.client.streamable_http import streamablehttp_client

URL = sys.argv[1]
OUT = "."


def summarize(res):
    parts = []
    for c in res.content:
        if c.type == "text":
            parts.append(c.text[:200])
        elif c.type == "image":
            parts.append(f"<image {c.mimeType} {len(base64.b64decode(c.data))} bytes>")
    return ("ERROR " if res.isError else "") + " | ".join(parts)


def save(res, name):
    for c in res.content:
        if c.type == "image":
            open(f"{OUT}/{name}", "wb").write(base64.b64decode(c.data))


async def main():
    async with streamablehttp_client(URL) as (r, w, _):
        async with ClientSession(r, w) as s:
            init = await s.initialize()
            print("server:", init.serverInfo.name)
            tools = await s.list_tools()
            print("tools:", ", ".join(t.name for t in tools.tools))

            res = await s.call_tool("screenshot", {})
            print("screenshot:", summarize(res)); save(res, "1_screen.jpg")
            res = await s.call_tool("click", {"x": 300, "y": 250})
            print("click:", summarize(res))
            res = await s.call_tool("type_text", {"text": "echo hello from claude > ~/hello.txt; ls ~/Downloads 2>/dev/null; echo typed-ok", "submit": True})
            print("type:", summarize(res)); save(res, "2_typed.jpg")
            res = await s.call_tool("press_key", {"keys": "ctrl+l"})
            print("key:", summarize(res))
            res = await s.call_tool("run_shell", {"command": "cat ~/hello.txt"})
            print("shell:", summarize(res))
            res = await s.call_tool("put_file", {"path": "Documents/resume.txt", "content_base64": base64.b64encode(b"resume").decode()})
            print("put_file:", summarize(res))
            res = await s.call_tool("get_file", {"path": "Documents/resume.txt"})
            print("get_file:", json.loads(res.content[0].text)["bytes"], "bytes")
            res = await s.call_tool("scroll", {"direction": "up", "amount": 2, "x": 400, "y": 300})
            print("scroll:", summarize(res))
            res = await s.call_tool("drag", {"x1": 150, "y1": 120, "x2": 500, "y2": 140})
            print("drag:", summarize(res))
            res = await s.call_tool("zoom", {"x0": 100, "y0": 100, "x1": 600, "y1": 300})
            print("zoom:", summarize(res)); save(res, "3_zoom.jpg")
            res = await s.call_tool("click", {"x": 5000, "y": 10})
            print("offscreen click:", summarize(res))
            res = await s.call_tool("wait", {"seconds": 1})
            print("wait:", summarize(res))
            res = await s.call_tool("list_tasks", {})
            print("list_tasks:", summarize(res))


asyncio.run(main())
