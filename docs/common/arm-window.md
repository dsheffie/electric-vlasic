# The ARM-served I/O window

Both platforms put only the CPU in RTL.  Every uncached access the core makes goes to the board's C++
model through this window: on the FPGA the model runs on the Zynq's ARM, in co-sim it runs in the
testbench, and both drive it through the one servicer, `arm/common/win_service.h`.  It is Kodiak's
`arm_window` (itself Henry's `gio_window`) with the record re-laid for Alpha.

## PL side (`rtl/common/arm_window.sv`)

- **STORE** is posted: the core continues once the record is queued.
- **READ** holds the core's load until the ARM writes the answer, then its sequence number.  READs go
  through the same ring as stores, so the ARM sees a read after every earlier store.
- Records queue (4 deep) and are written to the capture ring in the staging region, 16 B each or as one
  64 B burst when four fill a ring line.  `prod` (records written) is published at staging `+0x60` after
  every READ, when the queue drains, and at least every 32 records.  The core is held while the ring is full.
- The SoC top answers the core's (tagged) memory bus: the window takes one I/O access at a time, and its
  answer waits for a cycle with no DRAM response.

## Record (16 bytes, little-endian)

| bits | field |
|------|-------|
| [13:0] | recno[13:0] — records are numbered 1, 2, 3, ...; the core waits on every READ, so 14 bits never alias |
| [54:14] | pa[43:3] — the whole physical quadword address the core issued |
| [62:55] | byte mask — lane *i* is the byte at pa + *i* |
| [63] | type — 0 STORE, 1 READ |
| [127:64] | lanes 0–7 — store data (zero for a READ) |

Why the whole PA: the board decodes all of it.  ES40 software reaches Tsunami I/O with PA<42:40> set as
well as PA<43> (`0xf01_fc00_03fd` is a PCI I/O port), and the 164LX's I/O space is PA<39>.  Kodiak's
record carried pa[35:3], recno[20:0] and a 2-bit type for SPARC's atomics; Alpha has no locked access to
I/O space, so one type bit is enough.

## ARM side

| | where |
|---|---|
| staging region | DRAM offset `0x1e000000` (16 MB) |
| capture ring | staging `+0x200000`, 65536 × 16 B; record *n* in slot (*n*−1) mod 65536 |
| `prod` | staging `+0x60` (PL-written) |
| doorbells | `ANS_LO` (lanes 0–3), `ANS_HI` (lanes 4–7), then `ANS_SEQ` (recno); `CONS` after each record |

`win_service_one()` drains one record: it checks the sequence and that the mask is one naturally aligned
1/2/4/8-byte access (all axpcore issues uncached), calls the board's `read`/`write`, and for a READ
answers with the value in its lanes.

No bus-error or retry answer: axpcore has no bus-error input (a Tsunami master abort reads as all ones,
which the model returns), and with no DMA engine the ARM never has to snoop the core, so it never NACKs a
held load.
