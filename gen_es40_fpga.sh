#!/usr/bin/env bash
# gen_es40_fpga.sh -- regenerate hdl/mipscore.v, the one Verilog file the
# ultra96v2-electric-vlasic "axi_is_the_worst" IP synthesizes (the IP was cloned
# from Kodiak's, whose component.xml lists mipscore.v; the name is kept so the IP
# never needs re-packaging), from the ES40 SoC RTL (rtl/common, rtl/es40) and
# the axpcore core, via sv2v.  Then copies the AXI wrapper (ip_hdl/*.v) next to it.
#
# Then synth with ~/fpga/ultra96v2-electric-vlasic/rebuild_es40.tcl (Vivado batch).
#
# AXPCORE=<tree> builds from a live axpcore checkout instead of the submodule
# (the submodule pin is what a committed build should use).
#
# Left out of the core: tb_* (testbenches), ev5_tb (21164 TB, not in the ES40),
# perfect_l1i (sim-only), tlb.sv (rv64's TLB, dead in axpcore: Vivado's front end
# elaborates every orphan top and its N=2 default recurses find_first_set forever).
set -eu
ROOT="$(cd "$(dirname "$0")" && pwd)"
AXPCORE="${AXPCORE:-$ROOT/axpcore}"
HDL="$ROOT/hdl"
[ -d "$HDL" ] || { echo "[gen_es40_fpga] ERROR: $HDL (symlink to the IP's hdl dir) missing" >&2; exit 1; }

echo "[gen_es40_fpga] axpcore @ $AXPCORE ($(git -C "$AXPCORE" rev-parse --short HEAD 2>/dev/null)$(git -C "$AXPCORE" diff --quiet 2>/dev/null || echo ' +local changes'))"
echo "[gen_es40_fpga] electric-vlasic @ $(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null)$(git -C "$ROOT" diff --quiet 2>/dev/null || echo ' +local changes')"

CORE=$(cd "$AXPCORE/rtl" && ls *.sv | grep -vE '^(tb_|ev5_tb|perfect_l1i|tlb\.sv)' | sed "s#^#$AXPCORE/rtl/#")
OUT="$(mktemp)"
sv2v -I"$AXPCORE/rtl" $CORE "$ROOT"/rtl/common/*.sv "$ROOT"/rtl/es40/*.sv > "$OUT"
[ -s "$OUT" ] || { echo "[gen_es40_fpga] ERROR: empty sv2v output" >&2; exit 1; }
if grep -q 'import "DPI-C"' "$OUT"; then
  echo "[gen_es40_fpga] ERROR: a DPI import reached the FPGA netlist" >&2
  exit 1
fi
cp "$OUT" "$HDL/mipscore.v"
rm -f "$OUT"
cp "$ROOT"/ip_hdl/*.v "$HDL"/
echo "[gen_es40_fpga] wrote hdl/mipscore.v ($(wc -c < "$HDL/mipscore.v") bytes, $(grep -c '^module' "$HDL/mipscore.v") modules) + $(ls "$ROOT"/ip_hdl/*.v | wc -l) wrapper files"
