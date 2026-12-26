"""Additional stock-versus-patched functional checks, with synthetic user data."""
import struct
import random
from verify import Board, A, N, WIRELESS, BLUE, R, STOP, state

MODES = (0,*WIRELESS)
EMPTY = (0,)*6
KEYUP = {1: bytes(8), 3: b"\x06"+bytes(31)}


def power(stock,patched,ok):
    for image,fixed in ((stock,False),(patched,True)):
        for mode in MODES:
            q=Board(image,mode)
            for k in range(4,9): q.event(k,True)
            assert q.word(0x1358)==(5 if fixed else 4)
            assert not q.run(0x243c)
            for k in range(4,8): q.event(k,False)
            assert q.run(0x2468)==int(not fixed)
            q.event(8,False)
            assert q.run(0x2468)
            q.scan(1100,state(67))
            assert q.run(0x243c)==int(not fixed)
            if fixed:
                q.scan(1105,state(67))
                q.scan(1106,EMPTY)
                assert not q.run(0x243c)
                q.scan(1114,EMPTY)
                assert q.run(0x243c)
            q.put8(0xca6,2)
            q.event(A,True)
            assert q.run(0x243c)==1
    ok("Five-key hold, last release, pending debounce and forced power transitions in five modes")

    for fw in (stock,patched):
        q=Board(fw)
        eeprom=q.fake_storage()
        for index,minutes in enumerate([0,1,3,5,10,20,30,2]):
            q.time(1000)
            q.put8(0x3e63,0x80)
            q.via(7,0,1,index)
            assert q.via(8,0,1)[3]==index
            assert eeprom[0x12]==(0x80 | (index<<1))
            threshold=1000+(minutes or 31)*60000
            q.time(threshold-1)
            assert q.run(0x2780)==0
            q.time(threshold)
            assert q.run(0x2780)==int(bool(minutes))
            q.put8(0xd4c,1)   # RGB recording suppresses the ordinary timeout
            assert q.run(0x2780)==0
            q.put8(0xd4c,0)
    ok("All eight sleep selections, their expiration boundaries and RGB recording override")


def usb(stock,patched,ok):
    for fw,fixed in ((stock,False),(patched,True)):
        for initial in (0,1):
            q=Board(fw,0)
            q.put8(0x3ebe,(initial<<7)|0x15)
            p=q.usb_capture()
            endpoint=3 if initial else 1
            q.run(0x2be8,STOP,N)
            assert p[0][0]==endpoint and p[0][1]!=KEYUP[endpoint]
            q.via(0x21,1,1-initial)
            assert q.via(0x21,0)[2]==(initial if fixed else 1-initial)
            q.run(0x2ca8,STOP,N)
            assert q.via(0x21,0)[2]==1-initial
            assert q.mem(0x3ebe,1)[0]&127==0x15
            if fixed:
                assert len(p)==2 and p[-1]==(endpoint,KEYUP[endpoint])
                assert q.mem(0x14d6,32)==bytes(32)
                q.run(0x2be8,STOP,A)
                q.run(0x2ca8,STOP,A)
                assert p[-1]==(4-endpoint,KEYUP[4-endpoint])
            else:
                assert len(p)==1 and any(q.mem(0x14d8,30))
            for flag in (0x1350,0x1351):
                q=Board(fw,0)
                q.put8(0x3ebe,initial<<7)
                p=q.usb_capture()
                assert q.event(N,1)
                q.run(0x2be8,STOP,N)
                q.put8(flag,1)
                assert not q.event(A,1)
                if q.event(N,0): q.run(0x2ca8,STOP,N)
                assert (p[-1]==(endpoint,KEYUP[endpoint]))==fixed
    ok("USB key-up before changing rollover in either direction and through both vendor input gates")

    q=Board(patched,0)
    p=q.usb_capture()
    q.run(0x2be8,STOP,0xe1)
    q.run(0x2be8,STOP,N)
    q.via(0x21,1,0)
    q.via(0x21,1,1) # cancel pending switch
    q.run(0x2ca8,STOP,N)
    assert p[-1][1]==bytes([6,2])+bytes(30)
    q.run(0x2ca8,STOP,0xe1)
    assert q.via(0x21,0)[2]==1
    assert len(p)==4 and p[-1]==(3,KEYUP[3])
    q.run(0x2be8,STOP,0xe1)
    q.via(0x21,1,0)
    q.run(0x2ca8,STOP,0xe1)
    assert q.via(0x21,0)[2]==0 and p[-1]==(3,KEYUP[3])
    q.run(0x2be8,STOP,N)
    assert p[-1]==(1,bytes([0,0,N])+bytes(5))
    ok("Pending rollover cancellation, modifier-only changes and NKRO prefix cleanup at the USB endpoint")


