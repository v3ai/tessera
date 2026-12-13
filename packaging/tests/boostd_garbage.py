# Sends binary garbage, then an endless line, then newlines to tessera-boostd: python3 -I boostd_garbage.py SOCK
import socket
import sys

s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
s.sendall(b"\x00\xff" * 500 + b"A" * 5000 + b"\n" * 20)
