#!/usr/bin/env python3
"""Build a board-specific local image and check each modified instruction."""
import hashlib
import json
import os
from pathlib import Path
import struct
import subprocess
import sys

import capstone

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[1]
OUT = PROJECT / ".build/custom"
ORIGINAL = "862b60b79aec7d8dc56c9dcd18e3c91bab334e64c3d891ad4b64503baa7b28a1"
IMAGE = "Akko-5075B-VIA-0002-Custom-Firmware-1.0.bin"
TESTED_SHA256 = "ab40a45401607538a51e90121f2e3870b101f1afb7761595b7e953c1023f35e2"
BASE = 0x08000000
CODE = 0x14000
LENGTH = 256 * 1024
CPU = ["-mthumb","-mcpu=cortex-m3","-mfloat-abi=soft"]
HASH = lambda b: hashlib.sha256(b).hexdigest()


def require(ok, message):
    if not ok:
        raise ValueError(message)


def build_code():
    OUT.mkdir(exist_ok=True, parents=True)
    env = dict(os.environ, LC_ALL="C", SOURCE_DATE_EPOCH="0")
    prefix = "arm-none-eabi-"
    def run(program,*args):
        return subprocess.check_output(
            [prefix+program,*args], cwd=OUT, env=env, text=True)
    version = run("gcc","-dumpfullversion").strip()
    require(version == "13.3.1", "Use the pinned Arm GNU toolchain 13.3.rel1")
    run("gcc",*CPU,"-std=c11","-Os","-ffreestanding","-fno-builtin",
        "-fno-unwind-tables","-fno-asynchronous-unwind-tables","-fno-stack-protector",
        "-fstack-usage","-Wall","-Wextra","-Werror","-c",HERE/"fix.c","-o","fix.o")
    run("gcc",*CPU,"-c",HERE/"bridge.S","-o","bridge.o")
    run("gcc",*CPU,"-nostdlib","-Wl,--build-id=none,-Map=patch.map",
        "-T",HERE/"patch.ld","fix.o","bridge.o","-o","patch.elf")
    require(not run("nm","-u","patch.elf").strip(), "Unresolved symbols")
    (OUT/"patch.asm").write_text(run("objdump","-d","patch.elf"))
    symbols = {name:int(value,16) for value,kind,name in
               (line.split() for line in run("nm","patch.elf").splitlines()) if kind in "TtBb"}
    require(symbols["state"] == 0x200042f0, "Incorrect state section")
    run("objcopy","-O","binary","-j",".text","patch.elf","patch.bin")
    return symbols,(OUT/"patch.bin").read_bytes()


def branch(site,target,call=True):
    """Thumb-2 BL or B.W, signed PC-relative halfword displacement."""
    delta = target - (BASE + site + 4)
    require(delta % 2 == 0 and -(1<<24) <= delta < (1<<24),"Branch out of range")
    s = (delta >> 24) & 1
    j1 = 1 ^ s ^ ((delta >> 23) & 1)
    j2 = 1 ^ s ^ ((delta >> 22) & 1)
    high = 0xf000 | (s << 10) | ((delta >> 12) & 1023)
    low = (0xd000 if call else 0x9000) | j1 << 13 | j2 << 11 | ((delta >> 1) & 2047)
    code = struct.pack("<HH",high,low)
    check_branch(site,code,target,"bl" if call else "b.w")
    return code


def check_branch(site,code,dest,opcode):
    cs = capstone.Cs(capstone.CS_ARCH_ARM,capstone.CS_MODE_THUMB|capstone.CS_MODE_MCLASS)
    cs.detail = True
    instructions = list(cs.disasm(code,BASE+site))
    require(len(instructions)==1 and instructions[0].mnemonic==opcode and
            instructions[0].operands[0].imm==dest, f"Bad branch at {site:#x}")


