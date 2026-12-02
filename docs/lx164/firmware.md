# Firmware and media

Downloaded 2026-11-27 into `~/alpha-fw/164lx/` (kept outside the repo; `MD5SUMS` there).  Source:
GitHub `alphalinux/firmware`, directory `api/LX` (archived read-only by its owner Sep 2026), raw URLs
`https://raw.githubusercontent.com/alphalinux/firmware/master/api/LX/<file>`.

| file | what | md5 |
|------|------|-----|
| `LXbios_5.68-1.zip` → `lx164nt.rom` | **AlphaBIOS 5.68-1** for the 164LX (NT/ARC firmware; contains the firmware's own 21164 PAL) | zip f6e9adfa…, rom 0614e2f7b54762c39d3981bc249ffd3e |
| `lx164srm.rom` | **SRM console** (Unix/OSF + VMS PAL personalities) | 312ef47b297e1c5f60ea832825b23e1d |
| `lx164_v5_8.exe` = `fwupdate.exe` | flash update utility (identical bytes; the repo serves one file under both names) | 6a1ab9ee2b6cd7b0d1d25148e7d41834 |
| `fwreadme.txt` | 12-Oct-98 readme: SRM V5.3-3, **VMS PALcode V1.20-1, Unix PALcode V1.22-1** | 4e5856087c8317acf771019f87b70811 |
| `LX_TECH.pdf` | **AlphaPC 164LX technical reference manual** (123 pp) — the source for the *(verify)* items in [address-map.md](address-map.md) | 228d083c9b0683274755a17ca48f8aa4 |
| `LX_USER.pdf` | AlphaPC 164LX user's manual (138 pp) | 2e01fe00c80bd42827247c7ee65a3a4c |

The wiki states the last 164LX SRM is V5.8 and the last AlphaBIOS 5.7; the readme in hand says SRM
V5.3-3 — which revision `lx164srm.rom` actually is will be read from the image.  The flash holds one
console at a time (AlphaBIOS *or* SRM); on our platform both are just images we load.

## License

The AlphaBIOS kit's `license.txt` (DEC, 1994–97) grants permission to use, copy and distribute the
software and documentation for any purpose without fee, provided the Digital copyright and permission
notice are kept.  No license file accompanies the SRM image — treat it as not redistributable until
one is found.

## What the AlphaBIOS readme decides

- **NT boot/install devices** (5.68-1 `readme.txt`): IDE, Adaptec AHA-294x/394x, or **SYMBIOS 8xx**
  SCSI.  The board's own IDE is a **CMD646** (TRM §1.1.4), so the natural phase-5 disk is the
  onboard CMD646 — no add-in card to model, Linux has `cmd64x`/`pata_cmd64x`, and AlphaBIOS 5.66+
  uses the NT4 ATAPI driver.  Symbios 53C8xx stays the fallback (Linux `sym53c8xx`).
- AlphaBIOS runs x86 option ROMs through a built-in x86 BIOS emulator (history 5.63, 5.62-1a) — a
  VGA card's video BIOS is executed, which matters for the phase-4 display choice.
- 5.68-1 supports both 28F008SA and 28F008S5 flash parts — the flash device model must answer one
  of those IDs.

## Use in the plan

- phase 1 : the SRM image carries a real **OSF PAL (Unix PALcode V1.22-1)** for exactly this board —
  an alternative to building the EB164 OSF PAL from source; extracting it from the ROM is a task
- phase 4 : `lx164nt.rom` is the AlphaBIOS image
- phase 5 : **NT 4.0 Alpha ISO still needed** — the only NT ISO on hand is
  `~/code/jazz/j0/windows-nt40-mips.iso`, a MIPS-only build with no `\ALPHA` tree; FX!32 also needed
- phase 6 : the SRM image's VMS PALcode

## Other sources

- VOGONS "DEC Alpha Firmware Update CD-ROM (Mid-2000)", `v57.iso` (416 MB), has `ALPHAPC164*`
  folders with SRM and AlphaBIOS images — https://www.vogonsdrivers.com/getfile.php?fileid=1443 (not
  downloaded)
- Alpha/Linux wiki 164LX page — https://alphalinux.org/wiki/hardware:motherboards:pc164lx