def media(stock,patched,ok):
    table=struct.unpack_from("<27H",stock,0x12e30)
    assert table==struct.unpack_from("<27H",stock,0x11c72)
    for fw,fixed in ((stock,False),(patched,True)):
        for mode in WIRELESS:
            q=Board(fw,mode)
            for k,v in ((0xa9,0xe9),(0xaa,0xea)):
                assert not q.event(k,1)
                assert q.drain()==[bytes([3,v,0])]
            q.event(0xa9,0)
            assert q.drain()==([] if fixed else [bytes([3,0,0])])
            assert q.mem(0x30ac,2)==bytes([0xea if fixed else 0,0])
            q.event(0xaa,0)
            assert q.drain()==[bytes([3,0,0])]
        for first,second,action,addr in [(0xa9,0xaa,0x4400,0x2d40),(0xa5,0xa6,0x4000,0x2d42)]:
            def usage(code):
                return table[code-0xa8] if code>=0xa8 else code-0x24
            for direct in (True,False):
                q=Board(fw,0)
                for k,down in ((first,1),(second,1),(first,0),(second,0)):
                    if direct: q.run(0x2be8 if down else 0x2ca8,STOP,k)
                    else:
                        q.arm.mem_write(R+0x200,bytes([0,0,down])+bytes(5))
                        q.run(0x6630,STOP,R+0x200,action|usage(k))
                    expected=usage(k) if down else (usage(second) if fixed and k==first else 0)
                    assert q.mem(addr,2)==struct.pack("<H",expected)
    ok("Overlapping volume and system keys on USB, and overlapping volume keys over wireless")

    q=Board(patched)
    for i,usage in enumerate(table):
        q.usage(0xa8+i,1)
        assert q.drain()==[struct.pack("<BH",3,usage)]
        q.usage(0xa8+i,0)
        assert q.drain()==[bytes([3,0,0])]
    for k in range(0xa5,0xa8):
        q.usage(k,1)
        assert q.drain()==[bytes([4,1<<(k-0xa5)])]
        q.usage(k,0)
        assert q.drain()==[bytes([4,0])]
    for fw,fixed in ((stock,False),(patched,True)):
        q=Board(fw)
        q.usage(0xa9,1)
        q.usage(0xa6,1)
        q.drain()
        for _ in range(39): assert q.run(0x10ce4)==1
        q.usage(0xa9,0)
        q.usage(0xa6,0)
        q.arm.mem_write(R+0x200,bytes([1,4,0,7,0]))
        assert q.run(0x10d04,STOP,R+0x200)==0
        assert len(q.drain())==39
        assert q.flush()==([bytes([3,0,0]),bytes([4,0]),bytes([7,1])+bytes(4)] if fixed else [])
        assert not q.flush()
    ok("27 media usages, three system keys and queue recovery without replaying pointer motion")

    for mode in WIRELESS:
        for fw,fixed in ((stock,False),(patched,True)):
            q=Board(fw,mode)
            q.usage(N,1)
            q.put32(0x30d0,-4 if mode in BLUE else -1)
            if mode in BLUE: assert q.radio_tick(3)==[]
            packets=q.radio_tick(4 if mode in BLUE else 0)
            assert packets==([bytes([1,0,0,N])+bytes(5)] if fixed else [])
    ok("Wireless scheduling at the precise tick deadline across 32-bit wrap")


