import http.server, ssl, time
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        print(time.strftime("%H:%M:%S"), "asked for", self.path, flush=True)
        self.send_response(500); self.send_header("Content-Length", "0"); self.end_headers()
    do_POST = do_HEAD = do_GET
s = http.server.ThreadingHTTPServer(("127.0.0.1", 443), H)
c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain("/tmp/c.pem", "/tmp/k.pem")
s.socket = c.wrap_socket(s.socket, server_side=True, do_handshake_on_connect=False)
print("ready", flush=True); s.serve_forever()
