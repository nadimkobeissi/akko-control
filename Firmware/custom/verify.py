"""Instruction-level regressions for the specific 5075B VIA image.

Only the original binary and locally built patched copy are executed, in an
in-memory Cortex-M3 model. No host USB or Bluetooth device is opened.
"""
import struct
from unicorn import Uc, UC_ARCH_ARM, UC_MODE_THUMB, UC_MODE_MCLASS, UC_HOOK_CODE
from unicorn.arm_const import (UC_CPU_ARM_CORTEX_M3, UC_ARM_REG_R0 as R0,
    UC_ARM_REG_SP as SP, UC_ARM_REG_LR as LR, UC_ARM_REG_PC as PC,
    UC_ARM_REG_BASEPRI as BASEPRI, UC_ARM_REG_R6 as R6)

F, R = 0x08000000, 0x20000000
STOP, STACK = 0x3fff0, R+0xb80
MATRIX = struct.Struct("<6H")
QUEUE = R + 0x38ec
A, N = 0x04, 0x11
BLUE = (1, 2, 3)
WIRELESS = (*BLUE,6)


class Board:
    trace_image = None
    unvisited = set()

    def __init__(self, firmware, mode=1):
        a = self.arm = Uc(UC_ARCH_ARM,UC_MODE_THUMB|UC_MODE_MCLASS)
        a.ctl_set_cpu_model(UC_CPU_ARM_CORTEX_M3)
        a.mem_map(F,0x40000)
        a.mem_map(R,0x8000)
        a.mem_map(0x1ffff000,4096)
        a.mem_map(0x40000000,0x1000)
        a.mem_write(0x1ffff200,struct.pack("<I",0x30002980))
        a.mem_write(F,firmware)
        if firmware is self.trace_image:
            def visit(a,pc,size,data):
                Board.unvisited.discard(pc-F)
            for site in sorted(self.unvisited):
                a.hook_add(UC_HOOK_CODE,visit,begin=F+site,end=F+site)
        a.mem_write(R+0x42f0,b"\xa5"*432)
        # Execute stock .data copy, .bss initialization and extra RAM setup.
        self.run(0x126,0x14e)
        self.run(0xe758)
        self.keymap = struct.unpack_from("<450H",firmware,0x120a6)
        self.pins = struct.unpack_from("<6I",firmware,0x1276c)
        self.raw = (0,)*6
        # The stock radio task's init includes peripheral I/O. Run only the
        # descriptor and payload ring initialization and set its config pointer.
        self.put32(0x30a8,R+0xc64)
        a.reg_write(R6,R+0x30a8)
        a.reg_write(R0+4,0)
        self.run(0x10d62,0x10d78)
        self.put8(0x3ebe,128)
        self.put8(0x3e60,mode)
        self.link(True)
        self.time(1000)

    def put32(self,offset,value):
        self.arm.mem_write(R+offset,struct.pack("<I",value & 0xffffffff))

    def put8(self,offset,value):
        self.arm.mem_write(R+offset,bytes([value]))

    def mem(self,offset,n):
        return bytes(self.arm.mem_read(R+offset,n))

    def word(self,offset):
        return struct.unpack("<I",self.mem(offset,4))[0]

    def run(self,start,stop=STOP,*args,callee_saved=False):
        a = self.arm
        a.reg_write(SP,STACK)
        a.reg_write(LR,(F+STOP)|1)
        for i,v in enumerate(args):
            if i<4: a.reg_write(R0+i,v)
            else: self.put32(STACK-R+(i-4)*4,v)
        saved = [a.reg_read(R0+i) for i in range(4,12)]
        try:
            a.emu_start((F+start)|1,F+stop,count=200000)
            assert a.reg_read(PC)==F+stop, "Execution failed to reach the expected return"
            if callee_saved:
                assert a.reg_read(SP)==STACK
                assert saved == [a.reg_read(R0+i) for i in range(4,12)]
        except Exception as e:
            raise RuntimeError(f"Entry {start:#x}, PC {a.reg_read(PC):#x}, SP {a.reg_read(SP):#x}") from e
        return a.reg_read(R0)

    def time(self,ms):
        # Feed the vendor's original 100 kHz tick-to-ms conversion. The
        # high part acts as its existing software offset for wrap tests.
        self.put32(0x2d48,0)
        self.put32(0x2d4c,ms & ~0xffff)
        self.put32(0x2d50,0)
        self.put32(0x4094,100*(ms & 0xffff))

    def link(self,online):
        # Actual status handler tails after the current-device test.
        self.arm.reg_write(R0+3,R+0xc64)
        if online: self.run(0x1109c,0x110a2)
        else: self.run(0x1107e,0x1108a)
        assert self.mem(0xc7d,1)[0] == int(online)

    def reset_matrix(self):
        self.arm.reg_write(R0+4,12)
        self.run(0x7e28,0x7e42,callee_saved=True)

    def scan(self,ms,rows):
        self.time(ms)
        changed = rows != self.raw
        self.raw = rows
        self.arm.mem_write(R+0x3ec0,MATRIX.pack(*rows))
        changed_out = self.run(0x7e9c,0x7ea0,R+0x3ec0,R+0x3ecc,6,int(changed),callee_saved=True)
        assert changed_out in (0,1)
        result = MATRIX.unpack(self.mem(0x3ecc,12))
        return changed_out,result

    def enable_gpio(self):
        # Supply only the electrical row levels and the GPIO settling wait.
        # Run the vendor column selection, scan, comparison and BL site.
        def sample(a,pc,n,data):
            col = a.reg_read(R6)
            levels = {0x40000010:0xffffffff,0x40000810:0xffffffff}
            for r,pin in enumerate(self.pins):
                if self.raw[r] & (1<<col):
                    levels[(pin & ~15)+0x10] &= ~(1<<(pin&15))
            for addr,value in levels.items(): a.mem_write(addr,struct.pack("<I",value))
        def wait(a,pc,n,data):
            a.reg_write(PC,a.reg_read(LR))
        self.arm.hook_add(UC_HOOK_CODE,sample,begin=F+0x7dbe,end=F+0x7dbe)
        self.arm.hook_add(UC_HOOK_CODE,wait,begin=F+0xe85c,end=F+0xe85c)

    def scan_gpio(self,ms,rows):
        self.time(ms)
        self.raw = rows
        self.run(0x7e54,0x7ea2)
        assert self.mem(0x3ec0,12) == MATRIX.pack(*rows)
        return MATRIX.unpack(self.mem(0x3ecc,12))

    def event(self,key,down):
        pos = self.keymap.index(key) % 90
        self.arm.mem_write(R+0x360,bytes([pos%15,pos//15,int(down),0,1,1,0,0]))
        return self.run(0x6450,0x6454,key,R+0x360,callee_saved=True)

    def factory_layout(self):
        # Install the factory tables in the vendor RAM mirror. Exercise
        # the real storage readers, layer cache, key lookup and dispatch.
        self.arm.mem_write(R+0x1530+0x30a,struct.pack(">450H",*self.keymap))
        dial=struct.unpack("<10H",self.arm.mem_read(F+0x12092,20))
        self.arm.mem_write(R+0x1530+0x68e,struct.pack(">10H",*dial))
        self.put8(0x1442,1)

    def physical(self,row,col,down):
        self.arm.mem_write(R+0x360,bytes([col,row,int(down),0,1,1,0,0]))
        self.run(0x6a24,STOP,R+0x360,callee_saved=True)

    def usage(self,key,down,nkro=1):
        return self.run(0x11558,STOP,key,int(down),1,0,nkro,callee_saved=True)

    def slots(self):
        return list(self.mem(0x30b2,6))

    def bitmap(self):
        return int.from_bytes(self.mem(0x30bd,14),"little")

    def drain(self):
        packets = []
        for _ in range(40):
            ptr = self.word(0x38b0)
            if ptr == self.word(0x38ac): return packets
            assert QUEUE <= ptr < QUEUE+320
            lo,hi = struct.unpack("<II",self.arm.mem_read(ptr,8))
            assert R+0x30d4 <= lo < hi <= R+0x38a4
            packets.append(bytes(self.arm.mem_read(lo,hi-lo)))
            self.run(0x10c1c)
        raise AssertionError("Queue did not empty")

    def flush(self):
        # Run only when the radio task reaches its scheduled send window.
        self.run(0x111b2,0x111d4)
        return self.drain()

    def radio_tick(self,ms):
        self.time(ms)
        self.arm.reg_write(R0+4,R+0x30a8)
        self.arm.reg_write(R6,self.mem(0x3e60,1)[0])
        self.run(0x1118a,0x111d4)
        return self.drain()

    def via(self,*data):
        # Stop just before the response is passed to the transport.
        assert 0 < len(data) <= 32
        self.arm.mem_write(R+0x200,bytes(data).ljust(32,b"\0"))
        self.run(0x2ea4,0x2f58,R+0x200,32)
        return self.mem(0x200,32)

    def hook(self,offset,fn):
        def intercept(a,pc,n,data):
            ret = fn(*(a.reg_read(R0+i) for i in range(4)))
            if ret is not None: a.reg_write(R0,ret)
            a.reg_write(PC,a.reg_read(LR))
        self.arm.hook_add(UC_HOOK_CODE,intercept,begin=F+offset,end=F+offset)

    def usb_capture(self):
        packets=[]
        # Use the actual host dispatcher and USB endpoint selection.
        # Stop at the RTOS transfer function below the HID framing.
        self.put32(0x2d3c,R+0x400)
        self.put32(0x404,F+0xe2a1)
        def capture(driver,endpoint,report,length):
            assert driver==R+0x429c and endpoint in (1,3)
            packets.append((endpoint,bytes(self.arm.mem_read(report,length))))
            return 0
        self.hook(0xf7c0,capture)
        return packets

    def fake_storage(self):
        eeprom=bytearray(4096)
        def read(ptr,addr,size,_):
            assert addr+size<=len(eeprom)
            self.arm.mem_write(ptr,bytes(eeprom[addr:addr+size]))
        def write(ptr,addr,size,_):
            assert addr+size<=len(eeprom)
            eeprom[addr:addr+size]=self.arm.mem_read(ptr,size)
        self.hook(0x8b50,read)
        self.hook(0x8b5a,write)
        return eeprom


def state(pos):
    return tuple((1 << (pos%15)) if pos//15 == r else 0 for r in range(6))


def bounce_trace(board,pos,gpio=False):
    edges = []
    prior = (0,)*6
    for t in range(36):
        raw = state(pos) if t in (1,2) or 5<=t<=20 else (0,)*6
        if gpio:
            value = board.scan_gpio(t,raw)
        else:
            changed,value = board.scan(t,raw)
            assert bool(changed) == (value!=prior)
        if prior != value:
            assert value in ((0,)*6,state(pos))
            edges.append((t,any(value)))
        prior = value
    return edges


def wireless_trace(board,key,repeat=3):
    board.factory_layout()
    other = 0x05 if key==A else A
    result=[]
    def step(code,down):
        row,col=divmod(board.keymap.index(code),15)
        board.physical(row,col,down)
        reports = board.flush()
        result.append((board.slots()[:2], [r[3:9] for r in reports if r[0]==1]))
    step(other,1)
    step(key,1)
    step(other,0)
    board.link(False)
    step(key,0)
    board.link(True)
    result.append((board.slots()[:2], [r[3:9] for r in board.flush() if r[0]==1]))
    for _ in range(repeat):
        step(key,1)
        step(key,0)
    return result


def delivery_trace(firmware,mode,nkro):
    """Connect the physical scanner and ordinary-key paths using the stock N
    mapping. Record the USB report before the host driver or packets copied
    into the radio ring at the original wireless task's time gates."""
    q=Board(firmware,mode)
    q.put8(0x3ebe,nkro<<7)
    q.factory_layout()
    if not mode: usb=q.usb_capture()
    q.enable_gpio()
    prior=(0,)*6
    edges=[]
    for t in range(45):
        rows=state(67) if t in (1,2) or 5<=t<=20 else (0,)*6
        cooked=q.scan_gpio(1000+t,rows)
        if cooked!=prior:
            pressed=bool(cooked[4]&(1<<7))
            q.physical(4,7,pressed)
            if not mode:
                assert len(usb)==1
                endpoint,report=usb.pop()
                assert endpoint==(3 if nkro else 1)
                held = bool(report[2+N//8] & (1<<(N%8))) if nkro else N in report[2:8]
                edges.append((t,held))
            prior=cooked
        if mode:
            for report in q.radio_tick(1000+t):
                assert report[0]==1
                edges.append((t,N in report[3:9]))
    return edges



def run_checks(stock,patched,edits):
    passed = []
    def ok(s):
        print(f"PASS  {s}",flush=True)
        passed.append(s)

    # Rebuild the original from unmodified regions. Aliases, padding, vector
    # table and unmanaged controller bytes must be bit-for-bit preserved.
    assert len(stock)==len(patched)==0x40000
    touched=set()
    for change in edits:
        start=int(change["offset"],16)
        addresses=set(range(start,start+change["size"]))
        assert not touched.intersection(addresses)
        touched.update(addresses)
    assert all(i in touched or x==y for i,(x,y) in enumerate(zip(stock,patched)))
    assert stock[:0x1c0]==patched[:0x1c0]
    assert stock[0x12092:0x12d30]==patched[0x12092:0x12d30]
    assert stock[0x12d40:0x13548]==patched[0x12d40:0x13548]
    ok("Full 256 KiB image with changes restricted to the listed regions")

    Board.trace_image=patched
    # These three blocks are two data literals and the appended section.
    # Require actual execution of every other changed stock site.
    sites={int(e["offset"],16) for e in edits}-{0xe768,0x12d3c,0x14000}
    Board.unvisited=sites.copy()

    for fw,heap in [(stock,0x42f0),(patched,0x4490)]:
        q=Board(fw)
        assert q.word(0x4064)==R+heap and q.word(0x4068)==R+0x7000
        assert q.mem(heap,16)==bytes([0xa5])*16
        assert not any(q.mem(0x42f0,heap-0x42f0))
        assert q.run(0xe770,STOP,32,8,0)==R+heap
        assert q.word(0x4064)==R+heap+32
        assert q.keymap[67]==N and q.keymap[360]==0x7c00
        assert q.run(0xdccc)==1000
    ok("Stock startup zeroes the extra 416 bytes and the heap starts after them")

    expected_old=[(2,True),(4,False),(6,True),(22,False)]
    expected_new=[(10,True),(29,False)]
    for fw,expected in [(stock,expected_old),(patched,expected_new)]:
        q=Board(fw,0)
        q.enable_gpio()
        assert bounce_trace(q,67,True)==expected
    ok("Full GPIO scan of a bouncing N produced two stock presses and one patched press")

    for mode in [0,*WIRELESS]:
        for nkro in (0,1):
            old = delivery_trace(stock,mode,nkro)
            new = delivery_trace(patched,mode,nkro)
            if mode in BLUE:
                assert old==[(8,True),(24,False)] and new==[(16,True),(32,False)],(old,new)
            else:
                assert old==expected_old and new==expected_new,(mode,old,new)
    ok("Joined scanner and scheduled report tests match the USB and receiver double press, with one Bluetooth press")

    for mode in [0,*WIRELESS]:
        q=Board(patched,mode)
        for pos in range(90):
            assert bounce_trace(q,pos)==expected_new,(mode,pos)
    ok("90 matrix positions in USB, BT1, BT2, BT3 and receiver modes")

    # Near-simultaneous edges, a noisy neighbor, legitimate repeats, short
    # transients, and millisecond wrap. No reset in between consecutive taps.
    q=Board(patched)
    prior=(0,)*6
    edges=[]
    for t in range(100):
        a,b = (t<18 or 34<=t<56), (t%2 and t<65)
        raw=(int(a),0,0,int(b),0,0)
        changed,value=q.scan(0xfffffff8+t,raw)
        if changed: edges.append((t,value[0]))
        assert not value[3] and bool(changed)==(prior!=value)
        prior=value
    assert edges==[(5,1),(26,0),(39,1),(64,0)],edges
    assert q.scan(110,(0x7fff,)*6)==(0,(0,)*6)
    assert q.scan(115,(0x7fff,)*6)==(1,(0x7fff,)*6)
    q.scan(116,(0,)*6)
    assert q.scan(123,(0,)*6)==(0,(0x7fff,)*6)
    assert q.scan(124,(0,)*6)==(1,(0,)*6)
    ok("Independent debounce, legitimate repeats, timer wrap and 90 simultaneous edges")

    for mode in WIRELESS:
        old=wireless_trace(Board(stock,mode),N,6)
        assert old[3][0]==[0,N] and old[4][1]==[]
        for i in range(5,len(old),2):
            assert old[i][0]==[N,N] and old[i+1][0]==[0,N]
            assert N in old[i+1][1][0]
    ok("Stock repeated N remained held across six taps after a filtered release")

    keys=sorted(set(k for k in q.keymap[:90] if 4<=k<=0xa4))
    assert len(keys)==74 and set(range(4,40)).issubset(keys)
    for mode in WIRELESS:
        q=Board(patched,mode)
        for key in keys:
            trace=wireless_trace(q,key,6)
            assert trace[3]==([0,0],[]), (mode,key,trace)
            assert trace[4]==([0,0],[bytes(6)]), (mode,key,trace)
            for i in range(5,len(trace),2):
                assert trace[i]==([key,0],[bytes([key])+bytes(5)]), (mode,key,trace)
                assert trace[i+1]==([0,0],[bytes(6)]), (mode,key,trace)
        assert q.mem(0x4490,16)==bytes([0xa5])*16
    ok("All 74 base-layer ordinary usages recover in all four wireless modes, six retaps each")

    # A release filtered by either board-level sleep flag must not be lost.
    for flag in [0x1350,0x1351]:
        q=Board(patched)
        q.event(N,1)
        assert q.flush()[0][3]==N
        q.put8(flag,1)
        q.event(N,0)
        assert q.flush()==[bytes([1])+bytes(8)]
        q.put8(flag,0)
        q.event(N,1)
        assert q.flush()[0][3]==N
        q.event(N,0)
        assert q.flush()==[bytes([1])+bytes(8)]
    q=Board(patched)
    for key in [A,N,0xe1]:
        q.event(key,1)
    q.flush()
    q.link(False)
    q.scan(500,state(67))
    q.reset_matrix()
    q.raw=(0,)*6
    assert q.mem(0x30b0,8)==bytes(8)
    assert q.flush()==[]
    q.link(True)
    assert q.flush()==[bytes([1])+bytes(8)]
    assert q.scan(600,state(67))==(0,(0,)*6)
    assert q.scan(605,state(67))==(1,state(67))
    ok("Filtered releases and wake-path reset clear stale keys, modifiers and pending timers")

    # Exercise the actual post-dispatch paths, including recovery from a
    # preexisting duplicate and a key held only in the overflow report.
    q=Board(patched)
    for key in range(4,0xa5):
        for k in [A,N,0x13]:
            if k!=key:
                q.usage(k,1)
                break
        q.usage(key,1)
        q.usage(k,0)
        q.usage(key,1)
        assert q.slots().count(key)==1
        q.usage(key,0)
        assert not any(q.slots())
    for key in range(4,112):
        q.arm.mem_write(R+0x30b2,bytes([key,0,key,key,0,key]))
        q.put8(0x30bd+key//8,1<<(key%8))
        q.usage(key,0,0)
        assert not any(q.slots()) and not q.bitmap()
    q.flush()
    for key in range(4,10): q.usage(key,1)
    q.usage(N,1)
    assert q.bitmap()==1<<N
    q.usage(A,0)
    q.usage(N,1)
    assert N not in q.slots() and q.bitmap()==1<<N
    q.usage(N,0,0)
    assert not q.bitmap()
    q.usage(A,1)
    q.usage(N,1,0)
    assert N not in q.slots() and not q.bitmap()
    q.usage(0x70,1)
    assert q.slots()==[4,5,6,7,8,9] and not q.bitmap()
    for key in range(4,10): q.usage(key,0)
    for key in range(0xe0,0xe8):
        q.usage(key,1)
        assert q.mem(0x30b0,1)[0]==1<<(key-0xe0)
        q.usage(key,0)
        assert q.mem(0x30b0,1)==b"\0"
    ok("161 ordinary wireless usages, 8 modifiers, duplicate cleanup and rollover boundaries")

    # Use the stock ring allocator to fill all 39 available descriptors.
    # A failed keyboard enqueue used to consume its dirty bit permanently.
    for image,fixed in [(stock,False),(patched,True)]:
        q=Board(image)
        for k in range(4,11): q.usage(k,1)
        q.flush()
        for i in range(39): assert q.run(0x10ce4)==1
        assert q.run(0x10ce4)==0
        for k in range(4,11): q.usage(k,0)
        assert q.mem(0x30ae,1)==b"\x03"
        q.run(0x111b2,0x111d4)
        assert q.mem(0x30ae,1)[0]==(3 if fixed else 0)
        assert len(q.drain())==39
        assert q.flush()==([b"\x01"+bytes(8),b"\x02"+bytes(14)] if fixed else [])
        assert q.flush()==[]
    ok("A full transmit queue loses both release reports on stock and retries both on custom firmware")

    q=Board(patched)
    for i in range(39): assert q.run(0x10ce4)==1
    for code in range(4,11): q.usage(code,1)
    q.put8(0x30ae,0)
    q.run(0x1185c)
    assert q.mem(0x30ae,1)==b"\x03"
    q.drain()
    assert q.flush()==[b"\x01"+bytes(8),b"\x02"+bytes(14)]
    ok("Vendor clear-all path also retries both report types")

    for prior in (0,0x20,0x30,0x50):
        q=Board(patched)
        q.arm.reg_write(BASEPRI,prior)
        q.usage(A,1)
        assert q.arm.reg_read(BASEPRI)==prior
        q.flush()
        assert q.arm.reg_read(BASEPRI)==prior
    ok("Cortex-M priority mask is restored on return from report updates")

    for fw in (stock,patched):
        q=Board(fw,0)
        for k in keys:
            assert q.event(k,1)==1 and q.event(k,0)==1, k
            assert not any(q.slots()) and q.bitmap()==0
    ok("Wired key events retain the original dispatch results for all 74 ordinary base usages")
    from audit import check_subsystems
    check_subsystems(stock,patched,ok)
    from power import check_lighting, check_radio
    check_lighting(stock,patched,ok)
    check_radio(stock,patched,ok)
    assert not Board.unvisited, [hex(i) for i in sorted(Board.unvisited)]
    ok(f"Emulator executed all {len(sites)} modified instruction sites in the original code region")
    Board.trace_image=None
    return passed
