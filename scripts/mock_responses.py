"""Loopback-only test fixture. Accepts synthetic input from a fresh Codex profile."""
import json
import sys
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Responses(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        data = self.rfile.read(int(self.headers.get("content-length", "0")))
        if self.headers.get("Authorization") or not self.path.endswith("/responses"):
            self.send_error(400)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        request = uuid.uuid4().hex
        rid = "resp_" + request
        item = {"id": "msg_" + request, "type": "message", "role": "assistant",
                "phase": "final_answer", "content": []}

        def event(kind, **rest):
            raw = json.dumps({"type": kind, **rest})
            self.wfile.write(f"event: {kind}\ndata: {raw}\n\n".encode())
            self.wfile.flush()

        event("response.created", response={"id": rid, "status": "in_progress"})
        event("response.output_item.added", output_index=0, item=item)
        text = "Handoff received." if b"Codex Panel" in data else "Local test complete."
        event("response.output_text.delta", item_id=item["id"], content_index=0, output_index=0, delta=text)
        item["content"] = [{"type":"output_text", "text": text, "annotations":[]}]
        event("response.output_item.done", item=item, output_index=0)
        event("response.completed", response={"id":rid, "status":"completed", "output":[item],
                                              "usage":{"input_tokens":8, "output_tokens":4, "total_tokens":12}})


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", 0), Responses)
    print(server.server_port, flush=True)
    server.serve_forever()
