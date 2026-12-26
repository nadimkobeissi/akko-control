"""Custom Firmware 1.0 validation using the original control loop, VIA handlers and GPIO writes."""
from itertools import product

from unicorn import UC_HOOK_MEM_WRITE

from verify import Board, STOP

RADIOS = (1, 2, 3, 6)


def board(image, mode=1, timeout=7):
    q = Board(image, mode)
    q.arm.mem_map(0x40001000, 0x20000)
    q.arm.mem_map(0xe000e000, 0x2000)
    q.arm.mem_map(0x1fffe000, 0x1000)
    q.put8(0x3e63, timeout << 1)
    q.put8(0x3e61, mode)
    q.put8(0xc82, 1)
    q.put8(0x134f, 1)
    q.put8(0x3ed8, 3)
    q.put8(0x3ee0, 5)
    q.put8(0x3eb8, 1)
    q.factory_layout()
    q.run(0x2484)
    return q


def step(q, t, stop=STOP):
    q.time(t)
    q.run(0x28c0, stop)
    return q.mem(0xca4, 1)[0]


def monitor(q):
    edges = []

    def reg(cpu, mode, address, size, value, user_data):
        for pin in (8, 9):
            if value & (1 << pin):
                edges.append((pin, 1))
            if value & (1 << (pin + 16)):
                edges.append((pin, 0))

    q.arm.hook_add(UC_HOOK_MEM_WRITE, reg, begin=0x40000018, end=0x40000018)
    return edges


def wireless(q, mode):
    # Stub only peripheral driver operations during a USB-to-radio switch.
    for addr in [0xff08, 0x108dc, 0xea74, 0x44b4, 0xebee]:
        q.hook(addr, lambda *_: None)
    q.run(0x24c4, STOP, 0, mode, 0, callee_saved=True)
    q.link(True)
    q.arm.mem_write(0x40000010, bytes(4))
    q.drain()


def wake(q, edges, lit):
    # Run the vendor wake path after a simulated hardware wake interrupt.
    q.hook(0x3398, lambda *_: q.put8(0xca7, 1))
    edges.clear()
    for delta, state in [(0, 1), (1, 2), (201, 3), (202, 3), (401, 0)]:
        assert step(q, 121000 + delta) == state
        q.drain()
    assert (8, 0) in edges and (9, 0) in edges and (9, 1) in edges
    assert ((8, 1) in edges) == lit, edges


def boot(q, store):
    q.put8(0x3eb8, 0)
    q.run(0xa73c)  # load the six-byte matrix configuration
    q.put32(0x3ed8, q.run(0x96b4))
    before = bytes(store)
    edges = monitor(q)
    q.run(0x3c10, 0x3c3e)
    assert store == before
    return edges


def check_lighting(stock, patched, ok):
    q = board(stock, 0)
    q.fake_storage()
    edges = monitor(q)
    for channel in (3, 2):
        q.via(7, channel, 2, 0)
        q.via(9, channel)
        assert not q.via(8, channel, 2)[3]
    wireless(q, 1)
    wake(q, edges, True)
    assert q.via(8, 3, 2)[3] == 1
    ok("Reproduced original backlight reactivation after VIA off, Bluetooth switch and sleep")

    for mode, main, side, order in product(RADIOS, (0, 13), (0, 9), [(3, 2), (2, 3)]):
        q = board(patched, 0)
        store = q.fake_storage()
        store[0x2f2:0x2f6] = bytes([0x55, 0xd1, 255, 1])
        store[8:12] = bytes([3, 12, 150, 100])
        store[28:34] = bytes([5, 23, 240, 98, 70, 255])
        edges = boot(q, store)
        assert edges[-1] == (8, 1)
        for channel in order:
            q.via(7, channel, 2, main if channel == 3 else side)
            assert q.via(9, channel)[2] == 0xac
        assert store[0x2f2:0x2f6] == bytes([0x54 | bool(main), 0xd1, 255, 1])
        lit = bool(main or side)

        def check(b):
            assert b.via(8, 3, 2)[3] == main
            assert b.via(8, 2, 2)[3] == side
            assert b.run(0x4f80) == bool(main)
            assert bool(b.run(0xc3b8)) == lit

        assert edges[-1] == (8, int(lit))
        check(q)
        restart = board(patched, 0)
        copy = restart.fake_storage()
        copy[:] = store
        assert boot(restart, copy)[-1] == (8, int(lit))
        check(restart)
        wireless(q, mode)
        wake(q, edges, lit)
        check(q)
    ok("Both lighting zones in either edit order across restart and wake on all four wireless links")

    q = board(patched, 0)
    store = q.fake_storage()
    q.via(6)
    q.put8(0x1442, 1)
    store[0x2f2:0x2f6] = bytes([1, 0, 255, 0])
    store[8:12] = bytes([2, 12, 150, 100])
    store[28:34] = bytes([4, 23, 240, 98, 70, 255])
    edges = boot(q, store)
    assert edges[-1] == (8, 0) and q.run(0x4f80) == 0
    wireless(q, 1)
    for on in (1, 0):
        for row, col, down in [(5, 10, 1), (3, 9, 1), (3, 9, 0), (5, 10, 0)]:
            q.physical(row, col, down)
        assert edges[-1] == (8, on)
        assert q.via(8, 3, 2)[3] == q.via(8, 2, 2)[3] == on
    wake(q, edges, False)
    ok("Older mismatched lighting profiles and physical Fn+L off and on")

    assert board(stock, 0).via(8, 0, 0xa8)[0] == 255
    q = board(patched, 0)
    store = q.fake_storage()
    q.put32(0x3eb8, 0xffc001)
    for timeout in range(8):
        assert q.via(7, 0, 1, timeout)[4] == 0xac
    q.via(7, 3, 2, 45)
    for slot in range(4):
        q.via(7, 0, 2, slot)
        assert q.via(8, 0, 0xa8)[3:10] == b"AKR\x03\x05\x08" + bytes([slot])
        q.via(7, 0, 3, slot, 5, 14, 14, 20 + slot)
        assert q.mem(0x1370 + 178, 2) == bytes([14, 20 + slot])
        q.via(7, 0, 3, (slot + 1) % 4, 5, 14, 0, 0)
        assert q.mem(0x1370 + 178, 2) == bytes([14, 20 + slot])
        q.put8(0xd4c, 1)
        q.via(7, 0, 3, slot, 5, 14, 33, 99)
        assert q.mem(0x1370 + 178, 2) == bytes([14, 20 + slot])
        assert q.via(8, 0, 0xa8)[10] == 1
        q.put8(0xd4c, 0)
        assert q.via(9, 3)[2] == 0xac
        assert store[0x2f3] == 0xc0 | slot
        after = board(patched, 0)
        copy = after.fake_storage()
        copy[:] = store
        boot(after, copy)
        assert after.via(8, 0, 0xa8)[9] == slot and after.via(8, 3, 2)[3] == 45
    q.hook(0x8ac0, lambda *_: None)  # Simulate an ignored storage update.
    q.hook(0x8b2c, lambda *_: None)
    assert q.via(7, 0, 1, 2)[4] == 0
    q.via(7, 3, 2, 1)
    assert q.via(9, 3)[2] == 0
    ok("Custom Firmware 1.0 read-only identification, four saved color slots and detection of a dropped lighting save")

