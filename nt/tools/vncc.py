#!/usr/bin/env python3
"""vncc.py -- a scripted RFB client for testing the board's VNC server.

  vncc.py host:port shot OUT.ppm          one full frame to a PPM
  vncc.py host:port keys 'text' ...       type; {ret} {tab} {esc} {cad} (ctrl+alt+del)
  vncc.py host:port move X Y [click]      move the pointer (and left-click)
"""
import socket, struct, sys, time

KS = {'ret': 0xff0d, 'tab': 0xff09, 'esc': 0xff1b, 'bs': 0xff08,
      'ctrl': 0xffe3, 'alt': 0xffe9, 'del': 0xffff, 'shift': 0xffe1}


class C:
    def __init__(self, hp):
        h, p = hp.split(':')
        self.s = socket.create_connection((h, int(p)))
        assert self.rx(12).startswith(b'RFB 003.')
        self.s.sendall(b'RFB 003.008\n')
        n = self.rx(1)[0]
        types = self.rx(n)
        assert 1 in types, types
        self.s.sendall(b'\x01')
        assert struct.unpack('>I', self.rx(4))[0] == 0
        self.s.sendall(b'\x01')
        self.w, self.h = struct.unpack('>HH', self.rx(4))
        self.rx(16)
        self.rx(struct.unpack('>I', self.rx(4))[0])
        # raw + DesktopSize
        self.s.sendall(struct.pack('>BxHii', 2, 2, 0, -223))
        self.fb = bytearray(self.w * self.h * 4)

    def rx(self, n):
        b = b''
        while len(b) < n:
            c = self.s.recv(n - len(b))
            if not c:
                raise EOFError
            b += c
        return b

    def update(self, incremental=0):
        self.s.sendall(struct.pack('>BBHHHH', 3, incremental, 0, 0, self.w, self.h))
        t, _, n = struct.unpack('>BBH', self.rx(4))
        assert t == 0, t
        for _ in range(n):
            x, y, w, h, enc = struct.unpack('>HHHHi', self.rx(12))
            if enc == -223:
                self.w, self.h = w, h
                self.fb = bytearray(w * h * 4)
                continue
            assert enc == 0, enc
            d = self.rx(w * h * 4)
            for r in range(h):
                o = ((y + r) * self.w + x) * 4
                self.fb[o:o + w * 4] = d[r * w * 4:(r + 1) * w * 4]
        return n

    def ppm(self, path):
        out = bytearray()
        for i in range(0, len(self.fb), 4):
            out += bytes((self.fb[i + 2], self.fb[i + 1], self.fb[i]))
        with open(path, 'wb') as f:
            f.write(b'P6\n%d %d\n255\n' % (self.w, self.h) + out)

    def key(self, ks, down):
        self.s.sendall(struct.pack('>BBxxI', 4, 1 if down else 0, ks))

    def tap(self, ks):
        self.key(ks, 1)
        time.sleep(0.05)
        self.key(ks, 0)
        time.sleep(0.05)

    def keys(self, text):
        i = 0
        while i < len(text):
            if text[i] == '{':
                j = text.index('}', i)
                name = text[i + 1:j]
                i = j + 1
                if name == 'cad':
                    for k in ('ctrl', 'alt', 'del'):
                        self.key(KS[k], 1)
                        time.sleep(0.05)
                    time.sleep(0.2)
                    for k in ('del', 'alt', 'ctrl'):
                        self.key(KS[k], 0)
                        time.sleep(0.05)
                else:
                    self.tap(KS[name])
                continue
            c = text[i]
            i += 1
            shift = c.isupper() or c in '!@#$%^&*()_+{}|:"<>?~'
            if shift:
                self.key(KS['shift'], 1)
            self.tap(ord(c))
            if shift:
                self.key(KS['shift'], 0)

    def move(self, x, y, mask=0):
        self.s.sendall(struct.pack('>BBHH', 5, mask, x, y))


def main():
    c = C(sys.argv[1])
    cmd = sys.argv[2]
    if cmd == 'shot':
        c.update(0)
        c.ppm(sys.argv[3])
        print('%dx%d' % (c.w, c.h))
    elif cmd == 'keys':
        for t in sys.argv[3:]:
            c.keys(t)
    elif cmd == 'move':
        x, y = int(sys.argv[3]), int(sys.argv[4])
        c.move(x, y)
        if len(sys.argv) > 5 and sys.argv[5] == 'click':
            time.sleep(0.2)
            c.move(x, y, 1)
            time.sleep(0.1)
            c.move(x, y, 0)
    time.sleep(0.5)


if __name__ == '__main__':
    main()
