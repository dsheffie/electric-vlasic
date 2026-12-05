# NT 4.0 on the ES40

## axfb/ : the display miniport

`AXFB.SYS` is the NT 4.0 video miniport for axfb, our own trivial PCI framebuffer
(axpcore `axfb.hh`: PCI 4158:4642, BAR0 8 MB linear framebuffer, BAR1 registers).
GDI draws through the stock `framebuf.dll`. There's no VGA, no BIOS and no
engine, so NT never calls `VideoPortInt10`. That call runs the card's BIOS in
AlphaBIOS's x86 emulator, which is where the S3 path dies on the FPGA.

- `AXFB.C`: the miniport. It finds the device by PCI ID with
  `VideoPortGetAccessRanges` and offers 640x480, 800x600 and 1024x768 at 8,
  16 and 32 bpp. On Alpha the framebuffer **must** be mapped with
  `VIDEO_MEMORY_SPACE_DENSE`. Otherwise GDI's stores go to sparse space and
  the screen stays black.
- `AXFB.BAT`: builds it inside NT with MSVC 6.0 (Alpha) and the NT 4.0 DDK
  (cl/link with the DDK's Alpha flags), copies it to `system32\drivers` and
  imports `AXFB.REG`.
- `AXFB.REG`: the `axfb` service (Group "Video", Start 1, `framebuf` display
  driver, 640x480x8 default), and it disables `s3` (Start 4).

Run it with `--fb` (alpha_iss / es40_arm). On the FPGA, es40_arm hands BAR0
to the PL (S00 0x26, `es40_soc` `fb_decode`), which serves the framebuffer
from DDR at 0x18000000.

Screen, keyboard and mouse:
- **Board:** run `arm/es40/es40_vnc.sh start` (Xtightvnc on `:4`, VNC port
  5904, the board's VNC password file), then `es40_arm --fb --display :4`
  with `XAUTHORITY=/home/root/.es40vnc.auth`. Don't add `--fb-snap`. Its
  per-100 ms snapshot through the uncached mapping starves the window and NT
  stalls.
- **ISS:** `alpha_iss --fb --vnc PORT [--vnc-password PW]` is axpcore's own
  RFB server.

## tools/

- `kdcli.py`: a minimal NT kernel-debugger host over TCP (`--com2-tcp PORT`,
  NT booted `/DEBUG /DEBUGPORT=COM2 /BAUDRATE=19200`). It implements the
  protocol from the DDK's `src/krnldbg/kdapis`. It shows module loads, debug
  prints, exceptions with registers and a symbolized stack scan, breakpoints
  on module load (`MODULE=Mod!Sym` / `Mod+0xoff`), and `dd`/`r`/`k`/`g`/`b`/`lm`
  through a FIFO.
- `vncc.py`: a scripted RFB client for testing `--vnc`: `shot OUT.ppm`,
  `keys 'text{ret}{cad}'`, `move X Y [click]`.

The SCSI hammer that validated the ARM-side 53C810 on silicon is in the repo's
`tools/scsi_hammer`. It's a Linux initramfs `/init` that replays NT's CDB
trace, then runs random reads and writes against per-block hashes.
