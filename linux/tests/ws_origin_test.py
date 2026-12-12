#!/usr/bin/env python3
# ws_origin_test.py <ws-wrapper>: the REPL websockets refuse web pages other than maiden.
# Starts ws-wrapper around `tee <file>` (an echo that records what reached the "REPL"),
# connects as a program (no Origin) and as browsers from several pages, and checks who
# got through. 127.0.0.1 only; no network.
import base64
import os
import socket
import subprocess
import sys
import tempfile
import time

FAILS = []


def check(ok, what):
    if not ok:
        FAILS.append(what)
        print("FAIL", what)


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


def frame(text):
    data = text.encode()
    mask = os.urandom(4)
    assert len(data) < 126
    return bytes([0x81, 0x80 | len(data)]) + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(data))


def connect(port, origin):
    s = socket.create_connection(("127.0.0.1", port), timeout=2)
    key = base64.b64encode(os.urandom(16)).decode()
    req = (f"GET / HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nUpgrade: websocket\r\n"
           f"Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n"
           "Sec-WebSocket-Protocol: bus.sp.nanomsg.org\r\n")
    if origin is not None:
        req += f"Origin: {origin}\r\n"
    s.sendall((req + "\r\n").encode())
    head = b""
    while b"\r\n\r\n" not in head:
        part = s.recv(4096)
        if not part:
            break
        head += part
    return s, head.split(b"\r\n", 1)[0]


def echoed(port, origin, word):
    """True when word, sent from origin, comes back from the REPL."""
    s, status = connect(port, origin)
    try:
        if b" 101 " not in status:
            return False
        time.sleep(0.2)  # a refused connection is closed right after the handshake
        try:
            s.sendall(frame(word + "\n"))
        except OSError:
            return False
        got = b""
        end = time.time() + 1.5
        while time.time() < end and word.encode() not in got:
            try:
                part = s.recv(4096)
            except (socket.timeout, OSError):
                break
            if not part:
                break
            got += part
        return word.encode() in got
    finally:
        s.close()


def run(wrapper, env_origins=None):
    port = free_port()
    rec = tempfile.NamedTemporaryFile(delete=False)
    rec.close()
    env = dict(os.environ)
    env.pop("WS_ALLOWED_ORIGINS", None)
    if env_origins is not None:
        env["WS_ALLOWED_ORIGINS"] = env_origins
    p = subprocess.Popen([wrapper, f"ws://127.0.0.1:{port}", "tee", rec.name],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
    for _ in range(50):
        try:
            socket.create_connection(("127.0.0.1", port), timeout=0.2).close()
            break
        except OSError:
            time.sleep(0.1)
    return p, port, rec.name


def stop(p, rec):
    p.terminate()
    try:
        p.wait(2)
    except subprocess.TimeoutExpired:
        p.kill()
    subprocess.run(["pkill", "-f", "tee " + rec], check=False)
    with open(rec) as f:
        text = f.read()
    os.unlink(rec)
    return text


def main():
    wrapper = sys.argv[1]
    p, port, rec = run(wrapper)
    check(echoed(port, None, "program"), "a program (no Origin) reaches the REPL")
    check(echoed(port, "http://127.0.0.1:5000", "maiden1"), "maiden at 127.0.0.1:5000 reaches it")
    check(echoed(port, "http://localhost:5000", "maiden2"), "maiden at localhost:5000 reaches it")
    check(echoed(port, "HTTP://LOCALHOST:5000", "maiden3"), "an origin's case doesn't matter")
    for origin, word in (("https://evil.example", "evil1"), ("null", "evil2"),
                         ("http://127.0.0.1:8080", "evil3"), ("http://127.0.0.1:50000", "evil4"),
                         ("http://localhost:5000.evil.example", "evil5")):
        check(not echoed(port, origin, word), f"a page at {origin} is refused")
    seen = stop(p, rec)
    check("program" in seen and "maiden1" in seen, "allowed input reached the REPL")
    check("evil" not in seen, "no refused input reached the REPL")

    p, port, rec = run(wrapper, "http://127.0.0.1:6000")
    check(echoed(port, "http://127.0.0.1:6000", "custom"), "WS_ALLOWED_ORIGINS sets the allowed page")
    check(not echoed(port, "http://127.0.0.1:5000", "evil6"), "WS_ALLOWED_ORIGINS replaces the default")
    seen = stop(p, rec)
    check("evil" not in seen, "no refused input reached the REPL (WS_ALLOWED_ORIGINS)")

    if FAILS:
        sys.exit(1)
    print("web pages other than maiden refused, programs and maiden allowed")


if __name__ == "__main__":
    main()
