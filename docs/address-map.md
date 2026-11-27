# Physical address map — AlphaPC 164LX (21164A + 21174 Pyxis)

Source: Linux 5.10 `arch/alpha/include/asm/core_cia.h` (Pyxis is driven as a CIA variant, `DO_PYXIS_IO`)
and `arch/alpha/kernel/sys_cabriolet.c` (`lx164_mv`).  The kernel reaches these through kseg
(`IDENT_ADDR` = 0xfffffc0000000000, `asm/io.h`), so the offsets below **are physical addresses**.
Everything not cited from source is marked *(verify)* and must be checked against the 21174 and
AlphaPC 164LX technical reference manuals before RTL is written for it.

## Cacheability

Every Pyxis space below sits at PA ≥ 0x80_0000_0000, i.e. **PA<39> = 1 ⇒ non-cacheable I/O space**,
PA<39> = 0 ⇒ DRAM.  This is the single fixed high-PA-bit rule for uncached access (no range compare)
— it is what the back-ported r9999 L1D/L2 keys on.

## Pyxis spaces

| PA base          | space                                          | source (core_cia.h) |
|------------------|------------------------------------------------|---------------------|
| 0x00_0000_0000   | DRAM (size from the memory controller CSRs / HWRPB) | *(verify)*      |
| 0x80_0000_0000   | PCI sparse memory, region 1                    | `CIA_SPARSE_MEM`    |
| 0x84_0000_0000   | PCI sparse memory, region 2                    | `CIA_SPARSE_MEM_R2` |
| 0x85_0000_0000   | PCI sparse memory, region 3                    | `CIA_SPARSE_MEM_R3` |
| 0x85_8000_0000   | PCI sparse I/O (ISA ports live here)           | `CIA_IO`            |
| 0x86_0000_0000   | PCI dense memory                               | `CIA_DENSE_MEM`     |
| 0x87_0000_0000   | PCI configuration space (sparse)               | `CIA_CONF`          |
| 0x87_2000_0000   | PCI IACK / special cycle                       | `CIA_IACK_SC`       |
| 0x87_4000_0000   | general CSRs: REV, CTRL, CNFG, FLASH_CTRL, HAE_MEM, HAE_IO, CFG, CACK_EN, diag, perf, error regs | `CIA_IOC_*` |
| 0x87_5000_0000   | memory controller: MCR, MBA0..E, TMG0..2       | `CIA_IOC_MCR`, `_MBA*`, `_TMG*` |
| 0x87_6000_0000   | PCI windows + scatter-gather: TBIA, W0..3 BASE/MASK, T0..3 BASE, W_DAC, TB tags/pages | `CIA_IOC_PCI_*`, `_TB_*` |
| 0x87_8000_0900   | Pyxis reset                                    | `PYXIS_RESET`       |
| 0x87_A000_0000   | Pyxis interrupt controller: INT_REQ, INT_MASK (+0x40), HILO (+0xC0), ROUTE (+0x140), GPO (+0x180), INT_CNFG (+0x1C0), RT_COUNT (+0x200), INT_TIME (+0x240), IIC_CTRL (+0x2C0) | `PYXIS_INT_*` |
| 0x88_0000_0000   | byte/word (BWX) PCI memory                     | `CIA_BW_MEM`        |
| 0x89_0000_0000   | byte/word (BWX) PCI I/O                        | `CIA_BW_IO`         |
| 0x8A_0000_0000   | byte/word PCI config, type 0                   | `CIA_BW_CFG_0`      |
| 0x8B_0000_0000   | byte/word PCI config, type 1                   | `CIA_BW_CFG_1`      |

The 21164A has BWX, so Linux (`DO_PYXIS_IO`) uses the byte/word spaces rather than the sparse
encodings for I/O-port and config access *(verify which accessors take which path)*.  PCI DAC offset:
DRAM appears to PCI64 DAC at +2^40 (`PYXIS_DAC_OFFSET`).

## 164LX board devices

Board chips (164LX TRM `LX_TECH.pdf` §1.1.4–1.1.6, see [firmware.md](firmware.md)):

| chip | role |
|------|------|
| Intel **82378ZB** SIO | PCI–ISA bridge: 8259 pair, 8254 timer, 8237 DMA, NMI logic (PCI idsel 8) |
| **CMD646** | onboard PCI IDE, two EIDE connectors J6/J7 (PCI idsel 11) |
| SMC **FDC37C935** | super I/O: keyboard/mouse controller, floppy, two 16550-class UARTs, parallel port, TOY clock (RTC) |
| 2 × AMD MACH210 PLDs | interrupt logic: PCI interrupt registers at ISA 0x804–0x806 |
| 1 MB flash | firmware (AlphaBIOS or SRM), 28F008SA / 28F008S5 |
| 2 MB L3 Bcache | board-level cache (not modelled — the SoC's own L2 stands in) |

ISA I/O map (TRM table 4-1):

| port | use |
|------|-----|
| 000–00F | 8237 DMA #1 |
| 020–021 | 8259 PIC #1 |
| 040–043 | 8253/8254 timer |
| 060–061 | Ubus IRQ12 and NMI control (keyboard controller data/status at 060/064 *(verify)*) |
| 070 | CMOS RAM address + NMI mask (TOY clock in the FDC37C935) |
| 080–08F | DMA page registers |
| 0A0–0A1 | 8259 PIC #2 |
| 0C0–0DF | 8237 DMA #2 |
| 2F8–2FF | COM2 |
| 370–377 | secondary floppy |
| 3BC–3BF | LPT1 |
| 3F0–3F7 | primary floppy |
| 3F8–3FF | COM1 |
| 800 | FLASH_ADR19 (selects the upper/lower 512 KB of flash) |
| 801 | 164LX configuration register |
| 804–806 | PCI interrupt registers (read by Linux `cabriolet_device_interrupt`, `sys_cabriolet.c:67`) |

Flash ROM sits at FFF8.0000–FFFF.FFFF on the ISA bus: a 512 KB window double-mapped to 1 MB through
FLASH_ADR19 (TRM §4.3.5).

Interrupts: the 164LX does *not* use Pyxis's internal INT_REQ/INT_MASK (the SX164 and Miata do,
`irq_pyxis.c`); `lx164_mv` reads the PLD registers at 0x804–0x806 plus the cascaded 8259s, `nr_irqs`
= 35 (TRM §4.4, Linux `sys_cabriolet.c`).

PCI idsel map (`alphapc164_map_irq`): idsel 5/6/7/9 = slots 2/0/1/3, 8 = SIO, 10 = USB, 11 = IDE.

## The CPU side (in axpcore, recorded here for the boot contract)

- 21164A PAL substrate.  One encoding confirmed from source: `hw_mfpr $0,icsr` = **0x64000118**
  and `hw_mtpr $0,icsr` = **0x74000118** (`sys_sx164.c`, the PCA56 MVI fix-up) — opcode 0x19/0x1D
  with the IPR number (ICSR = 0x118) in insn<15:0>.
- OSF PAL personality for Linux; the HWRPB is how firmware describes the platform to the kernel.