def build_image(original, symbols, code):
    require(len(original) == LENGTH and HASH(original) == ORIGINAL, "Unrecognized stock firmware")
    require(0 < len(code) <= 4096 and not any(original[0x13548:]),"Unexpected flash layout")
    result = bytearray(original)
    blocks = []
    def replace(site,expected,updated,name):
        require(len(expected)==len(updated) and result[site:site+len(expected)]==expected,
                f"Unexpected bytes at {site:#x}")
        result[site:site+len(updated)] = updated
        blocks.append(dict(offset=hex(site),size=len(updated),purpose=name))
    def reroute(site,old,name,call=True):
        target = symbols[name]
        require(BASE+CODE <= target < BASE+CODE+len(code),"Target outside patch")
        replace(site,bytes.fromhex(old),branch(site,target,call),name)
    # First extra RAM region originally has zero length. Keep all existing
    # symbols in place and reserve its added bytes from the RTOS allocator.
    for offset,reason in [(0x12d3c,"zero-initialized RAM end"),(0xe768,"heap start")]:
        replace(offset,struct.pack("<I",0x200042f0),struct.pack("<I",0x20004490),reason)
    reroute(0x7e3e,"00f039f8","reset_matrix")
    reroute(0x7e9c,"00f00cf8","debounce_keys")
    replace(0x3f20,bytes.fromhex("032b"),bytes.fromhex("592b"),"Count up to 90 held keys")
    reroute(0x2448,"064b1868","matrix_idle",False)
    reroute(0x24d6,"fff76dff","clear_on_switch")
    reroute(0x5140,"08f008fe","status_elapsed")
    reroute(0x29c0,"02f0defa","main_enabled")
    reroute(0x2fde,"09f091fd","via_custom")
    # Load 0x2f2 before deciding PA8. Skip the old unconditional off/save
    # path and the duplicate settings load, then resume at the stock pop.
    reroute(0x3c20,"05f098fd","start_lights")
    resume = bytes.fromhex("0be0")
    check_branch(0x3c24,resume,BASE+0x3c3e,"b")
    replace(0x3c24,bytes.fromhex("78b9"),resume,"Resume after lighting setup")
    reroute(0x30a8,"a1781a78","rollover_bridge")
    done = struct.pack("<H",0xe000 | (((0x2f58-0x30ac-4)//2) & 0x7ff))
    check_branch(0x30ac,done,BASE+0x2f58,"b")
    replace(0x30ac,bytes.fromhex("19b1"),done,"VIA rollover command response")
    reroute(0x7450,"06f0b0ba","send_and_set_rollover",False)
    for site, old in [(0x683e,"07f0f7f8"), (0x684a,"07f0d5f8")]:
        reroute(site,old,"action_bridge")
    for site, old in [(0x2d0c,"0af074be"), (0x2d22,"0af085be")]:
        replace(site-8,bytes.fromhex("1046"),bytes.fromhex("00bf"),"Preserve released keycode")
        reroute(site,old,"usb_release_keycode",False)
    reroute(0x11674,"25b15834","media_bridge",False)
    reroute(0x1160e,"6db10fb1","modifier_bridge",False)
    reroute(0x11660,"fff700fb","queue_control")
    reroute(0x118a4,"fff7def9","queue_control")
    reroute(0x118d2,"fff7c7f9","queue_control")
    reroute(0x10d12,"fff7a7bf","queue_control",False)
    reroute(0x111fa,"fff70ffd","exhausted_retries")
    reroute(0x1109c,"4ff48072","reconnect_bridge")
    replace(0x111de,bytes.fromhex("db431844"),bytes.fromhex("c01a00bf"),"Radio timeout across tick wrap")
    replace(0x114fe,bytes.fromhex("db431844"),bytes.fromhex("c01a00bf"),"Bluetooth elapsed time across wrap")
    replace(0x114c6,bytes.fromhex("10f1ff30"),bytes.fromhex("002800bf"),"Receiver elapsed time across wrap")
    reroute(0xc976,"b0fbf3f0","brightness_read")
    reroute(0xca4e,"b0fbf3f0","brightness_read")
    reroute(0xca9e,"a8b2120a","brightness_matrix")
    reroute(0x6450,"fdf75efd","process_with_release")
    reroute(0x643a,"fff7bfff","key_for_record")
    reroute(0x6a08,"00f0b8f9","action_for_record")
    reroute(0x1157c,"464a0223","key_bridge",False)
    reroute(0x111b2,"6b4c2378","flush_reports")
    # Return through the existing common epilogue after the new flush.
    skip = struct.pack("<H",0xe000 | ((0x111d4-0x111b6-4)//2))
    check_branch(0x111b6,skip,BASE+0x111d4,"b")
    replace(0x111b6,bytes.fromhex("d907"),skip,"flush epilogue")
    reroute(0x11872,"fff737fa","retry_slots")
    reroute(0x1188c,"fff732fa","retry_bitmap")
    replace(CODE,bytes(len(code)),code,"new Thumb code")
    require(len(result)==LENGTH, "Flash length changed")
    return bytes(result),blocks


def main():
    if not __debug__:
        raise SystemExit("Assertions required for emulator tests")
    os.umask(0o077)
    if len(sys.argv) != 2:
        raise SystemExit("Usage: build.py /path/to/original.bin")
    original = Path(sys.argv[1]).expanduser().read_bytes()
    require(HASH(original)==ORIGINAL,"Wrong firmware. Only this specific 0002 dump is supported.")
    symbols,code = build_code()
    image,edits = build_image(original,symbols,code)
    for bad in (original[:-256],original[:4096]+bytes([original[4096]^1])+original[4097:],image):
        try:
            build_image(bad,symbols,code)
        except ValueError as exc:
            require(str(exc)=="Unrecognized stock firmware","Unexpected rejection reason")
        else:
            raise RuntimeError("Unexpected input accepted")
    (OUT/"readback.bin").write_bytes(image)
    print(f"Patched code {len(code)} bytes, SHA-256 {HASH(image)}")
    from verify import run_checks
    checks = run_checks(original,image,edits)
    # The helper writes 256-byte pages starting at the vector table.
    # Only include pages up through the last changed one. It verifies
    # untouched trailing flash against the backup after the update.
    page_size = 256
    end = ((CODE+len(code)+page_size-1)//page_size)*page_size
    install = image[:end]
    require(install+original[end:]==image,"Truncation would change the installed image")
    dest = PROJECT/"dist/Firmware"
    dest.mkdir(parents=True,exist_ok=True)
    output = dest/IMAGE
    if output.exists() and output.read_bytes()!=install:
        raise FileExistsError("An installer with different contents already exists. Move it before rebuilding.")
    output.write_bytes(install)
    require(output.read_bytes()+original[end:]==image,"Saved installer failed validation")
    output.with_suffix(".bin.sha256").write_text(f"{HASH(install)}  {IMAGE}\n")
    # The hardware test applies only to the exact release bytes.
    tested = HASH(install) == TESTED_SHA256
    output.with_suffix(".json").write_text(json.dumps({
        "firmware":"Custom Firmware 1.0" if tested else "Modified local build",
        "board":"Akko 5075B VIA ANSI, 342D:E4D7, USB revision 0002",
        "status":("Tested on a physical Akko 5075B VIA and in ARM emulation." if tested else
                  "Passed emulation checks. Hardware testing is unconfirmed for these bytes."),
        "debounce":{"press_ms":5,"release_ms":8,"scope":"per switch","runtime_adjustable":False},
        "additional_ram_reserved":416, "thumb_code_bytes":len(code),
        "toolchain":"Arm GNU 13.3.rel1, Capstone 5.0.9, Unicorn 2.1.4",
        "source_sha256":{f:HASH((HERE/f).read_bytes()) for f in (
            "fix.c","bridge.S","patch.ld","build.py","build.sh","verify.py","audit.py",
            "power.py","via_board.py","Simulate.swift","SimulateVIA.swift","simulate.sh")},
        "original_sha256":ORIGINAL, "installed_flash_sha256":HASH(image),
        "install_file_sha256":HASH(install),"install_bytes":end,"page_size":page_size,
        "bytes":len(image),"edits":edits,"tests":checks
    },indent=2)+"\n")
    print(f"Installer {len(install)} bytes, SHA-256 {HASH(install)}")
    print(output)

if __name__=="__main__":
    main()
