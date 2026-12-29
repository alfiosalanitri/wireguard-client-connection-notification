"""Fake Telegram (HTTPS), Gotify and WGDashboard (HTTP). Valid requests are logged in /tmp/requests."""

import json
import os
import re
import ssl
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Handler(BaseHTTPRequestHandler):
    def reply(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def record(self, service, message):
        with open("/tmp/requests", "a") as log:
            log.write(f"{service}: {message}\n")
        self.reply(200, {"ok": True})

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
        if self.path == "/botTEST/sendMessage" and self.headers.get("Host") == "api.telegram.org":
            fields = dict(re.findall(r'name="(\w+)"\r\n\r\n(.*?)\r\n', body))
            if fields.get("chat_id") == "42" and fields.get("text"):
                return self.record("telegram", fields["text"])
        elif self.path == "/message" and self.headers.get("Authorization") == "Bearer TEST":
            try:
                return self.record("gotify", json.loads(body)["message"])
            except (ValueError, KeyError):
                pass
        self.reply(400, {"ok": False})

    def do_GET(self):
        if self.path == "/api/getWireguardConfigurationInfo?configurationName=wg0":
            if self.headers.get("wg-dashboard-apikey") != "TEST":
                return self.reply(401, {"status": False})
            with open("/shared/client.pub") as key:
                peer = {"id": key.read().strip(), "name": "My Laptop"}
            return self.reply(200, {"status": True, "data": {"configurationPeers": [peer]}})
        self.reply(404, {"ok": False})


open("/tmp/requests", "a").close()
subprocess.run(
    "openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj /CN=api.telegram.org"
    " -addext subjectAltName=DNS:api.telegram.org -keyout /tmp/key.pem -out /tmp/ca.pem",
    shell=True, check=True, capture_output=True,
)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain("/tmp/ca.pem", "/tmp/key.pem")
telegram = ThreadingHTTPServer(("", 443), Handler)
telegram.socket = context.wrap_socket(telegram.socket, server_side=True)
threading.Thread(target=telegram.serve_forever, daemon=True).start()
web = ThreadingHTTPServer(("", 8080), Handler)

# published last: the server waits for it
with open("/tmp/ca.pem") as src, open("/shared/ca.tmp", "w") as dst:
    dst.write(src.read())
os.rename("/shared/ca.tmp", "/shared/ca.pem")
web.serve_forever()
