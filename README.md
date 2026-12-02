# Electric Vlasic — Alpha platforms on an FPGA

> **Why "Electric Vlasic"?** DEC's Alpha chips are numbered EV4, EV5, EV56, EV6, ...  Officially "EV" was
> "Extended VAX"; the in-house reading was **Electric Vlasic**, a nod to the *Electric Pickle* experiment
> at DEC's Western Research Lab.

FPGA/RTL **systems-on-chip** that impersonate real DEC Alpha machines closely enough to run real Alpha
system software unmodified, built around the [**axpcore**](https://github.com/dsheffie/axpcore)
out-of-order Alpha core.  They are the Alpha siblings of **henry** (SGI IP22 on r9999) and **kodiak**
(SuperSPARC).  Two platforms share one structure:

| platform | CPU | core logic | golden reference | status |
|----------|-----|------------|------------------|--------|
| **ES40** (AlphaServer ES40) | 21264 / EV68 | 21272 "Tsunami" | ES40-Emu (SRM, AlphaBIOS, NT4, VMS) | SRM console from reset on the RTL, in lockstep; SoC + ARM window in co-sim |
| **164LX** (AlphaPC 164LX) | 21164A / EV56 | 21174 "Pyxis" | the ISS board model (no 21164 board emulator exists) | spec only |

The OS ladder on both: Linux, then the firmware's own boot flow (SRM / AlphaBIOS), then Windows NT 4.0
(+ FX!32), then OpenVMS.  See [docs/](docs/index.md).

**Core in RTL, platform in C++.**  As on Kodiak, the RTL SoC is the CPU plus a thin shell; the board's
devices are C++ models (axpcore's `es40_board_t` for the ES40) reached through an **ARM-served I/O
window**: every uncached access becomes a record in a ring in DRAM that the board program on the Zynq's
ARM answers ([docs/common/arm-window.md](docs/common/arm-window.md)).  The co-sim testbench runs the
ARM's own servicer source, so the FPGA's device path is checked in lockstep before it reaches silicon.

## Layout

```
electric-vlasic/
├── docs/            # common/ (the ARM window), es40/, lx164/ (address maps, firmware, plans)
├── axpcore/         # git submodule — the CPU (core RTL, PAL substrates, ISS, checker, ES40 board model)
├── rtl/
│   ├── common/      #   arm_window.sv — the ARM-served I/O window
│   ├── es40/        #   es40_soc.sv — axpcore + the PA<43> split + the window
│   └── lx164/       #   (to come)
├── arm/
│   ├── common/      #   win_service.h — the window's servicer (board program AND co-sim)
│   └── es40/        #   es40_arm — the ES40 board program (es40_board_t behind the window)
├── sim/
│   └── es40/        #   es40_tb — Verilator co-sim of es40_soc, lockstep vs axpcore's ISS
├── ip_hdl/          # the Ultra96 AXI shell (Kodiak's axi_is_the_worst around es40_soc)
└── gen_es40_fpga.sh # sv2v axpcore + rtl/ into the IP's netlist (hdl/ -> the IP's hdl dir)
```

Division of labour: everything CPU-side (core, caches, PAL substrates, the ISS cpu model, the lockstep
checker) lives in axpcore; everything board-side (SoC tops, the window, ARM programs, boot flows) lives
here.

## Getting it

```
git clone --recursive <this repo>
cd sim/es40 && make          # or: make AXPCORE=<a live axpcore tree>
```
