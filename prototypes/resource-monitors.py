"""Serve the picker on loopback with one terminal action chosen at startup."""

import argparse
import html
import os
import shutil
import subprocess
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path


class Preview(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.headers.get("Host") != host or self.path.split("?")[0] not in ("/", "/resource-monitors.html"):
            return self.send_error(404)
        page = Path(__file__).with_suffix(".html").read_text()
        label = html.escape(Path(args.monitor).name, quote=True)
        page = page.replace('<html lang="en">', f'<html lang="en" data-monitor="{label}">')
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Security-Policy", "frame-ancestors 'none'; connect-src 'self'")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(page.encode())

    def do_POST(self):
        if (self.path != "/launch" or self.headers.get("Host") != host
                or self.headers.get("Origin") != f"http://{host}"
                or self.headers.get("X-Pleat-Preview") != "launch"):
            return self.send_error(403)
        self.send_response(204 if launch() else 503)
        self.end_headers()


def launch():
    if not shutil.which(args.monitor):
        return False
    terminal = (["omarchy-launch-tui"] if os.getenv("OMARCHY_PATH") and shutil.which("omarchy-launch-tui")
                else ["xdg-terminal-exec", "--"])
    try:
        process = subprocess.Popen([*terminal, args.monitor], start_new_session=True)
        return process.wait(timeout=0.4) == 0
    except subprocess.TimeoutExpired:
        return True
    except OSError:
        return False


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--monitor", default="btop", help="Terminal monitor executable")
    parser.add_argument("--port", type=int, default=4177)
    args = parser.parse_args()
    host = f"127.0.0.1:{args.port}"
    with HTTPServer(("127.0.0.1", args.port), Preview) as server:
        print(f"http://{host}/resource-monitors.html", flush=True)
        server.serve_forever()
