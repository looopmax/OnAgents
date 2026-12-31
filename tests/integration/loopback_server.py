"""HTTP server for disposable fixtures. Keep startup independent of DNS."""
from http.server import ThreadingHTTPServer
from socketserver import TCPServer


class LoopbackServer(ThreadingHTTPServer):
    def __init__(self, handler):
        super().__init__(("127.0.0.1", 0), handler)

    def server_bind(self) -> None:
        # HTTPServer normally calls getfqdn() for each bind. All fixture
        # endpoints use the numeric address, even on hosts with no resolver.
        TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address
