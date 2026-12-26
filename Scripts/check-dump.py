#!/usr/bin/env python3
"""Offline regression checks for the 2024-11-26 image. No USB access or binary output."""
from pathlib import Path
import hashlib
import struct
import sys

from unicorn import Uc, UC_ARCH_ARM, UC_MODE_THUMB, UC_MODE_MCLASS, UC_HOOK_CODE
from unicorn.arm_const import (UC_ARM_REG_R0, UC_ARM_REG_R1, UC_ARM_REG_R2, UC_ARM_REG_R3,
                               UC_ARM_REG_LR, UC_ARM_REG_PC, UC_ARM_REG_SP)

SHA256 = "862b60b79aec7d8dc56c9dcd18e3c91bab334e64c3d891ad4b64503baa7b28a1"
directory = Path.home() / "Library/Application Support/Akko Control/Backups"
candidates = [Path(sys.argv[1])] if len(sys.argv) > 1 else directory.glob("*.bin")
image = None
for path in candidates:
    if path.is_file() and path.stat().st_size == 262144:
        raw = path.read_bytes()
        if hashlib.sha256(raw).hexdigest() == SHA256:
            image = raw
            break
if image is None:
    sys.exit("A matching 5075B VIA firmware backup is required.")
if not __debug__:
    sys.exit("Run this check without Python optimizations.")

FLASH, RAM, STOP = 0x08000000, 0x20000000, 0x0803FFF0
cpu = Uc(UC_ARCH_ARM, UC_MODE_THUMB | UC_MODE_MCLASS)
cpu.mem_map(FLASH, len(image))
cpu.mem_write(FLASH, image)
cpu.mem_map(RAM, 65536)
clock = 0
events = []

