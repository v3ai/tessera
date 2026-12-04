# Holds a connection to tessera-boostd and sends one verb: python3 -I boostd_hold.py SOCK VERB SECONDS
# (boostd_test.sh kills the daemon while this client is connected).
import socket
import sys
import time

s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
s.sendall((sys.argv[2] + "\n").encode())
time.sleep(float(sys.argv[3]))
