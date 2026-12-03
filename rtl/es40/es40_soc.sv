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
// bare core, plus the window's doorbells and its staging-region port.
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
	mem2_rsp_valid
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
   // ---- the window's staging-region port (an offset in the FPGA's DRAM window) ----
   output logic mem2_req_valid;
   output logic [31:0] mem2_req_addr;
   output logic [4:0] mem2_req_opcode;
   output logic [511:0] mem2_req_store_data;
   output logic [15:0] mem2_req_mask;
   input logic mem2_rsp_valid;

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
      /* the L2's DMA snoop port : no DMA master yet (dma_snoop_shim, step 3) */
      .snoop_req_valid(1'b0),
      .snoop_req_addr('d0),
      .snoop_req_ack(),
      .snoop_req_wbinv(1'b0),
      .snoop_done(),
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
   wire w_io = c_mem_req_uncached;
   wire w_win_sel = c_mem_req_valid & w_io & !r_win_busy;
   wire w_win_done;
   wire [127:0] w_win_rdata;
   wire w_win_deliver = r_win_rsp & !mem_rsp_valid;

   assign mem_req_valid = c_mem_req_valid & !w_io;
   assign mem_req_addr = c_mem_req_addr;
   assign mem_req_tag = c_mem_req_tag;
   assign mem_req_store_data = c_mem_req_store_data;
   assign mem_req_opcode = c_mem_req_opcode;
   assign mem_req_mask = c_mem_req_mask;
   assign mem_req_uncached = 1'b0;
   assign c_mem_req_gnt = w_io ? w_win_sel : mem_req_gnt;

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
      .pend(win_pend),
      .pend_seq(win_pend_seq),
      .mem_req_valid(mem2_req_valid),
      .mem_req_addr(mem2_req_addr),
      .mem_req_opcode(mem2_req_opcode),
      .mem_req_store_data(mem2_req_store_data),
      .mem_req_mask(mem2_req_mask),
      .mem_rsp_valid(mem2_rsp_valid)
      );

   always_comb
     begin
	n_win_busy = r_win_busy;
	n_win_rsp = r_win_rsp;
	n_win_tag = r_win_tag;
	n_win_rdata = r_win_rdata;
	if(w_win_sel)
	  begin
	     n_win_busy = 1'b1;
	     n_win_tag = c_mem_req_tag;
	  end
	if(w_win_done)
	  begin
	     n_win_rsp = 1'b1;
	     n_win_rdata = w_win_rdata;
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
