# ES40 on the Ultra96-v2: the AXI shell, its registers, the build

The shell is Kodiak's `axi_is_the_worst` (`ip_hdl/`): its S00_AXI register file and M00_AXI DRAM
master are Kodiak's, unchanged; `ip_hdl/axi_is_the_worst_v1_0.v` instantiates `es40_soc` where
Kodiak has `kodiak_soc`.  Kodiak's register map is kept, so the ARM's `Driver` and the window
doorbells are the same; the ES40 gives a few Kodiak registers its own meaning.

## DRAM (offsets from S00 `base`, in the 496 MB the kernel reserves)

| offset | |
|---|---|
| `0x00000000` | guest RAM, pa = offset (256 MB, `es40_board_t` mem_bits 28): SRM's payload at `0x900000`, `pal/srom_stub` at its ELF addresses (`0xfef0000`..) |
| `0x1e000000` | the window's staging region: `prod` at +0x60, the capture ring at +0x200000 |

Cached PAs are below 2^32 (`PA_WIDTH`), so lane 0 of M00 never sees I/O space; every PA<43>
access goes to the window (lane 1).

## S00 registers the ES40 uses (32-bit word index)

| index | dir | ES40 meaning |
|---|---|---|
| `0x04` | W | control: [0] reset, [1] resume, [24] `reset_pal_en`, [25] `reset_palmode` |
| `0x05` | W | `resume_pc` (the stub's entry) |
| `0x06`, `0x08` | W | DRAM base, mask |
| `0x08` | R | magic `0x7370696d` |
| `0x09` | W | `reset_pal_base[31:0]` (Kodiak's `bp_pc`) |
| `0x0A` | W | `reset_i_ctl[31:0]` (Kodiak's `bp_wp_addr`) |
| `0x03` | R | status; [0] `ready_for_resume` |
| `0x20`-`0x23` | W | window ANS_LO, ANS_HI, ANS_SEQ, CONS |
| `0x20` / `0x21` | R | window `prod` / {`pend`, `pend_seq`} |
| `0x24` / `0x02` | W / R | HW_TOPDOWN select / value |
| `0x2A` | W | `alpha_eir[5:0]` = the Tsunami's irq_h<5:0> (Kodiak's `ext_irq`) |
| `0x2A` / `0x2B` | R | the PL cycle counter: the board model's clock |
| `0x28` / `0x29` | R | instructions retired |

## Clock

PL0 = 100 MHz (IOPLL 1500 MHz / 15, DIVISOR0 15; `setup_es40.tcl`); the build closes timing
at a real 10 ns target (2026-12-01: WNS +0.200).  On the MPSoC the PS sets the PL clocks, not the
bitstream: before running, set PL0 on the board with `devmem 0xFF5E00C0 32 0x01010F00` (100 MHz;
`0x01011E00` = 50 MHz for the older 50 MHz bits) and check it with `/home/root/freqmeter`.
`es40_arm --ns-per-cycle` must match the clock: 10 at 100 MHz (the default, 20, is for 50 MHz).

## Build

1. `AXPCORE=<tree> ./gen_es40_fpga.sh` (default: the submodule): sv2v of axpcore + `rtl/` into
   `hdl/mipscore.v` (the IP's one netlist file; the name is Kodiak's, so the IP never needs
   re-packaging), and `ip_hdl/*.v` beside it.  `hdl` is a symlink to
   `~/fpga/ultra96v2-electric-vlasic/ip_repo/axi_is_the_worst_1_0/hdl`.
2. `vivado -mode batch -source ~/fpga/ultra96v2-electric-vlasic/rebuild_es40.tcl -tclargs impl_11`
   (Kodiak's rebuild script, with its ipshared stale-cache guard).
3. On the board: build `arm/es40` (`make AXPCORE=... DRV=<naive-driver>`), set PL0 to 100 MHz, load
   the bitstream, then
   `es40_arm --ns-per-cycle 10 --srm cl67srmrom.exe --stub srom_stub --flash flash.rom --toy toy.rom --dpr dpr.rom [--dqa0 disk.img]`.