def intercept(machine, address, size, context):
    offset = address - FLASH
    if offset == 0xDD84:  # stop at bootloader entry, before the MCU reset
        events.append("boot")
        machine.reg_write(UC_ARM_REG_PC, STOP | 1)
        return
    if offset == 0x754E:
        events.append("clear settings")
    elif offset == 0x8B50:  # stand in for storage reads
        address = machine.reg_read(UC_ARM_REG_R1)
        count = machine.reg_read(UC_ARM_REG_R2)
        assert count == 180 and address in [0x22 + n * 180 for n in range(4)]
        events.append(("slot", (address - 0x22)//180))
    elif offset in (0x8B2C, 0x8AC0):
        events.append("save")
    elif offset == 0xDCCC:    # QMK's millisecond timer
        machine.reg_write(UC_ARM_REG_R0, clock)
    elif offset == 0x2744:  # no radio activity
        machine.reg_write(UC_ARM_REG_R0, 0)
    elif offset not in (0x2484, 0xE310, 0x3B50, 0x9DAC, 0x4EE8, 0x11510, 0xEBEE, 0x6AAC):
        # Idle timer, USB TX, LED output, radio, delay and release of held keys.
        return
    machine.reg_write(UC_ARM_REG_PC, machine.reg_read(UC_ARM_REG_LR))

cpu.hook_add(UC_HOOK_CODE, intercept)

def call(offset, *args):
    for reg, value in zip([UC_ARM_REG_R0, UC_ARM_REG_R1, UC_ARM_REG_R2, UC_ARM_REG_R3], args):
        cpu.reg_write(reg, value)
    cpu.reg_write(UC_ARM_REG_SP, RAM + 0xF000)
    cpu.reg_write(UC_ARM_REG_LR, STOP | 1)
    cpu.emu_start((FLASH + offset) | 1, STOP, count=20000)
    assert cpu.reg_read(UC_ARM_REG_PC) == STOP
    return cpu.reg_read(UC_ARM_REG_R0)

def via(*packet):
    buf = RAM + 0x8000
    cpu.mem_write(buf, bytes(packet).ljust(32, b"\0"))
    call(0x2EA4, buf, 32)
    return bytes(cpu.mem_read(buf, 32))

assert via(1)[1:3] == b"\0\x0c" and via(17)[1] == 5
assert via(2, 4)[2:6] == bytes(4)
assert via(8, 0, 0xA7)[0] == 0xFF
assert via(8, 0, 2)[3] == 4
assert via(12)[1] == 16 and int.from_bytes(via(13)[1:3], "big") == 2398
assert struct.unpack_from("<8I", image, 0x11CA8) == (0,60000,180000,300000,600000,1200000,1800000,120000)
print("VIA 12, 5 layers, 16 macros, 4 slots, vendor sleep 120 s")

# Synthetic rows, including edge columns and the dial press.
rows = (0x4001, 0x0080, 0x0010, 0x2000, 0, 0x4000)
cpu.mem_write(RAM + 0x3ECC, struct.pack("<6H", *rows))
assert via(2,3,0)[3:15] == struct.pack(">6H", *rows)
print("Matrix read returns six big-endian rows")

# Only simulated RAM receives writes. Confirm that neighboring flags are preserved.
flags = RAM + 0x3EBE
report = RAM + 0x8100
cpu.mem_write(flags, bytes([0x12, 0x04]))
cpu.mem_write(RAM + 0x11AC, bytes([1]))
for on in (1, 0):
    via(0x21, 1, on)
    assert via(0x21, 0)[2] == on
    assert cpu.mem_read(flags, 2) == bytes([0x12 | (on << 7), 4])
    cpu.mem_write(report, bytes(32))
    call(0xDB7C, report, 0x21)
    assert cpu.mem_read(report, 32)[6 if on else 2] == (2 if on else 0x21)
print("0x21 switches between a bitmap and a six-key array")

# Run the actual scan filter, varying the time and introducing bounce on another row.
raw, cooked = RAM + 0x3EC0, RAM + 0x3ECC
cpu.mem_write(cooked, bytes(12))
def step(ms, row, changed):
    global clock
    clock = ms
    cpu.mem_write(raw, struct.pack("<6H", 1, row, 0, 0, 0, 0))
    call(0x7EB8, raw, cooked, 6, int(changed))
    return struct.unpack("<6H", cpu.mem_read(cooked, 12))[:2]

assert step(20,0,True) == (0,0)
assert step(20,0,False) == (0,0)
assert step(21,8,True) == (0,0)
assert step(21,8,False) == (0,0)
assert step(22,8,False) == (1,8)
print("Global debounce restarts on a second row and commits at the next millisecond tick")

# Backlight and sidelight code paths have different integer conversions.
cpu.mem_write(RAM + 0x3EE0, bytes([5,0,255,104,153,0]))
cpu.mem_write(RAM + 0x3ED8, bytes([3,0,255,150,0]))
for channel, full, divisor in [(3,104,256),(2,150,255)]:
    for value in (0,1,77,128,245,255):
        via(7,channel,1,value)
        assert via(8,channel,1)[3] == (value * full // divisor) * 255 // full
    via(7,channel,2,0)
    before = via(8,channel,4)[3:5]
    via(7,channel,4,91,244)
    assert via(8,channel,4)[3:5] == before
assert list(image[0x127AC+35:0x127AC+43]) == [35,36,37,37,37,37,37,37]
print("Both lights ignore HSV edits when off. Side effect 36 precedes six Twinkle modes.")

key_event = RAM + 0x8400
def press(key):
    cpu.mem_write(key_event, b"\x00\x00\x01\x00")
    call(0x3F10,key,key_event)
    cpu.mem_write(key_event, b"\x00\x00\x00\x00")
    call(0x3F10,key,key_event)

cpu.mem_write(RAM + 0x3EE0, bytes([5,0,255,104,153,0]))
for n in range(3):
    events.clear()
    press(0x7E4A+n)
    assert ("slot",n) in events and via(8,3,2)[3] == 45
    assert cpu.mem_read(RAM + 0xD4D, 1)[0] == n
cpu.mem_write(RAM + 0x3ED8, bytes([3,40,180,90,0]))
for key, offset, expected in [(0x7E0D,1,72), (0x7E0E,1,40), (0x7E0B,3,127),
                               (0x7E0C,3,90), (0x7E10,2,172)]:
    press(key)
    assert cpu.mem_read(RAM + 0x3ED8 + offset,1)[0] == expected
cpu.mem_write(RAM + 0x3ED8,bytes([13,40,180,90,0]))
press(0x7E0A)
assert via(8,2,2)[3] == 5
cpu.mem_map(0x40000000,4096)  # Simulated LED enable GPIO
press(0x7E08)
assert via(8,2,2)[3] == 0
print("Three onboard slot keys and sidelight shortcuts confirmed")

# Check both simulated DFU paths up to the MCU reset routine.
events.clear()
assert via(0x0B)[1] == 1
call(0x299E)
assert events == ["boot"]
events.clear()
press(0x7C00)
assert events == ["clear settings", "boot"]
print("Only the physical shortcut calls the configuration reset before bootloader entry")
