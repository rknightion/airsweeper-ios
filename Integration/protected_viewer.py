"""Additional loopback-only viewer and redirect probes for the existing disposable evening."""

from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from secrets import token_urlsafe
from threading import Event, Thread
from unittest.mock import patch
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


@contextmanager
def protected(folder, reader, roots):
    from tests.viewer.data import servers

    private = folder / "protected"
    private.mkdir(mode=0o700)
    key = private / "reader.key"
    key.touch(mode=0o600)
    key.write_text(token_urlsafe(32))
    settings = roots + "[viewer.auth]\nmode = 'token'\nreader_token_file = 'reader.key'\n"

    def ready(url, timeout):
        # The shared helper probes /readyz before yielding. Only authenticate that probe.
        parsed = urlsplit(url)
        if parsed.hostname != "127.0.0.1" or parsed.path != "/readyz":
            raise ValueError("Expected a local readiness probe")
        request = Request(url, headers={"Authorization": "Bearer " + key.read_text()})
        return build_opener(ProxyHandler({}), NoRedirect()).open(request, timeout=timeout)

    with (
        patch.object(servers, "urlopen", ready),
        servers.viewer(private, reader, settings) as address,
        redirects() as source,
    ):
        yield {
            "AIRSWEEPER_PROTECTED": address,
            "AIRSWEEPER_TEST_KEY_PATH": str(key),
            "AIRSWEEPER_REDIRECT": source,
        }


@contextmanager
def redirects():
    followed = Event()

    class Probe(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            if self.server is destination:
                followed.set()
                self.send_response(403)
            else:
                self.send_response(307)
                self.send_header("Location", f"http://127.0.0.1:{destination.server_port}/")
            self.end_headers()

    with (
        ThreadingHTTPServer(("127.0.0.1", 0), Probe) as destination,
        ThreadingHTTPServer(("127.0.0.1", 0), Probe) as source,
    ):
        for server in (destination, source):
            Thread(target=server.serve_forever, daemon=True).start()
        try:
            yield f"http://127.0.0.1:{source.server_port}"
            assert not followed.is_set(), "A request followed a redirect"
        finally:
            source.shutdown()
            destination.shutdown()
