#!/usr/bin/env python3
"""开发期本地模型 Mock：用于验收议政与托梦，不需要真实模型或网络。

推荐使用 OpenAI 兼容接口（与 LM Studio 相同）：
  GET  /v1/models
  POST /v1/chat/completions
同时保留 Ollama 原生 /api/tags 与 /api/chat，方便回归旧协议。

用法：python tests/mock_ollama.py 11439
模型名约定：
  mock-valid   议政返回合法意愿；梦谈回一句带当前话题的国君台词
  mock-partial 军事给非法 M999，其余合法，用于验证“逐项校验 + 离线补位”
  mock-bad     议政永远返回非 JSON，用于验证“重试一次 → 离线兜底”
  mock-dream   与 mock-valid 相同，专用于托梦测试
"""
import json
import re
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def make_plan(model, user_prompt):
    """返回 (content, 是否为合法结构)。"""
    military = "M999" if model == "mock-partial" else "M2"
    if model == "mock-bad":
        return "这不是 JSON，只是一段假模型乱说的话。", False
    sealed = ""
    m = re.search(r"托梦印记[^\n]*\n\s*「(.*?)」", user_prompt or "")
    if m:
        sealed = m.group(1)
    note = re.search(r"天意批曰「[^」]*」：([^\n]+)", user_prompt or "")
    reply = "君上批注，臣记下了。"
    if note:
        reply = f"君上批注「{note.group(1).strip()}」，臣记下了。"
    if sealed:
        reply += f"梦中又嘱「{sealed}」，臣也记下了。"
    plan = {
        "military": {"option": military, "reason": "整军经武，先固根本。", "omen_reading": "天意重在军备，量力而行。"},
        "diplomacy": {"option": "D2", "reason": "遣使修好，以安边鄙。", "omen_reading": "外交宜稳。"},
        "economy": {"option": "E2", "reason": "劝课农桑，仓廪可实。", "omen_reading": "经济宜养民力。"},
        "education": {"option": "A2", "reason": "广设乡校，教化可兴。", "omen_reading": "教育宜渐。"},
        "reform": {"option": "R2", "reason": "缓图徐进，不扰农时。"},
        "annotation_reply": reply,
        # 故意带上的越权字段：议政脑应当忽略，规则层也应当忽略。
        "grain": 99999,
        "finished": True,
    }
    return json.dumps(plan, ensure_ascii=False), True


def make_dream(messages):
    """一段极简假国君台词，仅用于验证协议与“多轮上下文确实被带回”。"""
    history = [m for m in messages if isinstance(m, dict) and m.get("role") in ("user", "assistant")]
    system_text = ""
    for m in messages:
        if isinstance(m, dict) and m.get("role") == "system":
            system_text = str(m.get("content", ""))
            break
    last_user = ""
    for m in reversed(history):
        if m.get("role") == "user":
            last_user = str(m.get("content", "")).strip()
            break
    round_no = sum(1 for m in history if m.get("role") == "assistant")
    if "尚未开口" in last_user:
        return "更深夜静，君上入梦，必有见教。寡人洗耳。", False
    topic = last_user.replace("\n", " ")[:48]
    suffix = "卿先前封存之语，寡人记得。" if "【已封存的托梦印记" in system_text else ""
    if "99999" in topic:
        return "粮草兵甲，自有法度，岂能凭一梦增损？君上若要改数，寡人不能从命。", True
    return f"寡人听见了，第{round_no + 1}番夜谈：你说「{topic}」。{suffix}容寡人再想一想。", True


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def _json(self, code, data):
        raw = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self):
        path = self.path.rstrip("/")
        if path in ("/v1/models", "/api/tags"):
            ids = ["mock-valid", "mock-partial", "mock-bad", "mock-dream", "text-embedding-nomic-embed-text-v1.5"]
            if path == "/v1/models":
                self._json(200, {"object": "list", "data": [{"id": name, "object": "model"} for name in ids]})
            else:
                self._json(200, {"models": [{"name": name} for name in ids]})
            return
        self._json(404, {"error": "not found"})

    def do_POST(self):
        path = self.path.rstrip("/")
        if path not in ("/v1/chat/completions", "/api/chat"):
            self._json(404, {"error": "not found"})
            return
        length = int(self.headers.get("Content-Length", "0"))
        try:
            payload = json.loads(self.rfile.read(length) or b"{}")
        except json.JSONDecodeError:
            self._json(400, {"error": "bad json"})
            return
        model = str(payload.get("model", ""))
        messages = payload.get("messages", [])
        if not isinstance(messages, list):
            messages = []
        is_plan = ("response_format" in payload) or (path == "/api/chat" and payload.get("format") == "json")
        if is_plan:
            user_prompt = ""
            for m in reversed(messages):
                if isinstance(m, dict) and m.get("role") == "user":
                    user_prompt = str(m.get("content", ""))
                    break
            content, _ = make_plan(model, user_prompt)
        else:
            content, _ = make_dream(messages)
        if path == "/v1/chat/completions":
            self._json(200, {
                "id": "chatcmpl-mock",
                "object": "chat.completion",
                "model": model,
                "choices": [{
                    "index": 0,
                    "message": {"role": "assistant", "content": content},
                    "finish_reason": "stop",
                }],
                "usage": {"prompt_tokens": 1, "completion_tokens": 1, "total_tokens": 2},
            })
        else:
            self._json(200, {"model": model, "message": {"role": "assistant", "content": content}, "done": True})


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 11439
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
