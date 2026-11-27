# Electric Vlasic — an AlphaPC 164LX on an FPGA

> **Why "Electric Vlasic"?** DEC's Alpha chips are numbered EV4, EV5, EV56, ...  Officially "EV" was
> "Extended VAX"; the in-house reading was **Electric Vlasic**, a nod to the *Electric Pickle* experiment
> at DEC's Western Research Lab.  This board carries an EV56.

An FPGA/RTL **system-on-chip** that impersonates a **DEC AlphaPC 164LX** (21164A CPU + 21174 "Pyxis"
core logic) closely enough to run real Alpha system software unmodified, built around the
[**axpcore**](https://github.com/dsheffie/axpcore) out-of-order Alpha core.  It is the Alpha sibling of
**henry** (SGI IP22 on r9999) and **kodiak** (SuperSPARC).

The OS ladder (see [docs/plan.md](docs/plan.md)):

1. **Linux** on Digital's OSF PALcode — source access everywhere, so it is the debug vehicle
2. **AlphaBIOS**, then Linux launched from it — the firmware's own 21164 PAL, the step toward NT
3. **Windows NT 4.0 + FX!32**
4. *bonus* : **OpenVMS** (SRM console)

Like henry, this repo is **documentation-first**: [`docs/`](docs/) is the platform specification, and the
RTL and the ISS board model are built against it.  There is no emulator for a 21164 board to act as the
golden reference (qemu models only 21264 systems), so the **ISS board model is the reference** and the RTL
SoC runs in lockstep co-simulation against it.

## Layout

```
electric-vlasic/
├── docs/        # the platform spec: address map, minimum-to-boot per block, plan
├── axpcore/     # git submodule — the CPU (core RTL, 21164A PAL substrate, ISS cpu model)
├── rtl/         # (to come) Pyxis + board devices + the SoC top instantiating axpcore
├── sim/         # (to come) ISS board model, Verilator SoC co-sim, console client
└── ip_hdl/      # (to come) the Ultra96 AXI shell, from henry
```

Division of labour: everything CPU-side (core, caches, the 21164A PAL substrate, the ISS cpu model) lives
in axpcore; everything board-side (Pyxis, ISA devices, firmware loading, HWRPB, boot flows) lives here.

## Getting it

```
git clone --recursive <this repo>
```
