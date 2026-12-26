"""Serve the app's VIA requests with the controller image and simulated SPI storage."""
import sys
from pathlib import Path

from power import board
from audit import serial_flash


def startup(image, storage, initial):
    q = board(image, 0)
    serial_flash(q, storage)
    if initial:
        q.via(6)
        q.run(0x4afc)
        q.put32(0x3eb8, 0xff0001)
        q.put32(0x3ed8, 0x40171403)
        q.put32(0x3ee0, 0x40171405)
        q.put8(0x3ee4, 150)
        q.run(0x53c4)
        q.via(9, 2)
        q.via(9, 3)
        q.via(7, 0, 1, 7)
    else:
        q.put32(0x3e60, q.run(0x75a0))
        q.run(0xa73c)
        q.put32(0x3ed8, q.run(0x96b4))
        q.put32(0x3eb8, 0)
    q.run(0x3c10, 0x3c3e)
    return q

if __name__ == "__main__":
    image = Path(sys.argv[1]).read_bytes().ljust(0x40000, b"\0")
    assert len(image) == 0x40000
    storage = bytearray([255]) * 65536
    q = startup(image, storage, True)
    while request := sys.stdin.buffer.read(32):
        assert len(request) == 32
        if request == bytes(32):  # Simulation-only restart, outside VIA
            q = startup(image, storage, False)
            response = request
        else:
            response = q.via(*request)
        sys.stdout.buffer.write(response)
        sys.stdout.buffer.flush()
