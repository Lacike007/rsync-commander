#!/usr/bin/env python3
"""Skúšobný server AI s rozhraním ako OpenAI (Ollama) pre testy: python3 fake_ai_server.py <súbor s portom>

GET  /v1/models            → dva modely
GET  /redir/models         → presmerovanie 302 (appka ho nesmie nasledovať)
POST /v1/chat/completions  → „Odpoveď zo servera“, pri otázke na názvy JSON s návrhom
Počúva len na 127.0.0.1 na náhodnom porte; port zapíše do súboru. Skončí po 120 s.
"""
import http.server
import json
import sys
import threading


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, value, status=200):
        data = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path.startswith("/redir/"):
            self.send_response(302)
            self.send_header("Location", f"http://127.0.0.1:{self.server.server_port}/v1/models")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        self.reply({"data": [{"id": "b-model"}, {"id": "a-model"}]})

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        content = request["messages"][-1]["content"]
        prompt = content[-1]["text"]
        if "obsah súboru" not in json.dumps(content, ensure_ascii=False):
            self.reply({"error": {"message": "chýba obsah súboru"}}, 400)
            return
        answer = '{"names": [{"index": 0, "name": "Poznámka"}]}' if "Navrhni" in prompt else "Odpoveď zo servera"
        self.reply({"choices": [{"message": {"content": answer}, "finish_reason": "stop"}]})


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(sys.argv[1], "w") as handle:
    handle.write(str(server.server_port))
threading.Timer(120, server.shutdown).start()
server.serve_forever()
