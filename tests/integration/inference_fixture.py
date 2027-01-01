#!/usr/bin/env python3
"""Loopback-only OpenAI-compatible SSE fixture for disposable Host homes."""
from __future__ import annotations

import json
import os
from http.server import BaseHTTPRequestHandler
from pathlib import Path
import secrets
import threading

from loopback_server import LoopbackServer


class InferenceFixture:
    """Small in-memory streaming model server for local integration tests.

    Each label gets a distinct API key in its ``model-provider.json``. The key
    identifies which test Host sent a request without exposing a real service.
    """

    def __init__(self) -> None:
        self._lock = threading.RLock()
        self.hold_next = False
        self.release = threading.Event()
        # This barrier makes a serial implementation fail the collaboration
        # smoke test, even on very fast machines.
        self.parallel = threading.Barrier(2, timeout=45)
        self._key_by_label: dict[str, str] = {}
        self._label_by_key: dict[str, str] = {}
        self._counts: dict[str, int] = {}
        self._last_texts: dict[str, list[str]] = {}
        self._history: dict[str, list[list[str]]] = {}
        self._parameters: dict[str, list[tuple[str, float, int]]] = {}
        self._server: LoopbackServer | None = None
        self._thread: threading.Thread | None = None

    def __enter__(self) -> "InferenceFixture":
        fixture = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *_args: object) -> None:
                pass

            def _json(self, body: object, status: int) -> None:
                payload = json.dumps(body).encode("utf-8")
                self.send_response(status)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

            def _chunk(self, data: bytes) -> None:
                self.wfile.write(f"{len(data):x}\r\n".encode("ascii"))
                self.wfile.write(data)
                self.wfile.write(b"\r\n")
                self.wfile.flush()

            def do_POST(self) -> None:
                if self.path != "/v1/chat/completions":
                    return self._json({"error": {"message": "not found"}}, 404)
                auth = self.headers.get("Authorization", "")
                key = auth[7:] if auth.startswith("Bearer ") else ""
                with fixture._lock:
                    label = fixture._label_by_key.get(key)
                if label is None:
                    return self._json({"error": {"message": "invalid fixture API key"}}, 401)

                try:
                    length = int(self.headers.get("Content-Length", "0"))
                    request = json.loads(self.rfile.read(length))
                except (ValueError, TypeError, json.JSONDecodeError):
                    return self._json({"error": {"message": "invalid JSON body"}}, 400)
                if not isinstance(request, dict) or request.get("stream") is not True:
                    return self._json({"error": {"message": "stream=true is required"}}, 400)

                messages = request.get("messages", [])
                texts = [message["content"] for message in messages
                         if isinstance(message, dict) and isinstance(message.get("content"), str)] \
                    if isinstance(messages, list) else []
                with fixture._lock:
                    count = fixture._counts.get(label, 0) + 1
                    fixture._counts[label] = count
                    fixture._last_texts[label] = texts
                    fixture._history.setdefault(label, []).append(list(texts))
                    fixture._parameters.setdefault(label, []).append((
                        str(request.get("model")), round(float(request.get("temperature", -1)), 2),
                        int(request.get("max_tokens", 0))))
                    block = fixture.hold_next
                    fixture.hold_next = False

                answer = f"{label} · 第 {count} 次回复"
                if any("现在只生成简短的中文交互表单" in text for text in texts):
                    answer = json.dumps({
                        "title": "呈现方式",
                        "description": "选择本次成果的呈现方式。",
                        "fields": [{
                            "kind": "single",
                            "label": "提问偏好",
                            "options": ["简短摘要", "详细要点"],
                            "required": True,
                        }],
                        "actions": ["使用这个偏好"],
                    }, ensure_ascii=False)
                elif any("你负责群内分工。" in text for text in texts):
                    if any("根据会议纪要准备一份可核对的简短说明" in text for text in texts):
                        answer = "1 | 0 | 核对群里的关键事实并解释依据 | 群内上下文 | 列出事实及其依据"
                    else:
                        answer = "1 | 核对群里的关键事实并解释依据"
                elif os.environ.get("ONAGENTS_TEST_FIRST_DELIVERY") == "1":
                    # Distinct, deterministic lines exercise historical rendering.
                    followup = any("待核查的原文与疑点" in text for text in texts)
                    if any("你负责最终交付。" in text for text in texts):
                        answer = ("建议先小范围试用。\n时间：延期一周，具体日期待核实。\n依据：本轮补充说明，尚未提供发布记录。"
                                  if followup else "建议先小范围试用。\n时间：本周。\n依据：原计划距离发布还有一周。")
                    else:
                        answer = "请核实发布时间，并确认试用范围。"
                if any("核算蓝区座位" in text for text in texts):
                    prompts = texts[-1].count("本轮工具请求：")
                    answer = [
                        'OA_TOOL {"tool":"find","document":1,"query":"座位"}',
                        'OA_TOOL {"tool":"lines","document":1,"start":2,"count":1}',
                        'OA_TOOL {"tool":"calculate","op":"mul","a":6,"b":7}',
                        "合计 42 席。",
                    ][min(prompts, 3)]
                if any("并发验收清单" in text for text in texts):
                    prompt = texts[-1]
                    if "你负责群内分工。" in prompt:
                        answer = "1 | 0 | 校对时间\n2 | 0 | 核验地点"
                    elif "在群内向你求助" in prompt:
                        answer = "周六上午九点"
                    elif "不再转问" in prompt:
                        answer = "时间已核对" if any("周六上午九点" in t for t in texts) else "未收到答复"
                    elif "你是第" in prompt:
                        try:
                            fixture.parallel.wait()
                            answer = "求助 | 0 | 具体时间？" if label == "B" else "地点已核对"
                        except threading.BrokenBarrierError:
                            answer = "未并行"
                    elif "你负责最终交付" in prompt:
                        answer = "两项就绪" if all(any(item in t for t in texts)
                                               for item in ("时间已核对", "地点已核对")) else "遗漏前置成果"
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream; charset=utf-8")
                self.send_header("Cache-Control", "no-cache")
                self.send_header("Transfer-Encoding", "chunked")
                self.send_header("Connection", "close")
                self.end_headers()
                try:
                    self._chunk(b"data: " + json.dumps({
                        "choices": [{"index": 0, "delta": {"role": "assistant"}}],
                    }, ensure_ascii=False).encode("utf-8") + b"\n\n")
                    if block:
                        fixture.release.wait(timeout=65)
                    # Separate delta events exercise the client's incremental SSE path.
                    for start in range(0, len(answer), 4):
                        delta = answer[start:start + 4]
                        event = {"choices": [{"index": 0, "delta": {"content": delta}}]}
                        self._chunk(b"data: " + json.dumps(event, ensure_ascii=False).encode("utf-8") + b"\n\n")
                    final = {
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}],
                        "usage": {"prompt_tokens": min(6144, max(1, sum(len(text) for text in texts) // 3)),
                                  "completion_tokens": min(128, max(1, len(answer) // 3))},
                    }
                    self._chunk(b"data: " + json.dumps(final, ensure_ascii=False).encode("utf-8") + b"\n\n")
                    self._chunk(b"data: [DONE]\n\n")
                    self.wfile.write(b"0\r\n\r\n")
                    self.wfile.flush()
                except (BrokenPipeError, ConnectionResetError):
                    pass

        self._server = LoopbackServer(Handler)
        self._server.daemon_threads = True
        self._thread = threading.Thread(target=self._server.serve_forever,
                                        name="inference-fixture", daemon=True)
        self._thread.start()
        return self

    @property
    def url(self) -> str:
        if self._server is None:
            raise RuntimeError("InferenceFixture must be entered before use")
        return f"http://127.0.0.1:{self._server.server_port}/v1"

    def configure(self, home: Path, label: str) -> Path:
        """Write an OpenAI-compatible provider config and return its file path."""
        if self._server is None:
            raise RuntimeError("InferenceFixture must be entered before configure")
        label = str(label)
        if not label:
            raise ValueError("label must not be empty")
        with self._lock:
            key = self._key_by_label.get(label)
            if key is None:
                key = secrets.token_urlsafe(24)
                self._key_by_label[label] = key
                self._label_by_key[key] = label
                self._counts.setdefault(label, 0)
                self._last_texts.setdefault(label, [])
        config = {
            "mode": "openai",
            "base_url": self.url,
            "api_key": key,
            "model": "fixture-model",
            "temperature": 0.7,
            "max_tokens": 1024,
            "timeout_secs": 180,
        }
        path = Path(home) / ".local" / "share" / "onagents" / "model-provider.json"
        path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        if os.name == "posix":
            path.parent.chmod(0o700)
        path.write_text(json.dumps(config), encoding="utf-8")
        if os.name == "posix":
            path.chmod(0o600)
        return path

    def count(self, label: str) -> int:
        """Return the number of served streaming requests for a label."""
        with self._lock:
            return self._counts.get(str(label), 0)

    def last_texts(self, label: str) -> list[str]:
        """Return the content strings from the label's most recent request."""
        with self._lock:
            return list(self._last_texts.get(str(label), []))

    def parameters(self, label: str) -> list[tuple[str, float, int]]:
        """The actual model, temperature and max_tokens received, in call order."""
        with self._lock:
            return list(self._parameters.get(str(label), []))

    def texts_at(self, label: str, request: int) -> list[str]:
        """Return messages from a one-based request number for a label."""
        if request < 1:
            return []
        with self._lock:
            history = self._history.get(str(label), [])
            return list(history[request - 1]) if request <= len(history) else []

    def __exit__(self, *_exc: object) -> None:
        self.release.set()
        if self._server is not None:
            self._server.shutdown()
            self._server.server_close()
            self._server = None
        if self._thread is not None:
            self._thread.join(timeout=2)
            self._thread = None


if __name__ == "__main__":
    # Dependency-free self-check using only a temporary HOME and loopback HTTP.
    import tempfile
    from urllib.request import Request, urlopen

    with tempfile.TemporaryDirectory() as temporary, InferenceFixture() as ai:
        config_path = ai.configure(Path(temporary), "host-a")
        config = json.loads(config_path.read_text(encoding="utf-8"))
        assert config_path.stat().st_mode & 0o777 == 0o600
        request = Request(
            config["base_url"] + "/chat/completions",
            data=json.dumps({"stream": True, "model": config["model"],
                             "messages": [{"role": "user", "content": "test prompt"}]}).encode(),
            headers={"Authorization": "Bearer " + config["api_key"],
                     "Content-Type": "application/json"},
            method="POST",
        )
        with urlopen(request, timeout=3) as response:
            chunks = response.read().decode("utf-8")
        assert "text/event-stream" in response.headers["Content-Type"]
        assert "data: [DONE]" in chunks
        pieces = []
        for block in chunks.split("\n\n"):
            if not block.startswith("data: ") or block[6:].strip() == "[DONE]":
                continue
            event = json.loads(block[6:])
            choices = event.get("choices", [])
            if choices:
                pieces.append(choices[0].get("delta", {}).get("content", ""))
        text = "".join(pieces)
        assert text == "host-a · 第 1 次回复"
        assert ai.count("host-a") == 1 and ai.last_texts("host-a") == ["test prompt"]
        print("inference fixture smoke check passed")
