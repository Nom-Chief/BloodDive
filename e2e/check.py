#!/usr/bin/env python3
"""Runs the real app on a Mac against a stand-in for the model, and checks what it sends."""
import http.server
import json
import os
import subprocess
import sys
import threading
import time

APP = "dist/BloodDive.app/Contents/MacOS/BloodDive"
requests = []


def event(value):
    return f"event: {value['type']}\ndata: {json.dumps(value)}\n\n".encode()


def answer(blocks, stop):
    yield event({"type": "message_start", "message": {"id": "m"}})
    for n, (start, delta) in enumerate(blocks):
        yield event({"type": "content_block_start", "index": n, "content_block": start})
        yield event({"type": "content_block_delta", "index": n, "delta": delta})
        yield event({"type": "content_block_stop", "index": n})
    yield event({"type": "message_delta", "delta": {"stop_reason": stop}})
    yield event({"type": "message_stop"})


def tool(name, given):
    return ({"type": "tool_use", "id": f"t_{name}", "name": name, "input": {}}, {"type": "input_json_delta", "partial_json": json.dumps(given)})


ANSWERS = [
    None,  # Busy once, to see it try again.
    ([tool("windows", {}), tool("draw", {"shapes": [{"kind": "circle", "at": [200, 200], "text": "Voilà"}]})], "tool_use"),
    ([({"type": "text", "text": ""}, {"type": "text_delta", "text": "Très bien."})], "end_turn"),
]


class Model(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        requests.append((dict(self.headers), json.loads(self.rfile.read(int(self.headers["content-length"])))))
        said = ANSWERS[min(len(requests), len(ANSWERS)) - 1]
        self.send_response(200 if said else 529)
        self.end_headers()
        if len(requests) == len(ANSWERS):
            # The drawing is on the screen now, for a person to look at later.
            time.sleep(1)
            subprocess.run(["screencapture", "-x", "dist/screen.png"])
        for part in answer(*said) if said else [b"{}"]:
            # In pieces that cut characters and lines apart.
            for n in range(0, len(part), 7):
                self.wfile.write(part[n : n + 7])
                self.wfile.flush()

    def log_message(self, *_):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Model)
threading.Thread(target=server.serve_forever, daemon=True).start()
env = os.environ | {"BLOODDIVE_STAND_IN": f"http://127.0.0.1:{server.server_port}/", "ANTHROPIC_API_KEY": "must-not-be-sent"}
done = subprocess.run([APP, "--say", "what is open?"], env=env, capture_output=True, text=True, timeout=60)
print(done.stderr, file=sys.stderr)

assert done.returncode == 0, done.returncode
assert "Très bien." in done.stderr
assert len(requests) == 3, len(requests)
assert all("must-not-be-sent" not in json.dumps(headers) for headers, _ in requests)
first, second = requests[1][1], requests[2][1]
assert first == requests[0][1], "it tries again with the same request"
assert first["messages"] == [{"role": "user", "content": [{"type": "text", "text": "what is open?"}]}]
assert second["messages"][: len(first["messages"])] == first["messages"], "the conversation only grows"
assert {t["name"] for t in first["tools"]} >= {"windows", "act", "look", "script", "draw", "caption"}
results = second["messages"][-1]["content"]
print(json.dumps(results, indent=1)[:2000])
assert [r["tool_use_id"] for r in results] == ["t_windows", "t_draw"]
assert not results[1]["is_error"], results[1]

# Started as a person starts it, it stays and listens, whatever macOS allows it.
subprocess.run(["open", "dist/BloodDive.app"], check=True)
time.sleep(6)
subprocess.run(["screencapture", "-x", "dist/listening.png"])
stays = subprocess.run(["pgrep", "-x", "BloodDive"]).returncode == 0
subprocess.run(["pkill", "-x", "BloodDive"])
assert stays, "it ended by itself"
print("ok")
