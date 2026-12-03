# ES40 (21264 + Tsunami)

The CPU-side phases (PAL substrate, interrupts, the SROM stand-in, SRM from reset) are in axpcore's
`PALCODE.md`.  ES40-Emu is the golden reference for the board; axpcore's `es40_board_t` is the C++ board
model, in its ISS and behind the RTL.

## What is RTL, what is C++

| | where |
|---|---|
| the 21264 core, caches, TLBs, PAL substrate | axpcore (RTL) |
| guest DRAM (PA<43> = 0) | the FPGA's DRAM, through the core's tagged memory bus |
| everything in I/O space (PA<43> = 1): Cchip, Dchip, Pchips, TIG bus, flash, DPR, PCI config, the M1543C (8259s, 8254, RTC, COM1, 8042, FDC), IDE PIO | `es40_board_t` (C++), through the [ARM window](../common/arm-window.md) |
| the board's interrupt lines irq_h<5:0> | `alpha_eir`, written by whoever runs the board model |
| the PAL substrate's reset state (PALmode, PAL_BASE, I_CTL) | axpcore's `reset_*` ports (the SROM hand-off); control registers on the FPGA |

Not modelled: any DMA (IDE bus mastering, other PCI masters), CPUs 1–3 and their IPIs, VGA, network,
USB, machine checks.  Linux boots with PIO IDE; a DMA engine, when one is needed, follows Kodiak's
`dma_engine` behind a snoop shim.

The interval timer (Cchip MISC ITINTR) runs on the board model's clock; in co-sim that is the RTL cycle
count, so on the FPGA the ARM should read a cycle counter from the PL rather than wall time.

## Steps

1. **done** — `rtl/es40/es40_soc.sv` (axpcore + the PA<43> split + `rtl/common/arm_window.sv`), and
   `sim/es40/es40_tb` (axpcore's testbench driving the SoC, serving the window with
   `arm/common/win_service.h`).  Check: axpcore's directed, PAL and ES40 tests and the SRM boot match the
   device-op checker through the window.
2. **built** — the AXI shell (`ip_hdl/`, Kodiak's `axi_is_the_worst` with `es40_soc` in place of
   `kodiak_soc`; registers in [fpga-regs.md](fpga-regs.md)).
3. **written** — the ARM program (`arm/es40/`): loads SRM and the stub, sets the reset straps, runs
   `es40_board_t` behind `win_service_one()`, COM1 to the terminal, `alpha_eir` and the board's clock from
   the PL's cycle counter.
4. `~/fpga/ultra96v2-electric-vlasic` (a clone of Kodiak's project): SRM to `P00>>>` on silicon at 50 MHz, then 100 MHz;
   Linux and Tru64 5.0 (IDE, PIO) boot to userspace on silicon.
