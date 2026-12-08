#!/usr/bin/env python3
import argparse
import json
import selectors
import sqlite3
from contextlib import closing
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from socketserver import TCPServer


class NotesHandler(BaseHTTPRequestHandler):
    def send_json(self, status, value):
        body = json.dumps(value, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health":
            with closing(sqlite3.connect(self.server.database)) as db:
                db.execute("SELECT id FROM notes LIMIT 1").fetchone()
            self.send_json(200, {"status": "ok"})
        elif self.path == "/notes":
            with closing(sqlite3.connect(self.server.database)) as db:
                rows = db.execute("SELECT id, text FROM notes ORDER BY id").fetchall()
            self.send_json(200, [{"id": key, "text": value} for key, value in rows])
        elif self.path == "/payload":
            block = b"x" * 65536
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", str(256 * len(block)))
            self.end_headers()
            try:
                for _ in range(256):
                    self.wfile.write(block)
            except (BrokenPipeError, ConnectionResetError):
                self.log_message("Payload transfer ended early")
        else:
            self.send_json(404, {"error": "unknown endpoint"})

    def do_POST(self):
        if self.path != "/notes":
            self.send_json(404, {"error": "unknown endpoint"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 1 <= length <= 4096:
                raise ValueError
            value = json.loads(self.rfile.read(length))["text"]
            if not isinstance(value, str) or not 1 <= len(value.strip()) <= 1000:
                raise ValueError
            value.encode("utf-8")
        except (ValueError, KeyError, TypeError, TimeoutError):
            self.send_json(400, {"error": "Expected a JSON text field of 1–1000 characters"})
            return
        with closing(sqlite3.connect(self.server.database)) as db, db:
            key = db.execute("INSERT INTO notes(text) VALUES (?)", (value.strip(),)).lastrowid
        self.send_json(201, {"id": key, "text": value.strip()})


class NotesServer(ThreadingHTTPServer):
    def server_bind(self):
        TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address

    def get_request(self):
        connection, address = super().get_request()
        connection.settimeout(30)
        return connection, address


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--listen", default="192.168.101.5")
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--database", default="/var/lib/lab-notes/notes.sqlite")
    args = parser.parse_args()
    with closing(sqlite3.connect(args.database)) as db, db:
        db.execute("CREATE TABLE IF NOT EXISTS notes(id INTEGER PRIMARY KEY, text TEXT NOT NULL)")
    with NotesServer((args.listen, args.port), NotesHandler) as server, selectors.EpollSelector() as selector:
        server.database = args.database
        selector.register(server, selectors.EVENT_READ)
        print(f"Listening on {server.server_address}", flush=True)
        while True:
            if selector.select():
                server.handle_request()


if __name__ == "__main__":
    main()
