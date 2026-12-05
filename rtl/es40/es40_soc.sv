// -----------------------------------------------------------------------------
// es40_soc.sv -- Electric Vlasic's ES40 platform (AlphaServer ES40: a 21264 on a
// Tsunami chipset): top level.
//
// Wraps axpcore (core_l1d_l1i, the axpcore submodule).  "Core in RTL, platform
// in C++": the board is es40_board_t (axpcore's C++ ES40 model), served through
// the ARM window (rtl/common/arm_window.sv) as Kodiak serves its sun4m devices.
// The core's memory bus splits on cacheability, which axpcore makes PA<43>
// alone (mem_req_uncached) :
//   PA<43> = 0 : guest DRAM -- passes through on the external memory bus,
//                tagged, several in flight, exactly as the core issues it.
//   PA<43> = 1 : I/O space (Cchip/Dchip/Pchip CSRs, PCI memory/I/O/config,
//                the TIG bus) -- one access at a time through the window.
// axpcore issues an uncached access only non-speculatively, and every access,
// store included, gets a response; the window answers a posted store at once
// and a load when the ARM writes its answer.  Window and DRAM responses share
// the core's one response port: a DRAM response goes first, the window's waits.
//
// The board's interrupt lines (irq_h<5:0>) come in on alpha_eir, written by
// whoever runs the board model (the ARM, or the co-sim testbench).
//
// The ports are the core's, under the same names (the memory-bus group now
// being the DRAM side), so the co-sim testbench drives the SoC as it drove the
// bare core, plus the window's doorbells and lane 1.
//
// Lane 1 (mem2_*: M00's second request engine, one access outstanding, 16B or
// 64B beats, any offset in the FPGA's DRAM window) is shared by mem_arbiter
// between the window's staging writes and the DMA path: dma_mover (one channel,
// guest DRAM <-> staging) behind dma_snoop_shim, which snoops every guest beat
// out of the core's caches through the L2 snoop port (docs/es40/scsi-53c810.md,
// step 3).  Guest RAM is at offset = PA (below 0x10000000) and staging at
// 0x1e000000, so a lane-1 address is the PA either way.  The mover's command
// port (dma_cmd_*) is a top-level port until sym810.sv drives it.
//
// GENERATED port list: mirrors axpcore core_l1d_l1i.sv; regenerate it when the
// core's ports change.
// -----------------------------------------------------------------------------
`include "machine.vh"

module es40_soc
  (
	clk,
	reset,
	syscall_emu,
	core_state,
	l1i_state,
	l1d_state,
	l2_state,
	mmu_state,
	rob_ptr,
	memq_empty,
	putchar_fifo_out,
	putchar_fifo_empty,
	putchar_fifo_pop,
	putchar_fifo_wptr,
	putchar_fifo_rptr,
	took_exc,
	took_exc_cause,
	paging_active,
	page_table_root,
	extern_irq,
	alpha_eir,
	reset_pal_en,
	reset_palmode,
	reset_pal_base,
	reset_i_ctl,
	resume,
	resume_pc,
	in_flush_mode,
	ready_for_resume,
	branch_pc,
	branch_pc_valid,
	branch_fault,
	l1i_cache_accesses,
	l1i_cache_hits,
	l1d_cache_accesses,
	l1d_cache_hits,
	l2_cache_accesses,
	l2_cache_hits,
	pmu_sel,
	pmu_value,
	l1i_tlb_accesses,
	l1i_tlb_hits,
	l1d_tlb_accesses,
	l1d_tlb_hits,
	mem_req_valid,
	mem_req_addr,
	mem_req_tag,
	mem_req_store_data,
	mem_req_opcode,
	mem_req_mask,
	mem_req_uncached,
	mem_rsp_valid,
	mem_req_gnt,
	mem_rsp_tag,
	mem_rsp_load_data,
	alloc_valid,
	alloc_two_valid,
	iq_one_valid,
	iq_none_valid,
	in_branch_recovery,
	retire_reg_ptr,
	retire_reg_data,
	retire_reg_valid,
	retire_reg_two_ptr,
	retire_reg_two_data,
	retire_reg_two_valid,
	retire_valid,
	retire_two_valid,
	rob_empty,
	retire_pc,
	retire_two_pc,
	monitor_ack,
	took_irq,
	got_break,
	got_ud,
	got_bad_addr,
	got_monitor,
	inflight,
	epc,
	restart_ack,
	priv,
	pending_irq,
	win_cons,
	win_ans_lo,
	win_ans_hi,
	win_ans_seq,
	win_prod,
	win_pend,
	win_pend_seq,
	mem2_req_valid,
	mem2_req_addr,
	mem2_req_opcode,
	mem2_req_store_data,
	mem2_req_mask,
	mem2_rsp_valid,
	mem2_rsp_load_data,
	dma_cmd_valid,
	dma_cmd_to_guest,
	dma_cmd_gpa,
	dma_cmd_spa,
	dma_cmd_len,
	dma_busy,
	dma_done,
	sym_rtl,
	fb_decode,
	sym_cfg_cmd,
	sym_io_base,
	sym_mem_base,
	sym_win_en,
	sym_win_sg,
	sym_win_base,
	sym_win_mask,
	sym_win_tba,
	sym_ns_per_cycle,
	sym_irq,
	sym_insn_done,
	sym_insn_dsp,
	sym_acc_done,
	sym_acc_st,
	sym_acc_pa,
	sym_acc_mask,
	sym_acc_wdata,
	sym_acc_rdata,
	sym_dbg_regs,
	sym_dbg_carry
   );
   input logic  clk;
   input logic  reset;
   input logic  syscall_emu;
   output logic [4:0] core_state;
   output logic [3:0] l1i_state;
   output logic [3:0] l1d_state;
   output logic [4:0] l2_state;
   output logic [3:0] mmu_state;
   output logic [`LG_ROB_ENTRIES-1:0] rob_ptr;
   output logic  memq_empty;
   output logic [7:0] putchar_fifo_out;
   output logic  putchar_fifo_empty;
   input logic  putchar_fifo_pop;
   output logic [3:0] putchar_fifo_wptr;
   output logic [3:0] putchar_fifo_rptr;
   output logic  took_exc;
   output logic [4:0] took_exc_cause;
   output logic  paging_active;
   output logic [63:0] page_table_root;
   input logic  extern_irq;
   input logic [5:0] alpha_eir;
   input logic  reset_pal_en;
   input logic  reset_palmode;
   input logic [63:0] reset_pal_base;
   input logic [63:0] reset_i_ctl;
   input logic  resume;
   input logic [(`M_WIDTH-1):0] resume_pc;
   output logic  in_flush_mode;
   output logic  ready_for_resume;
   output logic [(`M_WIDTH-1):0] branch_pc;
   output logic  branch_pc_valid;
   output logic  branch_fault;
   output logic [63:0] l1i_cache_accesses;
   output logic [63:0] l1i_cache_hits;
   output logic [63:0] l1d_cache_accesses;
   output logic [63:0] l1d_cache_hits;
   output logic [63:0] l2_cache_accesses;
   output logic [63:0] l2_cache_hits;
   input logic [4:0] pmu_sel;
   output logic [47:0] pmu_value;
   output logic [63:0] l1i_tlb_accesses;
   output logic [63:0] l1i_tlb_hits;
   output logic [63:0] l1d_tlb_accesses;
   output logic [63:0] l1d_tlb_hits;
   output logic  mem_req_valid;
   output logic [`IO_PA_WIDTH-1:0] mem_req_addr;
   output logic [`LG_L2_REQ_TAGS-1:0] mem_req_tag;
   output logic [(1 << (`LG_L2_CL_LEN+3)) - 1:0] mem_req_store_data;
   output logic [4:0] mem_req_opcode;
   output logic [15:0] mem_req_mask;
   output logic  mem_req_uncached;
   input logic  mem_rsp_valid;
   input logic  mem_req_gnt;
   input logic [`LG_L2_REQ_TAGS-1:0] mem_rsp_tag;
   input logic [(1 << (`LG_L2_CL_LEN+3)) - 1:0] mem_rsp_load_data;
   output logic  alloc_valid;
   output logic  alloc_two_valid;
   output logic  iq_one_valid;
   output logic  iq_none_valid;
   output logic  in_branch_recovery;
   output logic [6:0] retire_reg_ptr;
   output logic [`M_WIDTH-1:0] retire_reg_data;
   output logic  retire_reg_valid;
   output logic [6:0] retire_reg_two_ptr;
   output logic [`M_WIDTH-1:0] retire_reg_two_data;
   output logic  retire_reg_two_valid;
   output logic  retire_valid;
   output logic  retire_two_valid;
   output logic  rob_empty;
   output logic [(`M_WIDTH-1):0] retire_pc;
   output logic [(`M_WIDTH-1):0] retire_two_pc;
   input logic  monitor_ack;
   output logic  took_irq;
   output logic  got_break;
   output logic  got_ud;
   output logic  got_bad_addr;
   output logic  got_monitor;
   output logic [`LG_ROB_ENTRIES:0] inflight;
   output logic [`M_WIDTH-1:0] epc;
   output logic  restart_ack;
   output logic [1:0] priv;
   output logic  pending_irq;
   // ---- the window's ARM doorbells (S00_AXI) and debug readback ----
   input logic [31:0] win_cons;
   input logic [31:0] win_ans_lo;
   input logic [31:0] win_ans_hi;
   input logic [31:0] win_ans_seq;
   output logic [31:0] win_prod;
   output logic win_pend;
   output logic [31:0] win_pend_seq;
   // ---- lane 1 (an offset in the FPGA's DRAM window): staging writes + DMA ----
   output logic mem2_req_valid;
   output logic [31:0] mem2_req_addr;
   output logic [4:0] mem2_req_opcode;
   output logic [511:0] mem2_req_store_data;
   output logic [15:0] mem2_req_mask;
   input logic mem2_rsp_valid;
   input logic [511:0] mem2_rsp_load_data;
   // ---- the DMA mover's command port ----
   input logic dma_cmd_valid;
   input logic dma_cmd_to_guest;
   input logic [31:0] dma_cmd_gpa;
   input logic [31:0] dma_cmd_spa;
   input logic [23:0] dma_cmd_len;
   output logic dma_busy;
   output logic dma_done;
   // ---- the 53C810 (sym810): PCI config and Pchip0 DMA windows from the board model ----
   /* 1 : pci0.3 is sym810.sv here; 0 : the ARM's board model is the 53C810
    * (axpcore sym810_t, its DMA through the mover's command port), so every
    * access to it, configuration registers 80h-FFh included, goes out the window */
   input logic sym_rtl;
   /* axfb's framebuffer (BAR0, 8 MB) in guest DRAM space: {BAR0[31:23], 22'd0,
    * enable} from the board model.  A hit in hose 0 dense memory goes out the
    * DRAM side at FB_PA + offset, uncached, instead of through the window */
   input logic [31:0] fb_decode;
   input logic [7:0] sym_cfg_cmd;
   input logic [31:8] sym_io_base;
   input logic [31:8] sym_mem_base;
   input logic [3:0] sym_win_en;
   input logic [3:0] sym_win_sg;
   input logic [3:0][11:0] sym_win_base;
   input logic [3:0][11:0] sym_win_mask;
   input logic [3:0][24:0] sym_win_tba;
   input logic [7:0] sym_ns_per_cycle;
   output logic sym_irq;
   output logic sym_insn_done;
   output logic [31:0] sym_insn_dsp;
   /* the CPU's accesses to the 53C810's registers, for es40_tb (the checker
    * replays the reads; unconnected on the FPGA) */
   output logic sym_acc_done;
   output logic sym_acc_st;
   output logic [`IO_PA_WIDTH-1:0] sym_acc_pa;
   output logic [15:0] sym_acc_mask;
   output logic [127:0] sym_acc_wdata;
   output logic [127:0] sym_acc_rdata;
   output logic [8*96-1:0] sym_dbg_regs;
   output logic sym_dbg_carry;

   /* the L2 snoop port, driven by dma_snoop_shim */
   logic w_snp_req_valid, w_snp_req_ack, w_snp_req_wbinv, w_snp_done;
   logic [`PA_WIDTH-1:0] w_snp_req_addr;

   /* lane 1: the window's staging writes (arbiter master 0) */
   logic w_wst_req_valid, w_wst_rsp_valid;
   logic [31:0] w_wst_req_addr;
   logic [4:0] w_wst_req_opcode;
   logic [511:0] w_wst_req_store_data;
   logic [15:0] w_wst_req_mask;

   /* the core's memory bus, ahead of the PA<43> split */
   logic  c_mem_req_valid;
   logic [`IO_PA_WIDTH-1:0] c_mem_req_addr;
   logic [`LG_L2_REQ_TAGS-1:0] c_mem_req_tag;
   logic [(1 << (`LG_L2_CL_LEN+3)) - 1:0] c_mem_req_store_data;
   logic [4:0] c_mem_req_opcode;
   logic [15:0] c_mem_req_mask;
   logic  c_mem_req_uncached;
   logic  c_mem_rsp_valid;
   logic  c_mem_req_gnt;
   logic [`LG_L2_REQ_TAGS-1:0] c_mem_rsp_tag;
   logic [(1 << (`LG_L2_CL_LEN+3)) - 1:0] c_mem_rsp_load_data;

   core_l1d_l1i cpu
     (
      .clk(clk),
      .reset(reset),
      .syscall_emu(syscall_emu),
      .core_state(core_state),
      .l1i_state(l1i_state),
      .l1d_state(l1d_state),
      .l2_state(l2_state),
      .mmu_state(mmu_state),
      .rob_ptr(rob_ptr),
      .memq_empty(memq_empty),
      .putchar_fifo_out(putchar_fifo_out),
      .putchar_fifo_empty(putchar_fifo_empty),
      .putchar_fifo_pop(putchar_fifo_pop),
      .putchar_fifo_wptr(putchar_fifo_wptr),
      .putchar_fifo_rptr(putchar_fifo_rptr),
      .took_exc(took_exc),
      .took_exc_cause(took_exc_cause),
      .paging_active(paging_active),
      .page_table_root(page_table_root),
      .extern_irq(extern_irq),
      .alpha_eir(alpha_eir),
      .reset_pal_en(reset_pal_en),
      .reset_palmode(reset_palmode),
      .reset_pal_base(reset_pal_base),
      .reset_i_ctl(reset_i_ctl),
      .resume(resume),
      .resume_pc(resume_pc),
      .in_flush_mode(in_flush_mode),
      .ready_for_resume(ready_for_resume),
      .branch_pc(branch_pc),
      .branch_pc_valid(branch_pc_valid),
      .branch_fault(branch_fault),
      .l1i_cache_accesses(l1i_cache_accesses),
      .l1i_cache_hits(l1i_cache_hits),
      .l1d_cache_accesses(l1d_cache_accesses),
      .l1d_cache_hits(l1d_cache_hits),
      .l2_cache_accesses(l2_cache_accesses),
      .l2_cache_hits(l2_cache_hits),
      .pmu_sel(pmu_sel),
      .pmu_value(pmu_value),
      .l1i_tlb_accesses(l1i_tlb_accesses),
      .l1i_tlb_hits(l1i_tlb_hits),
      .l1d_tlb_accesses(l1d_tlb_accesses),
      .l1d_tlb_hits(l1d_tlb_hits),
      .mem_req_valid(c_mem_req_valid),
      .mem_req_addr(c_mem_req_addr),
      .mem_req_tag(c_mem_req_tag),
      .mem_req_store_data(c_mem_req_store_data),
      .mem_req_opcode(c_mem_req_opcode),
      .mem_req_mask(c_mem_req_mask),
      .mem_req_uncached(c_mem_req_uncached),
      .mem_rsp_valid(c_mem_rsp_valid),
      .mem_req_gnt(c_mem_req_gnt),
      .mem_rsp_tag(c_mem_rsp_tag),
      .mem_rsp_load_data(c_mem_rsp_load_data),
      /* the L2's DMA snoop port : dma_snoop_shim */
      .snoop_req_valid(w_snp_req_valid),
      .snoop_req_addr(w_snp_req_addr),
      .snoop_req_ack(w_snp_req_ack),
      .snoop_req_wbinv(w_snp_req_wbinv),
      .snoop_done(w_snp_done),
      .alloc_valid(alloc_valid),
      .alloc_two_valid(alloc_two_valid),
      .iq_one_valid(iq_one_valid),
      .iq_none_valid(iq_none_valid),
      .in_branch_recovery(in_branch_recovery),
      .retire_reg_ptr(retire_reg_ptr),
      .retire_reg_data(retire_reg_data),
      .retire_reg_valid(retire_reg_valid),
      .retire_reg_two_ptr(retire_reg_two_ptr),
      .retire_reg_two_data(retire_reg_two_data),
      .retire_reg_two_valid(retire_reg_two_valid),
      .retire_valid(retire_valid),
      .retire_two_valid(retire_two_valid),
      .rob_empty(rob_empty),
      .retire_pc(retire_pc),
      .retire_two_pc(retire_two_pc),
      .monitor_ack(monitor_ack),
      .took_irq(took_irq),
      .got_break(got_break),
      .got_ud(got_ud),
      .got_bad_addr(got_bad_addr),
      .got_monitor(got_monitor),
      .inflight(inflight),
      .epc(epc),
      .restart_ack(restart_ack),
      .priv(priv),
      .pending_irq(pending_irq)
      );

   // =====================================================================
   //  The split.  A DRAM request passes straight through (gnt and the tagged
   //  response come from the memory bus); an I/O request is granted when the
   //  window takes it, one at a time.
   // =====================================================================
   logic r_win_busy, n_win_busy;          /* an I/O access accepted, not yet answered to the core */
   logic r_win_rsp, n_win_rsp;            /* its answer, waiting for the response port */
   logic [`LG_L2_REQ_TAGS-1:0] r_win_tag, n_win_tag;
   logic [127:0] r_win_rdata, n_win_rdata;
   localparam logic [31:0] FB_PA = 32'h18000000;   /* unused by the guest (RAM is 256 MB) */
   wire w_fb_hit;
   wire w_io = c_mem_req_uncached & !w_fb_hit;
   wire w_win_drained;
   wire w_io_sel;
   wire w_win_done;
   wire [127:0] w_win_rdata;

   /* the 53C810's operating registers (es40_board_t io_read/io_write): the I/O BAR
    * in hose 0 PCI I/O (801.fc00.0000, 32 MB), the memory BAR in hose 0 dense
    * memory (800.0000.0000 + PCI address), and configuration registers 80h-FFh
    * of bus 0 device 3 (801.fe00.0000, Table 3-2); the board ignores PA<42:35>
    * for I/O.  The board model sets the BARs before it answers the window's
    * configuration write, so the decode is in place before the next access */
   wire [43:0] w_pio = {c_mem_req_addr[43], 8'd0, c_mem_req_addr[34:0]};
   wire w_sym_io = sym_cfg_cmd[0] & (sym_io_base != 24'd0) & (w_pio[43:25] == 19'h400fe) &
	(sym_io_base[31:25] == 7'd0) & (w_pio[24:8] == sym_io_base[24:8]);
   wire w_sym_mem = sym_cfg_cmd[1] & (sym_mem_base != 24'd0) & (w_pio[43:32] == 12'h800) &
	(w_pio[31:8] == sym_mem_base);
   wire w_sym_cfg = (w_pio[43:24] == 20'h801fe) & (w_pio[23:16] == 8'd0) & (w_pio[15:11] == 5'd3) &
	(w_pio[10:8] == 3'd0) & w_pio[7];
   wire w_sym_hit = sym_rtl & (w_sym_io | w_sym_mem | w_sym_cfg);
   assign w_fb_hit = c_mem_req_uncached & fb_decode[0] & (w_pio[43:32] == 12'h800) &
	(w_pio[31:23] == fb_decode[31:23]);
   /* a 53C810 register access waits until the window is drained: the CPU's
    * stores through it are posted, and one that sets the controller's BARs or
    * the Pchip windows must take effect before it */
   assign w_io_sel = c_mem_req_valid & w_io & !r_win_busy & (!w_sym_hit | w_win_drained);
   wire w_win_sel = w_io_sel & !w_sym_hit;
   wire w_sym_sel = w_io_sel & w_sym_hit;
   wire w_sym_done;
   wire [127:0] w_sym_rdata;
   logic r_sym_st;
   logic [`IO_PA_WIDTH-1:0] r_sym_pa;
   logic [15:0] r_sym_mask;
   logic [127:0] r_sym_wdata;
   assign sym_acc_done = w_sym_done;
   assign sym_acc_st = r_sym_st;
   assign sym_acc_pa = r_sym_pa;
   assign sym_acc_mask = r_sym_mask;
   assign sym_acc_wdata = r_sym_wdata;
   assign sym_acc_rdata = w_sym_rdata;
   always_ff @(posedge clk)
     begin
	if(w_sym_sel)
	  begin
	     r_sym_st <= (c_mem_req_opcode == 5'd7);
	     r_sym_pa <= c_mem_req_addr;
	     r_sym_mask <= c_mem_req_mask;
	     r_sym_wdata <= c_mem_req_store_data[127:0];
	  end
     end // always_ff
   wire w_win_deliver = r_win_rsp & !mem_rsp_valid;

   assign mem_req_valid = c_mem_req_valid & !w_io;
   assign mem_req_addr = w_fb_hit ? {12'd0, FB_PA[31:23], c_mem_req_addr[22:0]} : c_mem_req_addr;
   assign mem_req_tag = c_mem_req_tag;
   assign mem_req_store_data = c_mem_req_store_data;
   assign mem_req_opcode = c_mem_req_opcode;
   assign mem_req_mask = c_mem_req_mask;
   assign mem_req_uncached = 1'b0;
   assign c_mem_req_gnt = w_io ? w_io_sel : mem_req_gnt;

   assign c_mem_rsp_valid = mem_rsp_valid | w_win_deliver;
   assign c_mem_rsp_tag = mem_rsp_valid ? mem_rsp_tag : r_win_tag;
   assign c_mem_rsp_load_data = mem_rsp_valid ? mem_rsp_load_data : r_win_rdata;

   arm_window u_win
     (
      .clk(clk),
      .reset(reset),
      .sel(w_win_sel),
      .opcode(c_mem_req_opcode),
      .addr(c_mem_req_addr),
      .mask(c_mem_req_mask),
      .wdata(c_mem_req_store_data),
      .done(w_win_done),
      .rdata(w_win_rdata),
      .cons(win_cons),
      .ans_lo(win_ans_lo),
      .ans_hi(win_ans_hi),
      .ans_seq(win_ans_seq),
      .prod(win_prod),
      .drained(w_win_drained),
      .pend(win_pend),
      .pend_seq(win_pend_seq),
      .mem_req_valid(w_wst_req_valid),
      .mem_req_addr(w_wst_req_addr),
      .mem_req_opcode(w_wst_req_opcode),
      .mem_req_store_data(w_wst_req_store_data),
      .mem_req_mask(w_wst_req_mask),
      .mem_rsp_valid(w_wst_rsp_valid)
      );

   // =====================================================================
   //  Lane 1: the window's staging writes (master 0) and the DMA path
   //  (master 1), alternating when both want it.
   // =====================================================================
   logic w_mv_req_valid, w_mv_rsp_valid;
   logic [`PA_WIDTH-1:0] w_mv_req_addr;
   logic [4:0] w_mv_req_opcode;
   logic [127:0] w_mv_req_store_data;
   logic [15:0] w_mv_req_mask;
   logic [511:0] w_mv_rsp_load_data;

   logic w_dn_req_valid;
   logic [`PA_WIDTH-1:0] w_dn_req_addr;
   logic [4:0] w_dn_req_opcode;
   logic [127:0] w_dn_req_store_data;
   logic [15:0] w_dn_req_mask;
   logic [1:0] w_arb_rsp_valid;
   logic [511:0] w_arb_rsp_load_data;

   dma_mover u_mover
     (
      .clk(clk),
      .reset(reset),
      .cmd_valid(dma_cmd_valid),
      .cmd_to_guest(dma_cmd_to_guest),
      .cmd_gpa(dma_cmd_gpa),
      .cmd_spa(dma_cmd_spa),
      .cmd_len(dma_cmd_len),
      .busy(dma_busy),
      .done(dma_done),
      .req_valid(w_mv_req_valid),
      .req_addr(w_mv_req_addr),
      .req_opcode(w_mv_req_opcode),
      .req_store_data(w_mv_req_store_data),
      .req_mask(w_mv_req_mask),
      .rsp_valid(w_mv_rsp_valid),
      .rsp_load_data(w_mv_rsp_load_data[127:0])
      );

   /* the 53C810's own beats (SCRIPTS fetches, operands, Memory Move) */
   logic w_sc_req_valid;
   logic [`PA_WIDTH-1:0] w_sc_req_addr;
   logic [4:0] w_sc_req_opcode;
   logic [127:0] w_sc_req_store_data;
   logic [15:0] w_sc_req_mask;

   sym810 u_sym
     (
      .clk(clk),
      .reset(reset),
      .host_valid(w_sym_sel),
      .host_st(c_mem_req_opcode == 5'd7),
      .host_line(c_mem_req_addr[7:4]),
      .host_mask(c_mem_req_mask),
      .host_wdata(c_mem_req_store_data[127:0]),
      .host_done(w_sym_done),
      .host_rdata(w_sym_rdata),
      .cfg_cmd(sym_cfg_cmd),
      .cfg_io_base(sym_io_base),
      .cfg_mem_base(sym_mem_base),
      .win_en(sym_win_en),
      .win_sg(sym_win_sg),
      .win_base(sym_win_base),
      .win_mask(sym_win_mask),
      .win_tba(sym_win_tba),
      .ns_per_cycle(sym_ns_per_cycle),
      .irq(sym_irq),
      .mem_req_valid(w_sc_req_valid),
      .mem_req_addr(w_sc_req_addr),
      .mem_req_opcode(w_sc_req_opcode),
      .mem_req_store_data(w_sc_req_store_data),
      .mem_req_mask(w_sc_req_mask),
      .mem_rsp_valid(w_mv_rsp_valid & !dma_busy),
      .mem_rsp_load_data(w_mv_rsp_load_data[127:0]),
      .dbg_insn_done(sym_insn_done),
      .dbg_insn_dsp(sym_insn_dsp),
      .dbg_regs(sym_dbg_regs),
      .dbg_carry(sym_dbg_carry)
      );

   /* the shim's one upstream port: the mover while it is busy, else the 53C810
    * (which never asks while it has the mover working) */
   dma_snoop_shim u_shim
     (
      .clk(clk),
      .reset(reset),
      .up_req_valid(dma_busy ? w_mv_req_valid : w_sc_req_valid),
      .up_req_addr(dma_busy ? w_mv_req_addr : w_sc_req_addr),
      .up_req_opcode(dma_busy ? w_mv_req_opcode : w_sc_req_opcode),
      .up_req_store_data(dma_busy ? w_mv_req_store_data : w_sc_req_store_data),
      .up_req_mask(dma_busy ? w_mv_req_mask : w_sc_req_mask),
      .up_rsp_valid(w_mv_rsp_valid),
      .up_rsp_load_data(w_mv_rsp_load_data),
      .dn_req_valid(w_dn_req_valid),
      .dn_req_addr(w_dn_req_addr),
      .dn_req_opcode(w_dn_req_opcode),
      .dn_req_store_data(w_dn_req_store_data),
      .dn_req_mask(w_dn_req_mask),
      .dn_rsp_valid(w_arb_rsp_valid[1]),
      .dn_rsp_load_data(w_arb_rsp_load_data),
      .snp_req_valid(w_snp_req_valid),
      .snp_req_addr(w_snp_req_addr),
      .snp_req_wbinv(w_snp_req_wbinv),
      .snp_req_ack(w_snp_req_ack),
      .snp_done(w_snp_done)
      );

   mem_arbiter #(.N(2), .NSLOT(2), .LG_N(1), .SLOT_MAP(2'b10), .DW(512)) u_lane1
     (
      .clk(clk),
      .reset(reset),
      .m_req_valid({w_dn_req_valid, w_wst_req_valid}),
      .m_req_addr({w_dn_req_addr, w_wst_req_addr}),
      .m_req_store_data({384'd0, w_dn_req_store_data, w_wst_req_store_data}),
      .m_req_opcode({w_dn_req_opcode, w_wst_req_opcode}),
      .m_req_mask({w_dn_req_mask, w_wst_req_mask}),
      .m_rsp_valid(w_arb_rsp_valid),
      .m_rsp_load_data(w_arb_rsp_load_data),
      .m_rsp_bad(),
      .mem_req_valid(mem2_req_valid),
      .mem_req_addr(mem2_req_addr),
      .mem_req_store_data(mem2_req_store_data),
      .mem_req_opcode(mem2_req_opcode),
      .mem_req_mask(mem2_req_mask),
      .mem_rsp_valid(mem2_rsp_valid),
      .mem_rsp_load_data(mem2_rsp_load_data),
      .mem_rsp_bad(1'b0)
      );
   assign w_wst_rsp_valid = w_arb_rsp_valid[0];

   always_comb
     begin
	n_win_busy = r_win_busy;
	n_win_rsp = r_win_rsp;
	n_win_tag = r_win_tag;
	n_win_rdata = r_win_rdata;
	if(w_io_sel)
	  begin
	     n_win_busy = 1'b1;
	     n_win_tag = c_mem_req_tag;
	  end
	if(w_win_done)
	  begin
	     n_win_rsp = 1'b1;
	     n_win_rdata = w_win_rdata;
	  end
	if(w_sym_done)
	  begin
	     n_win_rsp = 1'b1;
	     n_win_rdata = w_sym_rdata;
	  end
	if(w_win_deliver)
	  begin
	     n_win_rsp = 1'b0;
	     n_win_busy = 1'b0;
	  end
     end // always_comb

   always_ff @(posedge clk)
     begin
	if(reset)
	  begin
	     r_win_busy <= 1'b0;
	     r_win_rsp <= 1'b0;
	     r_win_tag <= '0;
	     r_win_rdata <= 128'd0;
	  end
	else
	  begin
	     r_win_busy <= n_win_busy;
	     r_win_rsp <= n_win_rsp;
	     r_win_tag <= n_win_tag;
	     r_win_rdata <= n_win_rdata;
	  end
     end // always_ff

endmodule // es40_soc
