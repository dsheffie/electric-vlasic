# Electric Vlasic platform spec

## common to both platforms
- [common/arm-window.md](common/arm-window.md) — the ARM-served I/O window: the PL side, the record format, the servicer

## ES40 (21264 + Tsunami)
- [es40/plan.md](es40/plan.md) — what is in RTL, what the board model covers, the FPGA steps
- [es40/fpga-regs.md](es40/fpga-regs.md) — the Ultra96 AXI shell: DRAM layout, S00 registers, clock, build
- [es40/scsi-53c810.md](es40/scsi-53c810.md) — proposal: the 53C810 as FPGA controller + ARM disk (henry's split)

## 164LX (21164A + Pyxis)
- [lx164/address-map.md](lx164/address-map.md) — physical address map, cacheability rule, 164LX board devices
- [lx164/plan.md](lx164/plan.md) — the OS ladder and board work per phase
- [lx164/firmware.md](lx164/firmware.md) — firmware images and manuals on hand, licenses, what they decide