def lighting(stock,patched,ok):
    for channel,base,limit in [(2,0x3ed8,150),(3,0x3ee0,104)]:
        for fw,fixed in ((stock,False),(patched,True)):
            q=Board(fw,0)
            q.put8(base,(1<<(channel-1))|1)  # enable solid color
            q.via(7,channel,4,36,184)
            assert q.via(8,channel,4)[3:5]==bytes([36,184])
            mismatches=0
            for level in range(limit+1):
                q.put8(base+3,level)
                via=q.via(8,channel,1)[3]
                q.via(7,channel,1,via)
                if q.mem(base+3,1)[0]!=level: mismatches+=1
            if fixed: assert mismatches==0
            else: assert mismatches>0
            levels=[]
            for setting in range(256):
                q.via(7,channel,1,setting)
                levels.append(q.mem(base+3,1)[0])
            assert levels==sorted(levels)
            assert levels[-1]==(103 if channel==3 and not fixed else limit)
            if fixed: assert set(levels)==set(range(limit+1))
            assert q.via(8,channel,4)[3:5]==bytes([36,184])
    ok("All 151 side and 105 main brightness levels round-trip, 256 inputs per zone, unchanged color")


def configuration(stock,patched,ok):
    for image in (stock,patched):
        q=Board(image,0)
        store=q.fake_storage()
        q.via(6)
        q.run(0x4afc)
        assert q.via(17)[1]==5 and q.via(8,0,2)[3]==4
        layout=struct.pack(">450H",*q.keymap)
        assert store[0x30a:0x68e]==layout
        assert store[0x22:0x2f2]==stock[0x1242a:0x126fa]
        for i,k in enumerate(q.keymap):
            layer,pos=divmod(i,90)
            row,col=divmod(pos,15)
            assert q.run(0x7a18,STOP,layer,(row<<8)|col)==k
            assert q.via(4,layer,row,col)[4:6]==k.to_bytes(2,"big")
        for layer in range(5):
            for clockwise in (0,1):
                old=0xa9 if clockwise else 0xaa
                assert q.via(20,layer,0,clockwise)[4:6]==bytes([0,old])
                value=bytes([0x01,4+layer*2+clockwise])
                q.via(21,layer,0,clockwise,*value)
                assert q.via(20,layer,0,clockwise)[4:6]==value
                assert q.run(0x7a18,STOP,layer,(0xfc+clockwise)<<8)==int.from_bytes(value,"big")
        for i in range(360):
            bank,pos=divmod(i,90)
            row,col=divmod(pos,15)
            value=(0x239d*i & 65535).to_bytes(2,"little")
            q.via(7,0,3,bank,row,col,*value)
            assert q.via(8,0,3,bank,row,col)[6:8]==value
            assert store[0x22+2*i:0x24+2*i]==value
        assert q.via(12)[1]==16 and q.via(13)[1:3]==b"\x09\x5e"
        # Round-trip the three bulk interfaces using their actual 32-byte
        # frames, including a final short chunk. No user macros are loaded.
        for get,set_,base,length,chunk in (
                ((18,),(19,),0x30a,900,28),
                ((8,0,4),(7,0,4),0x22,720,26),
                ((14,),(15,),0x6a2,0x95e,28)):
            before=store.copy()
            for pos in range(0,length,chunk):
                count=min(length-pos,chunk)
                addr=(pos>>8,pos&255,count)
                data=bytes((17*i+9)%256 for i in range(pos,pos+count))
                q.via(*set_,*addr,*data)
                start=len(get)+3
                assert q.via(*get,*addr)[start:start+count]==data
                assert store[base+pos:base+pos+count]==data
            assert store[:base]==before[:base] and store[base+length:]==before[base+length:]
    ok("450 factory assignments, 10 dial actions, 360 color slots and all keymap, color and macro chunks")


