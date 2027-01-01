# SPDX-FileCopyrightText: 2026 YesD3v
# SPDX-License-Identifier: LicenseRef-Yield-1.0
#
# A small proxy to try Yield's with: http (CONNECT) and socks5 on one port, both with a name and a password. Says who asked for what.
#   proxy.py <port> <name> <password>
import base64, socket, sys, threading
PORT, NAME, WORD = int(sys.argv[1]), sys.argv[2], sys.argv[3]
def say(*a): print(*a, flush=True)
def take(s, n):
    b = b""
    while len(b) < n:
        x = s.recv(n - len(b))
        if not x: raise OSError("gone")
        b += x
    return b
def pour(a, b):
    try:
        while True:
            x = a.recv(65536)
            if not x: break
            b.sendall(x)
    except OSError: pass
    for s in (a, b):
        try: s.shutdown(socket.SHUT_RDWR)
        except OSError: pass
def through(c, host, port, ok):
    o = socket.create_connection((host, port), 10); c.sendall(ok)
    threading.Thread(target=pour, args=(o, c), daemon=True).start(); pour(c, o)
def serve(c):
    try:
        first = take(c, 1)
        if first == b"\x05":
            ways = take(c, take(c, 1)[0])
            if 2 not in ways: say("socks5 without a name"); return c.sendall(b"\x05\xff")
            c.sendall(b"\x05\x02"); take(c, 1); name = take(c, take(c, 1)[0]).decode(); word = take(c, take(c, 1)[0]).decode()
            if (name, word) != (NAME, WORD): say("socks5 with the wrong password"); return c.sendall(b"\x01\x01")
            c.sendall(b"\x01\x00"); kind = take(c, 4)[3]
            host = take(c, take(c, 1)[0]).decode() if kind == 3 else socket.inet_ntoa(take(c, 4)) if kind == 1 else socket.inet_ntop(socket.AF_INET6, take(c, 16))
            port = int.from_bytes(take(c, 2), "big"); say("socks5", host, port, "by name" if kind == 3 else "by address")
            return through(c, host, port, b"\x05\x00\x00\x01\x00\x00\x00\x00\x00\x00")
        head = first
        while b"\r\n\r\n" not in head: head += take(c, 1)
        lines = head.decode().split("\r\n"); what, where = lines[0].split()[:2]
        login = next((l.split(None, 2)[2] for l in lines if l.lower().startswith("proxy-authorization: basic ")), None)
        if login is None or base64.b64decode(login).decode() != f"{NAME}:{WORD}": say("http", what, where, "without the password"); return c.sendall(b'HTTP/1.1 407 Who are you\r\nProxy-Authenticate: Basic realm="x"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n')
        say("http", what, where); host, port = where.rsplit(":", 1); through(c, host, int(port), b"HTTP/1.1 200 OK\r\n\r\n")
    except Exception as e: say("trouble:", e)
    finally: c.close()
l = socket.create_server(("127.0.0.1", PORT))
while True: threading.Thread(target=serve, args=(l.accept()[0],), daemon=True).start()
