#!/usr/bin/env python3
"""kdcli.py : a minimal NT 4.0 kernel-debugger host for an Alpha target, over TCP
(the COM2 bridge of alpha_iss / es40_arm : --com2-tcp PORT, NT booted with
/DEBUG /DEBUGPORT=COM2).  Protocol from the NT4 DDK's kdapis (WINDBGKD.H,
PACKET.C): data packets "0000" type count id checksum data 0xAA, control
packets "iiii" type 0 id 0.

  usage: kdcli.py host:port [--break]
  it acks everything, continues module loads (printing name + base), and on
  an exception state change prints the exception, version, KiBugCheckData,
  the context and a symbolized stack scan, then reads commands from the FIFO
  /mnt/ssd/nt/kd/kdcmd :
     dd ADDR [N]   read N (default 64) dwords of virtual memory
     r             registers
     k [N]         stack scan (return addresses in loaded images)
     g             continue
     b             send a break-in
"""
import os, select, socket, struct, sys, time

LEAD, CLEAD, TRAIL, BREAKIN = b'0000', b'iiii', 0xAA, b'b'
T_STATE, T_MANIP, T_IO, T_ACK, T_RESEND, T_RESET = 1, 2, 3, 4, 5, 6
INITIAL_ID, SYNC_ID = 0x80800000, 0x800
ST_EXC, ST_LOAD = 0x3030, 0x3031
API_READ, API_GETCTX, API_CONT, API_VERSION = 0x3130, 0x3132, 0x3136, 0x3146
API_WBP, API_RBP = 0x3134, 0x3135
DBG_CONTINUE = 0x00010002
MANIP_SIZE = 12 + 40          # DBGKD_MANIPULATE_STATE : header + largest union member (GET_VERSION)
REGN = ['v0', 't0', 't1', 't2', 't3', 't4', 't5', 't6', 't7', 's0', 's1', 's2', 's3', 's4', 's5', 'fp',
        'a0', 'a1', 'a2', 'a3', 'a4', 'a5', 't8', 't9', 't10', 't11', 'ra', 't12', 'at', 'gp', 'sp', 'zero']

def log(*a):
    print(*a, flush=True)

