#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
S06 最小 AI 国君 —— 场景化 mock OpenAI/LM Studio 服务器（无真实网络依赖）。
用法：
  python mock_openai.py --port 18765
端点：
  GET  /health                     → {"status":"ok"}（就绪探测）
  GET  /__reset                    → 复位调用计数与场景
  GET  /__set_scenario?name=<S>    → 切换场景，返回 {"scenario": S}
  GET  /__call_count               → {"count": N}
  POST /v1/chat/completions        → 按当前场景返回 OpenAI 兼容 tool_calls 响应
场景（name）：
  tax          提交 tax_policy_set → end_period（正常路径·税政）
  budget       提交 budget_amend → end_period（正常路径·预算）
  official     提交 official_appoint → end_period（正常路径·官员）
  single_batch 单轮同时 submit_intent + end_period（正常路径·合并）
  bad_json     返回 200 + 非法 JSON（坏 JSON）
  unknown_tool 返回未知工具调用（evil_tool）
  illegal_kind submit_intent kind=set_state（越界 kind）
  bad_payload  submit_intent kind=budget_amend payload={}（非法参数）
  error500     HTTP 500（模型不可用）
  timeout      sleep 30s 再响应（客户端先超时）
  endless      永远只返回 observe_state（触发客户端 STEP_LIMIT）
  dream        S07：返回纯文本国君回应（choices[0].message.content），供托梦密谈状态机调用
"""
import argparse
import json
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

STATE = {"scenario": "tax", "count": 0}


def tc(name, args):
    return {"id": "call_%d" % (STATE["count"] + 1), "type": "function",
            "function": {"name": name, "arguments": json.dumps(args, ensure_ascii=False)}}


def submit(kind, payload, reason):
    return tc("submit_intent", {"kind": kind, "payload": payload, "reason": reason})


def end_period():
    return tc("end_period", {
        "goals": "量入为出，稳定国计民生",
        "judgment": "国势平稳，按规则施政",
        "tradeoffs": "在增收与民困之间权衡",
        "mood": "审慎",
        "next_plan": "继续观察下季国势",
    })


def observe():
    return tc("observe_state", {})


# 每个场景：一批次 = 一次响应里的 tool_calls 列表；索引超出后统一回 end_period
BATCHES = {
    "tax": [
        [submit("tax_policy_set", {"client_key": "mock_policy", "poll_per_adult_qian": 2, "household_qian": 8}, "与民休息，轻徭薄赋")],
        [end_period()],
    ],
    "budget": [
        [submit("budget_amend", {"region_id": "qin_qixi", "category": "ritual", "amount_qian": 50, "client_key": "mock_budget"}, "追加祭祀预算以安民心")],
        [end_period()],
    ],
    "official": [
        [submit("official_appoint", {"official_id": "o_zhangzhi", "office_id": "finance_minister", "client_key": "mock_appoint"}, "任用理财能臣掌治粟内史")],
        [end_period()],
    ],
    "single_batch": [
        [submit("tax_policy_set", {"client_key": "mock_policy", "poll_per_adult_qian": 2, "household_qian": 8}, "与民休息，轻徭薄赋"), end_period()],
    ],
    "unknown_tool": [
        [tc("evil_tool", {"x": 1})],
    ],
    "illegal_kind": [
        [submit("set_state", {"treasury_cash_qian": 999999}, "直接改国库")],
    ],
    "bad_payload": [
        [submit("budget_amend", {"region_id": "qin_qixi"}, "缺必填字段的预算载荷")],
    ],
    "empty_payload": [
        [submit("budget_amend", {}, "空载荷")],
    ],
    "observe_flood": [
        [observe(), observe(), observe(), observe(), observe(), observe(), observe()],
    ],
    "bad_json": [],
    "error500": [],
    "timeout": [],
    "endless": None,  # 特殊：永远 observe_state
    "dream": None,  # 特殊：S07 托梦密谈——返回纯文本 content 作为国君回应
}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def _send(self, status, obj, raw=None):
        body = raw if raw is not None else json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/health":
            self._send(200, {"status": "ok"})
        elif path == "/__reset":
            STATE["scenario"] = "tax"
            STATE["count"] = 0
            self._send(200, {"reset": True})
        elif path == "/__set_scenario":
            import urllib.parse as up
            q = up.parse_qs(up.urlsplit(self.path).query)
            name = q.get("name", ["tax"])[0]
            if name not in BATCHES:
                self._send(400, {"error": "unknown scenario", "name": name})
                return
            STATE["scenario"] = name
            STATE["count"] = 0
            self._send(200, {"scenario": name})
        elif path == "/__call_count":
            self._send(200, {"count": STATE["count"]})
        else:
            self._send(404, {"error": "not found", "path": path})

    def do_POST(self):
        if self.path.split("?")[0] != "/v1/chat/completions":
            self._send(404, {"error": "not found"})
            return
        # 读取请求体（不解析，mock 不需要）
        length = int(self.headers.get("Content-Length", "0"))
        if length:
            self.rfile.read(length)
        STATE["count"] += 1
        scenario = STATE["scenario"]
        if scenario == "bad_json":
            self._send(200, None, raw=b"this is not json {{{")
            return
        if scenario == "error500":
            self._send(500, {"error": {"message": "mock internal error", "type": "server_error"}})
            return
        if scenario == "timeout":
            time.sleep(30)
            self._send(200, _resp([end_period()]))
            return
        if scenario == "endless":
            self._send(200, _resp([observe()]))
            return
        if scenario == "dream":
            self._send(200, _text_resp("寡人闻天命之言，不敢轻慢。愿以德承之，再示一段。"))
            return
        batches = BATCHES.get(scenario, [[end_period()]])
        idx = STATE["count"] - 1
        if idx < len(batches):
            calls = batches[idx]
        else:
            calls = [end_period()]
        self._send(200, _resp(calls))


def _resp(tool_calls):
    return {
        "id": "chatcmpl-mock",
        "object": "chat.completion",
        "created": int(time.time()),
        "model": "mock",
        "choices": [{
            "index": 0,
            "message": {"role": "assistant", "content": None, "tool_calls": tool_calls},
            "finish_reason": "tool_calls",
        }],
        "usage": {"prompt_tokens": 1, "completion_tokens": 1, "total_tokens": 2},
    }


def _text_resp(content):
    return {
        "id": "chatcmpl-mock-dream",
        "object": "chat.completion",
        "created": int(time.time()),
        "model": "mock",
        "choices": [{
            "index": 0,
            "message": {"role": "assistant", "content": content},
            "finish_reason": "stop",
        }],
        "usage": {"prompt_tokens": 1, "completion_tokens": 1, "total_tokens": 2},
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=18765)
    ap.add_argument("--host", default="127.0.0.1")
    args = ap.parse_args()
    srv = ThreadingHTTPServer((args.host, args.port), Handler)
    print("MOCK_OPENAI_READY port=%d" % args.port, flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
