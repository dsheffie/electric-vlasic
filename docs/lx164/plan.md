# Electric Vlasic — the plan

The CPU-side phases (21164A PAL substrate, r9999 cache back-port, 8 KB pages, PAL TB fill) are in
axpcore's `PALCODE.md`.  This is the board-side ladder.  Every phase: ISS board model first, RTL SoC
in lockstep against it, and axpcore's user-mode regressions + csmith stay green.

| phase | goal | board work |
|-------|------|------------|
| 1 | Linux on the EB164-family OSF PAL, in the ISS (MILO-style: our loader places PAL + kernel, builds a non-SRM HWRPB, releases the cpu at PAL reset) | Pyxis CSRs, PCI config, PCI–ISA bridge, 8259s + the 0x804–0x806 summary regs, 8254, RTC, 16550 (super I/O) |
| 2 | the same Linux boot on the RTL SoC in Verilator, lockstep vs the ISS | `rtl/` for the phase-1 devices; SoC top instantiating axpcore |
| 3 | Linux to a shell on the Ultra96 | `ip_hdl/` AXI shell from henry, `~/fpga/ultra96v2-electric-vlasic`, console over the ARM, root disk image |
| 4 | AlphaBIOS, then Linux launched from it | flash ROM, NVRAM, keyboard controller, VGA, whatever PCI devices AlphaBIOS probes |
| 5 | Windows NT 4.0 (SP6), then FX!32 | the disk controller + display NT has drivers for on the 164LX *(decide)* |
| 6 | *bonus*: OpenVMS | the board's SRM console (VMS PAL personality); VAX FP in axpcore |

## first steps

1. this spec: address map ([address-map.md](address-map.md)), then a "minimum to boot Linux" page per
   device, each register cited to the Linux source or the reference manuals
2. move the system-mode ISS pieces out of axpcore (`alpha_iss.cc`: kernel loader, HWRPB builder,
   PAL-in-C, printk-buffer dump) into `sim/` here, linking axpcore's ISS cpu model
3. acquire: 21174 and AlphaPC 164LX technical reference manuals, the 21164A HRM, the EB164/LX164
   OSF PALcode source (MILO tree), and — for phase 4+ — an AlphaBIOS image for the 164LX
