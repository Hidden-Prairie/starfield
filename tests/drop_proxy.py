"""Loopback-only test proxy. Marker files hold server traffic or close sockets."""
from pathlib import Path
import select
import socket
import socketserver
import sys


class Relay(socketserver.BaseRequestHandler):
    def handle(self):
        with socket.create_connection(("127.0.0.1", 3456), timeout=2) as server:
            client = self.request
            while not (self.server.control / "cut").exists():
                ready, _, _ = select.select((client, server), (), (), 0.05)
                for source in ready:
                    try:
                        data = source.recv(65536)
                        if not data:
                            return
                        if source is client:
                            server.sendall(data)
                        elif not (self.server.control / "hold").exists():
                            client.sendall(data)
                    except OSError:
                        return


class LoopbackProxy(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


with LoopbackProxy(("127.0.0.1", 3457), Relay) as proxy:
    proxy.control = Path(sys.argv[1])
    (proxy.control / "proxy-ready").touch()
    proxy.serve_forever()