class KD:
    def __init__(self, host, port):
        self.s = socket.create_connection((host, port))
        self.s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.buf = b''
        self.next_send = INITIAL_ID
        self.expected = INITIAL_ID
        self.modules = []        # (base, size, name)
        self.syms = None

    # ---- wire ----
    def recv_bytes(self, n, timeout=None):
        end = None if timeout is None else time.time() + timeout
        while len(self.buf) < n:
            t = None if end is None else max(0, end - time.time())
            r, _, _ = select.select([self.s], [], [], t)
            if not r:
                return None
            d = self.s.recv(65536)
            if not d:
                raise EOFError('target closed')
            self.buf += d
        out, self.buf = self.buf[:n], self.buf[n:]
        return out

    def control(self, typ, pid=0):
        self.s.sendall(CLEAD + struct.pack('<HHII', typ, 0, pid, 0))

    def send_data(self, typ, data):
        for attempt in range(10):
            hdr = struct.pack('<HHII', typ, len(data), self.next_send, sum(data) & 0xffffffff)
            self.s.sendall(LEAD + hdr + data + bytes([TRAIL]))
            # wait for the ack of this packet; data packets arriving meanwhile are queued
            while True:
                p = self.read_packet(timeout=5)
                if p is None:
                    break
                ptyp, pid, pdata = p
                if ptyp == T_ACK:
                    if pid == self.next_send:
                        self.next_send ^= 1
                        return True
                    continue
                if ptyp == T_RESEND:
                    break
                if ptyp == T_RESET:
                    self.next_send = self.expected = INITIAL_ID
                    break
                self.pending.append(p)
        log('kdcli: no ack for a packet')
        return False

    def read_packet(self, timeout=None):
        """one packet : (type, id, data) ; data packets are acked here"""
        while True:
            b = self.recv_bytes(1, timeout)
            if b is None:
                return None
            if b in (b'0', b'i'):
                rest = self.recv_bytes(3, 2)
                if rest is None or rest != b * 3:
                    continue
                hdr = self.recv_bytes(12, 2)
                if hdr is None:
                    continue
                typ, cnt, pid, ck = struct.unpack('<HHII', hdr)
                if b == b'i':
                    return (typ, pid, b'')
                data = self.recv_bytes(cnt, 5) if cnt else b''
                tr = self.recv_bytes(1, 5)
                if data is None or tr is None or tr[0] != TRAIL or (sum(data) & 0xffffffff) != ck:
                    self.control(T_RESEND)
                    continue
                self.control(T_ACK, pid & ~SYNC_ID)
                if (pid & SYNC_ID) or (pid & ~SYNC_ID) == self.expected:
                    self.expected = (pid & ~SYNC_ID) ^ 1
                    return (typ, pid, data)
                # a resent packet we already took : acked, dropped
            # anything else between packets (break-in echo, noise) is skipped

    # ---- manipulate ----
    def manip(self, api, body, extra=b''):
        m = struct.pack('<IHHI', api, 0, 0, 0) + body
        m = m + bytes(MANIP_SIZE - len(m))
        self.send_data(T_MANIP, m + extra)
        while True:
            p = self.pending.pop(0) if self.pending else self.read_packet(timeout=10)
            if p is None:
                log('kdcli: no reply to api %x' % api)
                return None, None
            typ, pid, data = p
            if typ == T_MANIP and struct.unpack_from('<I', data, 0)[0] == api:
                return data[:MANIP_SIZE], data[MANIP_SIZE:]
            if typ == T_IO:
                self.debug_io(data)

    def read_virt(self, addr, n):
        out = b''
        while n > 0:
            c = min(n, 2048)
            hdr, data = self.manip(API_READ, struct.pack('<III', addr & 0xffffffff, c, 0))
            if hdr is None:
                break
            st = struct.unpack_from('<I', hdr, 8)[0]
            got = struct.unpack_from('<I', hdr, 20)[0]
            if st != 0 or got == 0:
                break
            out += data[:got]
            addr += got
            n -= got
        return out

    def get_context(self):
        hdr, data = self.manip(API_GETCTX, struct.pack('<I', 0x3f))
        return data

    def version(self):
        hdr, _ = self.manip(API_VERSION, b'')
        if hdr is None:
            return None
        f = struct.unpack_from('<HHHHIIH', hdr, 12)
        return {'major': f[0], 'minor': f[1], 'proto': f[2], 'flags': f[3], 'kernbase': f[4],
                'psloaded': f[5], 'machine': f[6]}

    def bp_set(self, addr):
        hdr, _ = self.manip(API_WBP, struct.pack('<II', addr & 0xffffffff, 0))
        st = struct.unpack_from('<I', hdr, 8)[0]
        h = struct.unpack_from('<I', hdr, 16)[0]
        log('kdcli: bp %08x %s -> handle %d status %x' % (addr, self.sym(addr) or '', h, st))
        if st == 0:
            self.bps[h] = addr
        return h

    def bp_clear(self, h):
        self.manip(API_RBP, struct.pack('<I', h))
        self.bps.pop(h, None)

    def lookup(self, modsym):
        if '+' in modsym and '!' not in modsym:   # module+0xoffset
            m, off = modsym.split('+', 1)
            for base, size, name in self.modules:
                if name.lower() == m.lower():
                    return base + int(off, 16)
            return None
        if self.syms is None:
            self.load_exports()
        for a, n in self.syms:
            if n.lower() == modsym.lower():
                return a
        return None

    def cont(self):
        self.manip_noreply(API_CONT, struct.pack('<I', DBG_CONTINUE))

    def manip_noreply(self, api, body):
        m = struct.pack('<IHHI', api, 0, 0, 0) + body
        self.send_data(T_MANIP, m + bytes(MANIP_SIZE - len(m)))

    # ---- debug I/O (DbgPrint) ----
    def debug_io(self, data):
        api = struct.unpack_from('<I', data, 0)[0]
        if api == 0x3230:   # DbgKdPrintStringApi : length at +12, string after the 28-byte header
            n = struct.unpack_from('<I', data, 12)[0]
            txt = data[-n:] if n <= len(data) else data[28:]
            log('DbgPrint: ' + txt.decode('latin1', 'replace').rstrip())
        else:
            log('kdcli: debug-io api %x (not handled)' % api)

    # ---- symbols : exports of loaded images, read over the wire ----
    def load_exports(self):
        syms = []
        for base, size, name in self.modules:
            try:
                h = self.read_virt(base, 0x400)
                if h[:2] != b'MZ':
                    continue
                e = struct.unpack_from('<I', h, 0x3c)[0]
                opt = e + 24
                exp_rva, exp_sz = struct.unpack_from('<II', h, opt + 96)
                if not exp_rva:
                    syms.append((base, name + '!<base>'))
                    continue
                ed = self.read_virt(base + exp_rva, exp_sz)
                nfun, nname, afun, aname, aord = struct.unpack_from('<IIIII', ed, 20)
                def at(rva, fmt):
                    return struct.unpack_from(fmt, ed, rva - exp_rva)
                for i in range(nname):
                    nrva = at(aname + 4 * i, '<I')[0]
                    o = at(aord + 2 * i, '<H')[0]
                    frva = at(afun + 4 * o, '<I')[0]
                    s = ed[nrva - exp_rva:nrva - exp_rva + 64].split(b'\0')[0].decode('latin1')
                    syms.append((base + frva, '%s!%s' % (name, s)))
                syms.append((base, name + '!<base>'))
            except Exception as x:
                log('kdcli: exports of %s : %s' % (name, x))
        syms.sort()
        self.syms = syms

    def sym(self, a):
        if self.syms is None:
            self.load_exports()
        best = None
        for base, size, name in self.modules:
            if base <= a < base + size:
                best = name
        if best is None:
            return None
        lo, hi = 0, len(self.syms)
        while lo < hi:
            mid = (lo + hi) // 2
            if self.syms[mid][0] <= a:
                lo = mid + 1
            else:
                hi = mid
        if lo and self.syms[lo - 1][1].split('!')[0] == best:
            s = self.syms[lo - 1]
            return '%s+0x%x' % (s[1], a - s[0])
        return best

    # ---- reports ----
    def regs(self, ctx):
        ir = struct.unpack_from('<32Q', ctx, 256)
        fir = struct.unpack_from('<Q', ctx, 256 + 256 + 16)[0]
        psr = struct.unpack_from('<I', ctx, 256 + 256 + 24)[0]
        out = ['fir %016x  psr %08x  %s' % (fir, psr, self.sym(fir & 0xffffffff) or '')]
        for i in range(0, 32, 4):
            out.append('  '.join('%-4s %016x' % (REGN[j], ir[j]) for j in range(i, i + 4)))
        return '\n'.join(out), ir, fir

    def stack_scan(self, sp, n=160):
        mem = self.read_virt(sp, n * 8)
        lines = []
        for i in range(len(mem) // 8):
            v = struct.unpack_from('<Q', mem, 8 * i)[0]
            lo = v & 0xffffffff
            if (v >> 32) in (0, 0xffffffff):
                s = self.sym(lo)
                if s:
                    lines.append('  %08x : %016x  %s' % ((sp + 8 * i) & 0xffffffff, v, s))
        return '\n'.join(lines)

    def on_exception(self, data):
        pc = struct.unpack_from('<I', data, 16)[0]
        code, flags, rec, addr, nparm = struct.unpack_from('<IIIII', data, 20)
        hit = [h for h, a in self.bps.items() if a == (addr & 0xffffffff)]
        # a return-address breakpoint that re-arms a persistent one
        if code == 0x80000003 and hit and (addr & 0xffffffff) in self.rearm:
            orig = self.rearm.pop(addr & 0xffffffff)
            for h in hit:
                self.bp_clear(h)
            if self.hits.get(orig, 0) < self.max_hits:
                self.bp_set(orig)
            self.cont()
            return
        if code == 0x80000003 and hit:
            a = addr & 0xffffffff
            self.hits[a] = self.hits.get(a, 0) + 1
            log('(hit %d of %08x)' % (self.hits[a], a))
            log('=== BREAKPOINT %08x %s' % (addr, self.sym(addr) or ''))
            ctx = self.get_context()
            if ctx and len(ctx) >= 560:
                txt, ir, fir = self.regs(ctx)
                log(txt)
                log('stack scan from sp %016x :' % ir[30])
                log(self.stack_scan(ir[30] & 0xffffffff, 240))
                m = self.read_virt(ir[9] & 0xffffffff, 32)   # s0 : e.g. VIDEO_X86_BIOS_ARGUMENTS in s3.sys
                if len(m) == 32:
                    log('[s0] %s' % ' '.join('%08x' % x for x in struct.unpack('<8I', m)))
            for h in hit:
                self.bp_clear(h)
            # persistent : break at the return address, which re-arms this one
            if ctx and len(ctx) >= 560 and self.hits[a] < self.max_hits:
                ra = struct.unpack_from('<32Q', ctx, 256)[26] & 0xffffffff
                self.rearm[ra] = a
                self.bp_set(ra)
            self.cont()
            return
        info = struct.unpack_from('<%dI' % min(nparm, 15), data, 40)
        first = struct.unpack_from('<I', data, 100)[0]
        log('=== EXCEPTION code %08x at %08x (pc %08x) first-chance %d params %s' %
            (code, addr, pc, first, ' '.join('%08x' % x for x in info)))
        v = self.version()
        if v:
            log('version %d.%d proto %d flags %x kernbase %08x PsLoadedModuleList %08x machine %x' %
                (v['major'], v['minor'], v['proto'], v['flags'], v['kernbase'], v['psloaded'], v['machine']))
        bcd = self.read_virt(0x800fd2e0, 20)   # KiBugCheckData (gp+2304 of this SP6 ntoskrnl)
        if len(bcd) == 20:
            log('KiBugCheckData %s' % ' '.join('%08x' % x for x in struct.unpack('<5I', bcd)))
        ctx = self.get_context()
        if ctx and len(ctx) >= 560:
            txt, ir, fir = self.regs(ctx)
            log(txt)
            log('stack scan from sp %016x :' % ir[30])
            log(self.stack_scan(ir[30] & 0xffffffff))
        self.stopped = True

    def run(self, brk, bp_on_load=()):
        self.bp_on_load = list(bp_on_load)
        self.bps = {}
        self.rearm = {}
        self.hits = {}
        self.max_hits = 12
        self.pending = []
        self.stopped = False
        self.control(T_RESET)
        if brk:
            self.s.sendall(BREAKIN)
        fifo = '/mnt/ssd/nt/kd/kdcmd'
        if not os.path.exists(fifo):
            os.mkfifo(fifo)
        ffd = os.open(fifo, os.O_RDONLY | os.O_NONBLOCK)
        fbuf = b''
        while True:
            p = self.pending.pop(0) if self.pending else self.read_packet(timeout=0.5)
            if p is not None:
                typ, pid, data = p
                if typ == T_STATE:
                    st = struct.unpack_from('<I', data, 0)[0]
                    if st == ST_LOAD:
                        plen, base, procid, ck, size, unload = struct.unpack_from('<IIIIIB', data, 20)
                        path = data[-plen:].split(b'\0')[0].decode('latin1') if plen else '?'
                        name = path.replace('\\', '/').split('/')[-1]
                        log('%s symbols %-14s base %08x size %08x  (%s)' %
                            ('unload' if unload else 'load', name, base, size, path))
                        if not unload:
                            self.modules.append((base, size, name))
                            self.syms = None
                            for m, target in self.bp_on_load:
                                if name.lower() == m.lower():
                                    a = self.lookup(target)
                                    if a is None:
                                        log('kdcli: no symbol %s' % target)
                                    else:
                                        self.bp_set(a)
                        self.cont()
                    elif st == ST_EXC:
                        self.on_exception(data)
                    else:
                        log('kdcli: state change %x' % st)
                        self.cont()
                elif typ == T_IO:
                    self.debug_io(data)
                elif typ == T_RESET:
                    self.next_send = self.expected = INITIAL_ID
                    self.control(T_RESET)
            try:
                d = os.read(ffd, 4096)
            except BlockingIOError:
                d = b''
            if d:
                fbuf += d
                while b'\n' in fbuf:
                    line, fbuf = fbuf.split(b'\n', 1)
                    self.command(line.decode().split())

    def command(self, a):
        if not a:
            return
        log('kd> ' + ' '.join(a))
        if a[0] == 'g':
            self.stopped = False
            self.cont()
        elif a[0] == 'b':
            self.s.sendall(BREAKIN)
        elif a[0] == 'dd':
            addr = int(a[1], 16)
            n = int(a[2], 0) if len(a) > 2 else 64
            m = self.read_virt(addr, 4 * n)
            for i in range(0, len(m), 16):
                w = struct.unpack_from('<%dI' % (min(16, len(m) - i) // 4), m, i)
                log('%08x  %s' % (addr + i, ' '.join('%08x' % x for x in w)))
        elif a[0] == 'r':
            ctx = self.get_context()
            log(self.regs(ctx)[0])
        elif a[0] == 'k':
            ctx = self.get_context()
            ir = struct.unpack_from('<32Q', ctx, 256)
            log(self.stack_scan(ir[30] & 0xffffffff, int(a[1]) if len(a) > 1 else 160))
        elif a[0] == 'lm':
            for base, size, name in self.modules:
                log('  %08x %08x %s' % (base, size, name))
        else:
            log('kdcli: unknown command')

if __name__ == '__main__':
    host, port = sys.argv[1].rsplit(':', 1)
    # --bp-on-load MODULE=Mod!Symbol : a one-shot breakpoint set when MODULE loads
    bpl = [a.split('=', 1) for a in sys.argv[2:] if '=' in a]
    KD(host, int(port)).run('--break' in sys.argv, bpl)
