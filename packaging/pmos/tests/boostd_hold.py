# Holds a connection to tessera-boostd and sends one verb: python3 -I boostd_hold.py SOCK VERB SECONDS [READYFILE]
# (boostd_test.sh kills the daemon while this client is connected).
import socket
import sys
import time

s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
s.sendall((sys.argv[2] + "\n").encode())
if len(sys.argv) > 4:
    open(sys.argv[4], "w").close()  # connected and sent: the test may go on
time.sleep(float(sys.argv[3]))