def sample(image, mode=1, battery=65, cable=False, online=True, idle=True,
           start=1000, duration=120000):
    q = board(image, mode)
    q.put8(0xc85, 1)
    q.put8(0xc83, battery)
    q.put8(0x3e63, 14 | cable)
    if cable:
        q.arm.mem_write(0x40000010, b"\x80\0\0\0")
    q.link(online)
    q.time(start)
    q.run(0x2484)
    packets = []
    for dt in range(0, duration, 50):
        q.time(start + dt)
        if not idle:
            q.run(0x2484)
        q.run(0x3e64)
        packets.extend((dt, p) for p in q.drain())
    return packets, q


def check_radio(stock, patched, ok):
    for mode in RADIOS:
        baseline, _ = sample(stock, mode)
        packets, q = sample(patched, mode)
        assert len(baseline) == 271 and len(packets) == 73
        assert baseline[:12] == packets[:12]
        assert all((dt, b"\x06S") in packets for dt in range(2000, 120000, 3000))
        assert q.word(0xcac) == 1000 and step(q, 121000) == 1
    ok("120 s idle at 50 ms service intervals on BT1–3 and receiver, 271 to 73 control messages, same sleep deadline")

    for args in [dict(mode=0), dict(cable=True), dict(online=False), dict(idle=False),
                 dict(battery=15), dict(battery=0), dict(battery=255)]:
        assert sample(stock, duration=20000, **args)[0] == sample(patched, duration=20000, **args)[0]

    for start in [1000, 0xffffff00]:
        for offset in [0x1358, 0x30ae, 0xcac, 0x3e63]:
            q = board(patched)
            q.put8(0xc83, 75)
            q.time(start)
            q.run(0x2484)
            q.run(0x50f4)
            q.drain()
            q.time(start + 8000)
            q.run(0x50f4)
            assert not q.drain()
            if offset == 0xcac:
                q.run(0x2484)
            elif offset == 0x3e63:
                q.put8(offset, 15)
            else:
                q.put8(offset, 1)
            q.run(0x50f4)
            assert q.drain() == [b"\x06S", b"\x06e"] + ([b"\x06d"] if offset == 0x3e63 else [])
            if offset == 0x3e63:
                q.put8(offset, 14)
                q.run(0x50f4)
                assert q.drain() == [b"\x06e"]
    ok("Normal cadence on USB, low/unknown battery, disconnected, held, active or pending input, immediate cable changes across wrap")

    for mode, timeout, lit in product(RADIOS, [1, 7], [False, True]):
        q = board(patched, mode, timeout)
        if not lit:
            q.put8(0x3eb8, 0)
            q.put8(0x3ee0, 4)
            q.put8(0x3ed8, 2)
        edges = monitor(q)
        cutoff = 1000 + {7: 120000, 1: 60000}[timeout]
        assert step(q, cutoff - 1) == 0
        q.drain()
        assert step(q, cutoff) == 1
        assert step(q, cutoff + 1) == 2
        assert step(q, cutoff + 200) == 2
        step(q, cutoff + 201, 0x353c)
        assert q.arm.mem_read(0xe000ed10, 4)[0] & 4
        assert (8, 0) in edges and (9, 0) in edges
    ok("Both LED power pins lowered and SLEEPDEEP set before WFI at one- and two-minute deadlines")