def dispatch(stock,patched,ok):
    for mode in MODES:
        for image,fixed in ((stock,False),(patched,True)):
            q=Board(image,mode)
            q.put8(0x1442,1)
            q.fake_storage()
            q.via(6)
            q.physical(4,7,1)
            q.flush()
            q.via(5,0,4,7,0,A)
            q.physical(4,7,0)
            if mode:
                assert (N in q.slots())!=fixed
            else:
                assert bool(q.mem(0x14d8+N//8,1)[0] & (1<<(N%8)))!=fixed
            if fixed:
                q.physical(4,7,1)
                if mode: assert q.slots()==[A,0,0,0,0,0]
                else: assert q.mem(0x14d8,30)==bytes([1<<A])+bytes(29)
                q.physical(4,7,0)
            q=Board(image,mode)
            q.factory_layout()
            q.put8(0x1446,1)
            q.physical(5,10,1)
            assert q.mem(0x1446,1)==b"\x03"
            q.hook(0x7d1c,lambda *_:None) # GPIO pin setup
            q.run(0x3b28)
            assert q.mem(0x1446,1)==bytes([1 if fixed else 3])
            assert q.word(0x1358)==0
    ok("Live N-to-A remap releases N first and matrix reset drops held Fn while retaining a selected layer")

    for mode in MODES:
        q=Board(patched,mode)
        q.factory_layout()
        for pos,k in enumerate(q.keymap[:90]):
            if k not in range(4,0xa5): continue
            row,col=divmod(pos,15)
            q.physical(row,col,1)
            q.flush()
            q.physical(5,10,1)
            q.physical(row,col,0)
            q.physical(5,10,0)
            q.flush()
            assert not any(q.mem(0x14d6,32)) and not any(q.slots())
            assert q.word(0x1358)==0 and q.mem(0x1446,1)==b"\0"
        for row,usage in [(0xfc,0xea),(0xfd,0xe9)]:
            q.physical(row,0,1)
            if mode: assert q.drain()==[bytes([3,usage,0])]
            else: assert q.mem(0x2d40,2)==bytes([usage,0])
            q.physical(row,0,0)
            if mode: assert q.drain()==[bytes([3,0,0])]
            else: assert q.mem(0x2d40,2)==bytes(2)
    ok("Full record dispatch across Fn transitions for every base typing key, plus both dial directions")


def macros(stock,patched,ok):
    for fw,fixed in ((stock,False),(patched,True)):
        q=Board(fw,0)
        q.put8(0x1442,1)
        storage=q.fake_storage()
        q.via(6)
        q.via(5,0,4,7,0x77,0)
        waits=[]
        q.hook(0xebee,lambda ticks,*_: waits.append(ticks))
        p=q.usb_capture()
        q.via(15,0,0,2,ord("n"),0)
        q.physical(3,1,1)
        q.physical(4,7,1)
        q.physical(4,7,0)
        assert q.word(0x1358)==int(fixed)
        q.physical(3,1,0)
        assert len(p)==4 and p[-1]==(3,KEYUP[3])
        assert waits==[100]*20
        payload=bytes([1,2,N,1,3,N,1,4])+b"123|"+bytes([1,1,A,0])
        for slot in range(16):
            waits.clear()
            p.clear()
            storage[0x6a2:]=bytes(0x95e)
            q.via(15,0,slot,len(payload),*payload)
            q.run(0xd47a,STOP,slot)
            assert len(p)==4 and p[-1]==(3,KEYUP[3])
            assert waits==[100]*(10+10+123+10+10+10)
        storage[-1]=255
        p.clear()
        q.run(0xd47a,STOP,15)
        assert not p
    ok("Macro release preserves a held key, all 16 slots execute down, up, delay and tap, and incomplete writes stay muted")


def timing(stock,patched,ok):
    empty=bytes([1])+bytes(8)
    for mode in WIRELESS:
        for image,fixed in ((stock,False),(patched,True)):
            q=Board(image,mode)
            q.factory_layout()
            q.physical(4,7,1)
            down=q.flush()
            q.link(False)
            q.physical(4,7,0)
            q.link(True)
            q.physical(4,7,1)
            p=q.flush()
            assert (p==[empty]+down)==fixed
            q.physical(4,7,0)
            assert q.flush()==[empty]
            q.usage(A,1)
            q.usage(A,0)
            assert (len(q.flush())==2)==fixed
        q=Board(patched,mode)
        for k in (*range(4,0xa5),*range(0xe0,0xe8)):
            q.usage(k,1)
            q.usage(k,0)
            p=q.flush()
            assert len(p)==2 and p[0]!=empty and p[1]==empty
            q.usage(k,1)
            assert q.flush()==[p[0]]
            q.usage(k,0)
            q.usage(k,1)
            assert q.flush()==[empty,p[0]]
            q.usage(k,0)
            assert q.flush()==[empty]
        for k in range(4,10): q.usage(k,1)
        q.flush()
        q.usage(N,1)
        q.usage(N,0)
        assert q.flush()==[b"\x02"+(1<<N).to_bytes(14,"little"),b"\x02"+bytes(14)]
        q.run(0x11558,STOP,0xe3,1,mode,1,1)
        assert not q.mem(0x30b0,1)[0]
    ok("Immediate reconnect retaps, sub-poll transitions for 161 keys, eight modifiers, overflow and GUI lock")


def radio(stock,patched,ok):
    for mode in WIRELESS:
        for image,fixed in ((stock,False),(patched,True)):
            q=Board(image,mode)
            frames=[]
            def capture(ptr,size,*_):
                frames.append(bytes(q.arm.mem_read(ptr,size)))
            q.hook(0xd7f4,lambda *_:0)  # UART RX FIFO empty
            q.hook(0xd7cc,capture)      # UART transmit
            def task(ms):
                q.time(ms)
                q.run(0x10e0c,STOP,mode,callee_saved=True)
            q.usage(N,1)
            task(1000)
            task(1001)
            assert len(frames)==1 and N in frames[0]
            q.put8(0x38a4,3) # acknowledge the press, then withhold all acknowledgments
            task(1002)
            q.usage(N,0)
            for t in range(1008,2000):
                task(t)
                if len(frames)>1 and not q.run(0x10df8): break
            assert t<1999 and len(frames)==52
            up=frames[-1]
            assert up[0]==0xa1 and up[1:-1]==bytes(8)
            assert frames[1:]==[up]*51
            q.link(False)
            task(2000)
            assert len(frames)==52
            q.link(True)
            task(2010)
            assert len(frames)==(53 if fixed else 52)
            assert frames[-1]==up
            q.put8(0x38a4,3)
            task(2011)
            q.link(True)
            task(2020)
            assert not q.run(0x10df8)
            # Start a transmit just before the millisecond clock wraps.
            q.usage(A,1)
            task(0xfffffffc)
            task(0xfffffffd)
            assert q.mem(0x38a4,1)[0]==1
            deadline=q.mem(0x11cc,1)[0]-3
            task(deadline)
            assert q.mem(0x38a4,1)[0]==1
            task(deadline+1)
            assert q.mem(0x38a4,1)[0]==(2 if fixed else 1)
    ok("Full radio task with 51 unanswered attempts, neutral report on reconnect and timeout at wrap")

    q=Board(patched)
    for k in (*range(4,11),0xa9,0xa6): q.usage(k,1)
    q.arm.mem_write(R+0x200,bytes([1,0,0,0,0]))
    q.run(0x10d04,STOP,R+0x200)
    q.flush()
    q.run(0x1185c)
    releases=[b"\x01"+bytes(8),b"\x02"+bytes(14),b"\x03"+bytes(2),b"\x07"+bytes(5),b"\x04\x00"]
    assert q.drain()==releases
    for packet in releases:
        q.arm.mem_write(R+0x38b8,packet)
        q.run(0x111fa,0x111fe)
    q.link(True)
    assert sorted(q.drain())==sorted(releases)
    q.arm.mem_write(R+0x38b8,b"\x01\x00\x00\x11"+bytes(5))
    q.run(0x111fa,0x111fe)
    q.link(True)
    assert not q.drain()
    ok("Clear-all and reconnect cover five report types without replaying a lost press")


def switch_mode(stock,patched,ok):
    for mode in WIRELESS:
        for nkro in (0,1):
            for image,fixed in ((stock,False),(patched,True)):
                q=Board(image,0)
                q.put8(0x1442,1)
                q.put8(0x3ebe,nkro<<7)
                q.put8(0x429c,4)
                q.fake_storage()
                q.via(6)
                # The stock mode controller and USB shutdown still execute.
                # Replace only peripheral control, scheduling, indications
                # and the USB enumeration that an external host supplies.
                for addr in [0xff08,0x108dc,0xea74,0x44b4,0xebee]:
                    q.hook(addr,lambda *_:None)
                q.hook(0xe220,lambda *_:q.put8(0x429c,4))
                q.hook(0xf7c0,lambda *_:0)
                q.physical(4,7,1)
                q.physical(4,0,1)
                assert q.mem(0x14d6,1)==b"\x02"
                q.run(0x24c4,STOP,0,mode,0,callee_saved=True)
                q.drain()
                assert q.mem(0x3e60,1)[0]==mode and q.mem(0x429c,1)[0]==1
                q.link(True)
                q.physical(4,7,0)
                q.physical(4,0,0)
                q.flush()
                q.run(0x24c4,STOP,mode,0,0,callee_saved=True)
                q.drain()
                assert q.mem(0x3e60,1)[0]==0 and q.mem(0x429c,1)[0]==4
                q.physical(3,1,1)
                report=q.mem(0x14d6,32)
                assert report[0]==(0 if fixed else 2)
                if nkro:
                    keys=int.from_bytes(report[2:],"little")
                    assert keys==(1<<A if fixed else (1<<A)|(1<<N))
                else:
                    assert {k for k in report[2:8] if k}==({A} if fixed else {A,N})
                q.physical(3,1,0)
                if fixed: assert not any(q.mem(0x14d6,32))
    ok("USB to each wireless mode and back, no stale Shift or N on either USB endpoint")


def serial_flash(q,store):
    """Run the actual settings journal and mirror against simulated SPI storage."""
    def read(addr,ptr,n,_):
        assert addr+n<=len(store)
        q.arm.mem_write(ptr,bytes(store[addr:addr+n]))
        return 0
    def program(addr,ptr,n,_):
        assert addr+n<=len(store)
        data=q.arm.mem_read(ptr,n)
        assert all(old&new==new for old,new in zip(store[addr:addr+n],data))
        store[addr:addr+n]=data
        return 0
    def erase(addr,*_):
        assert addr==0
        store[:]=b"\xff"*len(store)
        return 0
    q.hook(0x8ff4,lambda *_:0)
    q.hook(0x8ff8,erase)
    q.hook(0x9032,read)
    q.hook(0x906e,program)
    assert q.run(0x8d70)==1


def restart(stock,patched,ok):
    store=bytearray([255])*65536
    q=Board(stock,0)
    serial_flash(q,store)
    layout=struct.pack(">450H",*q.keymap)
    for i in range(0,900,28):
        d=layout[i:i+28]
        q.via(19,i>>8,i&255,len(d),*d)
    q.via(7,0,1,7)
    q.via(21,3,0,1,0,0x45)
    q.via(15,0,0,4,1,1,17,0)
    expected=q.mem(0x1530,4096)
    q=Board(patched,0)
    serial_flash(q,store)
    assert q.mem(0x1530,4096)==expected
    assert q.via(4,0,4,7)[4:6]==bytes([0,N])
    assert q.via(20,3,0,1)[4:6]==bytes([0,0x45])
    # Force the vendor's wear-leveling code to compact its log.
    wrapped=False
    for pos in range(0,720,26):
        previous=q.word(0x2530)
        d=bytes([0x51])*min(26,720-pos)
        q.via(7,0,4,pos>>8,pos&255,len(d),*d)
        wrapped |= q.word(0x2530)<previous
    assert wrapped
    expected=q.mem(0x1530,4096)
    for image in (patched,stock):
        q=Board(image,0)
        serial_flash(q,store)
        assert q.mem(0x1530,4096)==expected
        assert q.via(8,0,3,3,5,14)[6:8]==b"QQ"
    ok("Simulated SPI settings survive stock-to-patched restart, journal compaction and stock rollback")


def stress(patched,ok):
    rng=random.Random(5075)
    q=Board(patched)
    raw=[0]*90
    expected=[0]*90
    changed_at=[0]*90
    # Compare against a separate per-contact reference clock with uneven
    # sample intervals, including repeated ticks and both wrap boundaries.
    for now in (0xff80,0xffffff80):
        for _ in range(1600):
            now+=rng.randrange(4)
            for i in rng.sample(range(90),rng.randrange(8)):
                raw[i]^=1
                changed_at[i]=now
            for i in range(90):
                if now-changed_at[i]>=(5 if raw[i] else 8): expected[i]=raw[i]
            def rows(bits):
                return tuple(sum(bits[r+c]<<c for c in range(15)) for r in range(0,90,15))
            _,cooked=q.scan(now,rows(raw))
            assert cooked==rows(expected)
        q.reset_matrix()
        q.raw=EMPTY
        raw=[0]*90
        expected=[0]*90
        changed_at=[0]*90
    ok("3,200 uneven scan samples agree with a per-contact 5 ms press and 8 ms release reference")

    pool=[*range(4,40),*range(0xe0,0xe8)]
    for mode in WIRELESS:
        q=Board(patched,mode)
        desired=set()
        slots=set()
        overflow=set()
        mods=set()
        def verify_reports():
            nonlocal slots,overflow,mods
            for frame in q.flush():
                if frame[0]==1:
                    keys=[k for k in frame[3:] if k]
                    slots=set(keys)
                    assert len(slots)==len(keys)
                    mods={0xe0+i for i in range(8) if frame[1] & (1<<i)}
                else:
                    assert frame[0]==2
                    bits=int.from_bytes(frame[1:],"little")
                    overflow={i for i in range(112) if bits & (1<<i)}
            assert not (slots & overflow)
            assert slots|overflow|mods==desired
        for _ in range(1200):
            code=rng.choice(pool)
            down=code not in desired
            q.usage(code,down)
            if down: desired.add(code)
            else: desired.remove(code)
            if rng.randrange(4)==0: verify_reports()
        verify_reports()
        for code in sorted(desired): q.usage(code,0)
        desired.clear()
        verify_reports()
        assert q.mem(0x4490,16)==bytes([0xa5])*16
    ok("4,800 randomized overlapping wireless events agree with the simulated host, including overflow")


def check_subsystems(stock,patched,ok):
    power(stock,patched,ok)
    usb(stock,patched,ok)
    media(stock,patched,ok)
    lighting(stock,patched,ok)
    configuration(stock,patched,ok)
    dispatch(stock,patched,ok)
    macros(stock,patched,ok)
    timing(stock,patched,ok)
    radio(stock,patched,ok)
    switch_mode(stock,patched,ok)
    restart(stock,patched,ok)
    stress(patched,ok)
