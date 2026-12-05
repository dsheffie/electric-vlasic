
`timescale 1 ns / 1 ps


module axi_is_the_worst_v1_0 #
  (
   // Users to add parameters here

   // User parameters ends
   // Do not modify the parameters beyond this line


   // Parameters of Axi Slave Bus Interface S00_AXI
   parameter integer C_S00_AXI_DATA_WIDTH = 32,
   parameter integer C_S00_AXI_ADDR_WIDTH = 8, 
		     
   // Parameters of Axi Master Bus Interface M00_AXI
   parameter C_M00_AXI_TARGET_SLAVE_BASE_ADDR = 32'h40000000,
   parameter integer C_M00_AXI_BURST_LEN = 1,
   parameter integer C_M00_AXI_ID_WIDTH = 1,
   parameter integer C_M00_AXI_ADDR_WIDTH = 32,
   parameter integer C_M00_AXI_DATA_WIDTH = 128,
   parameter integer C_M00_AXI_AWUSER_WIDTH = 0,
   parameter integer C_M00_AXI_ARUSER_WIDTH = 0,
   parameter integer C_M00_AXI_WUSER_WIDTH = 0,
   parameter integer C_M00_AXI_RUSER_WIDTH = 0,
   parameter integer C_M00_AXI_BUSER_WIDTH = 0
   )
   (
    // Users to add ports here

    // User ports ends
    // Do not modify the ports beyond this line


    // Ports of Axi Slave Bus Interface S00_AXI
    input wire 					s00_axi_aclk,
    input wire 					s00_axi_aresetn,
    input wire [C_S00_AXI_ADDR_WIDTH-1 : 0] 	s00_axi_awaddr,
    input wire [2 : 0] 				s00_axi_awprot,
    input wire 					s00_axi_awvalid,
    output wire 				s00_axi_awready,
    input wire [C_S00_AXI_DATA_WIDTH-1 : 0] 	s00_axi_wdata,
    input wire [(C_S00_AXI_DATA_WIDTH/8)-1 : 0] s00_axi_wstrb,
    input wire 					s00_axi_wvalid,
    output wire 				s00_axi_wready,
    output wire [1 : 0] 			s00_axi_bresp,
    output wire 				s00_axi_bvalid,
    input wire 					s00_axi_bready,
    input wire [C_S00_AXI_ADDR_WIDTH-1 : 0] 	s00_axi_araddr,
    input wire [2 : 0] 				s00_axi_arprot,
    input wire 					s00_axi_arvalid,
    output wire 				s00_axi_arready,
    output wire [C_S00_AXI_DATA_WIDTH-1 : 0] 	s00_axi_rdata,
    output wire [1 : 0] 			s00_axi_rresp,
    output wire 				s00_axi_rvalid,
    input wire 					s00_axi_rready,

    // Ports of Axi Master Bus Interface M00_AXI
    input wire 					m00_axi_init_axi_txn,
    output wire 				m00_axi_txn_done,
    output wire 				m00_axi_error,
    input wire 					m00_axi_aclk,
    input wire 					m00_axi_aresetn,
    output wire [C_M00_AXI_ID_WIDTH-1 : 0] 	m00_axi_awid,
    output wire [C_M00_AXI_ADDR_WIDTH-1 : 0] 	m00_axi_awaddr,
    output wire [7 : 0] 			m00_axi_awlen,
    output wire [2 : 0] 			m00_axi_awsize,
    output wire [1 : 0] 			m00_axi_awburst,
    output wire 				m00_axi_awlock,
    output wire [3 : 0] 			m00_axi_awcache,
    output wire [2 : 0] 			m00_axi_awprot,
    output wire [3 : 0] 			m00_axi_awqos,
    output wire [C_M00_AXI_AWUSER_WIDTH-1 : 0] 	m00_axi_awuser,
    output wire 				m00_axi_awvalid,
    input wire 					m00_axi_awready,
    output wire [C_M00_AXI_DATA_WIDTH-1 : 0] 	m00_axi_wdata,
    output wire [C_M00_AXI_DATA_WIDTH/8-1 : 0] 	m00_axi_wstrb,
    output wire 				m00_axi_wlast,
    output wire [C_M00_AXI_WUSER_WIDTH-1 : 0] 	m00_axi_wuser,
    output wire 				m00_axi_wvalid,
    input wire 					m00_axi_wready,
    input wire [C_M00_AXI_ID_WIDTH-1 : 0] 	m00_axi_bid,
    input wire [1 : 0] 				m00_axi_bresp,
    input wire [C_M00_AXI_BUSER_WIDTH-1 : 0] 	m00_axi_buser,
    input wire 					m00_axi_bvalid,
    output wire 				m00_axi_bready,
    output wire [C_M00_AXI_ID_WIDTH-1 : 0] 	m00_axi_arid,
    output wire [C_M00_AXI_ADDR_WIDTH-1 : 0] 	m00_axi_araddr,
    output wire [7 : 0] 			m00_axi_arlen,
    output wire [2 : 0] 			m00_axi_arsize,
    output wire [1 : 0] 			m00_axi_arburst,
    output wire 				m00_axi_arlock,
    output wire [3 : 0] 			m00_axi_arcache,
    output wire [2 : 0] 			m00_axi_arprot,
    output wire [3 : 0] 			m00_axi_arqos,
    output wire [C_M00_AXI_ARUSER_WIDTH-1 : 0] 	m00_axi_aruser,
    output wire 				m00_axi_arvalid,
    input wire 					m00_axi_arready,
    input wire [C_M00_AXI_ID_WIDTH-1 : 0] 	m00_axi_rid,
    input wire [C_M00_AXI_DATA_WIDTH-1 : 0] 	m00_axi_rdata,
    input wire [1 : 0] 				m00_axi_rresp,
    input wire 					m00_axi_rlast,
    input wire [C_M00_AXI_RUSER_WIDTH-1 : 0] 	m00_axi_ruser,
    input wire 					m00_axi_rvalid,
    output wire 				m00_axi_rready
    );
   wire [31:0] 					w_controlreg,w_baseaddr,w_status;
   wire [31:0]					w_addrmask;
   wire [31:0]					w_fb_decode;
   
   /* Full 36-bit physical address.  henry_soc drives PA_WIDTH=36; truncating it
    * here dropped PA[35:32] AND defeated the out-of-range poison, because
    * M00_AXI's `w_bad_addr = (t_cpuaddr > addrmask)` then compared the ALREADY
    * TRUNCATED value -- so a high-PFN access was laundered into an in-range
    * address and read real DRAM at the wrong line instead of returning
    * 0xA5A5A5A5.  The AXI bus itself is 32-bit and cannot widen, so the rule is:
    * range-check at full width, truncate only at the bus. */
   wire [35:0] 					w_mem_req_addr;
   wire [31:0] 					w_axi_addr = w_baseaddr+(w_mem_req_addr[31:0]);

   wire [127:0]					w_mem_req_store_data;
   wire						w_axi_busy;
   
   
   //outputs to axi slave
   wire [31:0] 					w_rvcontrol, w_resume_pc;
   wire [31:0] 					w_bp_pc;   // driver-programmable breakpoint PC (slv_reg9)
   wire [31:0] 					w_bp_wp_addr; // store-address watchpoint VA (slv_reg10)
   wire [31:0] 					w_bp_wp_val;  // expected corrupt store value (slv_reg11)

   //inputs to axi slave
   /* These carry `M_WIDTH (64b) values from henry_soc but the AXI readback
    * registers are 32b, so only the low half is visible.  The truncation is
    * made EXPLICIT below ([31:0] on the port connection) instead of being left
    * to an implicit width mismatch: the limit is real (true 64b visibility
    * needs new readback registers -- 0x1B-0x25 are free) but it should not be
    * silent.  For the o32 userspace code in the 2026-09-02 captures this is
    * lossless; a genuinely 64-bit-wrong value would NOT be visible. */
   wire [63:0] 					w_epc64, w_badvaddr64;
   wire [31:0] 					w_rvstatus;
   wire [31:0] 					w_epc      = w_epc64[31:0];
   wire [31:0] 					w_badvaddr = w_badvaddr64[31:0];
   wire [31:0] 					w_wf_epc, w_wf_badv, w_wf_stat;   // wild-fault latch
   wire [31:0]					w_states;
   wire [4:0]					w_cause;
   wire [2:0]					w_dbg_frozen;
   wire [31:0]					w_dbg_wp_data;
   /* MUST be 20 bits: dbg_trace_index is declared [19:0] at BOTH ends, but this
    * intermediate wire was [11:0], silently dropping bits [19:12] -- which is the
    * entire ring WORD select ({index[18], index[16:15]}).  Row/bank ([10:1]) fit
    * in 12 bits and worked, so every dump returned word 0 (the pc) for all 7
    * words and the ring was undecodable.  Verilog gives no width warning here.
    * Stale comment on the S00_AXI side still says {row[7:0],word[3:0]}, which is
    * what 12 bits was sized for before the ring grew to 2048 entries. */
   wire [19:0]					w_trace_index;
   wire [31:0]					w_trace_data;
   wire [63:0]					w_dbg_head_pc;
   wire [31:0]					w_dbg_head_status;
   /* WAS [8:0], which truncated a 16-bit bus: core.sv drives
    * {r_rtrace_frozen, 4'd0, r_rtrace_ptr[9:0], 1'b0}, so bit15 is the ring's
    * FROZEN flag and [10:1] the pair index.  At 9 bits the readback carried only
    * ptr[7:0] and the frozen flag was UNREADABLE -- a freeze could only be
    * inferred from wptr going static, which is ambiguous against a parked core.
    * Widened to the full 16 the S00_AXI port already expects (reg 0x19). */
   wire [15:0]					w_trace_wptr;
   wire [31:0]					w_trace_ring_wptr;   // DRAM deep-trace: bytes written since arm
   wire [31:0]					w_dbg_rob_inflight;   /* {l1d r_rob_inflight[15:0], core r_rob_inflight[15:0]} */
   (* shreg_extract = "no", srl_style = "register" *) reg [31:0] r_dbg_rob_p1, r_dbg_rob_p2, r_dbg_rob_p3;
   always @(posedge s00_axi_aclk) begin r_dbg_rob_p1 <= w_dbg_rob_inflight; r_dbg_rob_p2 <= r_dbg_rob_p1; r_dbg_rob_p3 <= r_dbg_rob_p2; end
   wire						w_trace_overflow;    // DRAM deep-trace: a record was dropped
   wire [7:0]					w_cur_asid;          // current EntryHi ASID readback (be-ASID discovery)
   wire						w_l1i_flush_done, w_l1d_flush_done, w_l2_flush_done;
   
   

   wire [31:0] 					w_pc, w_pc2;
   wire [6:0]					w_op, w_op2;
   
   wire 					w_pc_valid, w_pc2_valid;
   
   wire 					w_reset_out, 
						w_in_flush,
						w_ready, 
						w_got_break,
						w_got_ud,
						w_got_bad_addr;

   wire [4:0]					w_state; //5
   wire [3:0]					w_dstate, w_l2state,  w_axistate, w_l2rsp_state; //12
   wire [2:0]					w_istate; //3
   

   /* ---- cache performance counters: PIPELINED, deliberately ------------------
    * These six buses run from counter flops deep inside l1i/l1d/l2 all the way
    * to the 64-entry AXI readback mux, and they have historically been a major
    * source of timing pressure on this design: a long cross-chip route feeding
    * wide combinational select logic.
    *
    * They are DEBUG counters that software samples at Hz rates, so latency is
    * entirely free -- 10 cycles of skew is invisible.  Flopping the path lets the
    * placer/router break one long hop into ten short ones.
    *
    * Only [31:0] is ever read back (regs 0x2C-0x2F, 0x36, 0x37; the upper halves
    * were repurposed to make room for these very registers), so the pipeline is
    * 32 bits wide, not 64 -- half the flops for the same benefit.
    *
    * THE TRAP: a plain flop chain gets absorbed into an SRL16/SRL32, which puts
    * all ten stages in ONE LUT at ONE site and defeats the entire purpose while
    * looking correct in simulation.  cnt_pipe carries shreg_extract="no" and
    * srl_style="register" to force real distributed flops.  Check it held:
    *   check "LUT as Memory" in the impl utilization report does not grow. */
   wire [63:0] 					w_l1i_cache_accesses;
   wire [63:0] 					w_l1i_cache_hits;
   wire [63:0] 					w_l1d_cache_accesses;
   wire [63:0] 					w_l1d_cache_hits;
   wire [63:0] 					w_l2_cache_accesses;
   wire [63:0] 					w_l2_cache_hits;
   wire [31:0] 					w_l1i_acc_q;
   wire [31:0] 					w_l1i_hit_q;
   wire [31:0] 					w_l1d_acc_q;
   wire [31:0] 					w_l1d_hit_q;
   wire [31:0] 					w_l2_acc_q;
   wire [31:0] 					w_l2_hit_q;

   /* ---- CACHE COUNTERS DISABLED 2026-09-12 ---------------------------------
    * Tied off to land a bitstream.  Two full impl runs of this design WITH the
    * counters (both strategies, ~5h wall clock) failed to close: post-route
    * phys_opt reached WNS +0.14 / +0.06 with TNS 0, and the following routing
    * pass tore it back open every time.  These six buses run from counter flops
    * deep inside l1i/l1d/l2 to the 64-entry AXI readback mux and have always put
    * heavy timing pressure on the design.
    *
    * Pipelining them (cnt_pipe, 10 stages) was VERIFIED to work as intended --
    * placed FFs 42160 -> 44082 (+1922 vs +1920 predicted), LUT-as-Memory and
    * shift-registers both UNCHANGED at 2545/171, so the flops stayed real and
    * were not absorbed into SRLs.  It still was not enough to close timing, so
    * the counters come out entirely for now.
    *
    * TO RESTORE: uncomment the cnt_pipe instances below and swap the six
    * .l1*_cache_* connections on the S00_AXI instance back to {32'd0, w_*_q}.
    * The cnt_pipe module itself is kept (bottom of this file) -- unused modules
    * cost nothing and the attributes on it are the non-obvious part. */
//   cnt_pipe #(.W(32), .N(10)) pipe_l1i_acc (
//	.clk(s00_axi_aclk),
//	.in(w_l1i_cache_accesses[31:0]),
//	.out(w_l1i_acc_q)
//	);
//   cnt_pipe #(.W(32), .N(10)) pipe_l1i_hit (
//	.clk(s00_axi_aclk),
//	.in(w_l1i_cache_hits[31:0]),
//	.out(w_l1i_hit_q)
//	);
//   cnt_pipe #(.W(32), .N(10)) pipe_l1d_acc (
//	.clk(s00_axi_aclk),
//	.in(w_l1d_cache_accesses[31:0]),
//	.out(w_l1d_acc_q)
//	);
//   cnt_pipe #(.W(32), .N(10)) pipe_l1d_hit (
//	.clk(s00_axi_aclk),
//	.in(w_l1d_cache_hits[31:0]),
//	.out(w_l1d_hit_q)
//	);
//   cnt_pipe #(.W(32), .N(10)) pipe_l2_acc (
//	.clk(s00_axi_aclk),
//	.in(w_l2_cache_accesses[31:0]),
//	.out(w_l2_acc_q)
//	);
//   cnt_pipe #(.W(32), .N(10)) pipe_l2_hit (
//	.clk(s00_axi_aclk),
//	.in(w_l2_cache_hits[31:0]),
//	.out(w_l2_hit_q)
//	);
   wire [63:0]					w_l2_early_accesses = 'd0;
   

   wire [63:0]					w_axi_writes;
   wire [63:0]					w_axi_reads;   
   
   
   wire [63:0]					w_txn_lat, w_txn_cnt;
   wire 					w_reset = (s00_axi_aresetn==1'b0);
   
   
   //connects to axi master
   wire 					w_mem_req_valid, w_mem_rsp_valid;
   wire						w_mem_rsp_bad;
   
   wire [15:0]					w_mem_req_mask;
   
   wire						w_mem_req_gnt;
   wire [1:0]					w_mem_req_tag, w_mem_rsp_tag;

   /* es40_soc drives the tag : the L2 keeps several misses in flight, M00 echoes it */
   
   
   wire [4:0]					w_mem_req_opcode;
   wire [127:0]					w_load_data;
   /* lane 1 of the M00 master (AXI ID 1): henry_soc's DMA / gio ring / MC fill port */
   wire					w_mem2_req_valid, w_mem2_rsp_valid, w_mem2_rsp_bad;
   wire [35:0]					w_mem2_req_addr;
   wire [4:0]					w_mem2_req_opcode;
   wire [15:0]					w_mem2_req_mask;
   wire [511:0]					w_mem2_req_store_data, w_mem2_load_data;
   
   wire						w_memq_empty;
   wire [5:0]					w_inflight;   /* soc drives LG_ROB_ENTRIES+1 = 5b; upper bit reads 0 */

   wire [4:0]					w_reg_ptr0, w_reg_ptr1;
   wire [31:0]					w_reg_data0, w_reg_data1;
   wire						w_reg_val0, w_reg_val1;
   
   
   wire 					w_putchar_fifo_empty;
   wire [7:0]					w_putchar_fifo_out;
   wire 					w_putchar_fifo_pop;
   wire [3:0]					w_putchar_fifo_rptr, w_putchar_fifo_wptr;

   // SCC serial Rx: ARM/PS -> S00_AXI -> core Rx FIFO
   wire 					w_scc_rx_push;
   wire [7:0]					w_scc_rx_data;
   wire 					w_scc_rx_full;
   
   assign w_states = {
		      2'd0,
		      w_l2rsp_state,
		      w_inflight,
		      w_axistate, //16
		      w_dstate, //12
		      w_istate, //9
		      w_l2state, //5
		      w_state //0
		      };

   
   assign w_rvstatus = {w_memq_empty,
			2'd0,
			w_istate[2:0],
			w_mem_rsp_valid, 
			w_dstate, //4 bits
			w_mem_req_opcode[3:0], //4 bits
			w_mem_req_valid,
			w_reset_out,
			w_l2state,
			w_state,//6
			1'b0, //5
			w_got_bad_addr, //4
			w_got_ud, //3
			w_got_break, //2
			w_in_flush, //1
			w_ready}; //0

   wire [31:0]					w_last_addr, w_last_data;
   wire [31:0]					w_max_fetches;


   wire [31:0]					w_branch_pc;
   wire						w_branch_val, w_branch_fault;

   wire						w_sgi_mode;
   wire [31:0]					w_status_reg;
   

   
   // ---- SCSI mailbox wires: henry_soc publishes req_*, S00_AXI returns rsp_*/sel_delay ----
   /* Kodiak: the ARM's coherent-read doorbell (arm_snoop) and the IOMMU registers it
    * reads for the DVMA translation */
   wire [31:0]  w_snoop_seq, w_snoop_line, w_snoop_done_seq;
   wire [31:0]  w_iommu_ctrl, w_iommu_base, w_sys_reset_cnt, w_sys_reset_ack;
   // staging-ring doorbells: S00_AXI (ARM) -> henry_soc engines
   wire [31:0]  w_ring_tx_cons, w_ring_rx_prod, w_ring_scsi_cq_cons, w_ring_scsi_rd_beats, w_ring_scsi_rd_seq;
   // ARM-served GIO window: S00_AXI doorbells <-> henry_soc
   wire [31:0]  w_gio_ans_lo, w_gio_ans_hi, w_gio_ans_seq, w_gio_cons, w_gio_prod, w_gio_pend_seq;
   wire [31:0]  w_vdma_stat0, w_vdma_stat1;   // MC VDMA usage counters (read 0x22/0x23)
   /* HW_TOPDOWN counters: write 0x24 = {high half, counter}, read 0x02 = that half.
    * Both directions go through two forced-flop stages (cnt_pipe) and the half is
    * picked in a third, so nothing long reaches the AXI read mux; the ARM's write
    * then read is far slower than the ~6 cycles this adds. */
   wire [5:0]   w_pmu_sel;
   wire [4:0]   w_pmu_sel_q;
   wire [47:0]  w_pmu_value, w_pmu_value_q;
   reg [31:0] 	r_pmu_data;
   cnt_pipe #(.W(5), .N(2)) pipe_pmu_sel (
	.clk(s00_axi_aclk),
	.in(w_pmu_sel[4:0]),
	.out(w_pmu_sel_q)
	);
   cnt_pipe #(.W(48), .N(2)) pipe_pmu_value (
	.clk(s00_axi_aclk),
	.in(w_pmu_value),
	.out(w_pmu_value_q)
	);
   always @(posedge s00_axi_aclk)
     begin
	r_pmu_data <= w_pmu_sel[5] ? {16'd0, w_pmu_value_q[47:32]} : w_pmu_value_q[31:0];
     end
   wire [31:0]  w_ext_irq;
   wire         w_gio_pend;
   // ext flush page list: S00_AXI (ARM writes 0x3C/0x3D) -> henry_soc
   wire         w_ext_pg_push, w_ext_pg_go, w_ext_pg_drop;
   wire [31:0]  w_ext_pg_ppn;
   wire [31:0]  w_scsi_dbg;          // shim debug viz (AXI PMU readback)
   // ---- ENET shim state: henry_soc publishes tx_req/rx_arm for debug readback ----
   wire [31:0]  w_enet_tx_req_seq, w_enet_tx_nbdp, w_enet_rx_arm_seq, w_enet_rx_nbdp;
   axi_is_the_worst_v1_0_S00_AXI # ( .C_S_AXI_DATA_WIDTH(C_S00_AXI_DATA_WIDTH), .C_S_AXI_ADDR_WIDTH(C_S00_AXI_ADDR_WIDTH))
   axi_is_the_worst_v1_0_S00_AXI_inst (
				       .controlreg(w_controlreg),
				       .fb_decode(w_fb_decode),
				       .base(w_baseaddr),
				       .mask(w_addrmask),
				       .status(w_status),
				       .last_addr(w_last_addr),
				       .last_data(w_last_data),				       
				       .putchar_fifo_out(w_putchar_fifo_out),
				       .putchar_fifo_empty(w_putchar_fifo_empty),
				       .putchar_fifo_pop(w_putchar_fifo_pop),
				       .putchar_fifo_wptr(w_putchar_fifo_wptr),
				       .putchar_fifo_rptr(w_putchar_fifo_rptr),
				       .scc_rx_push(w_scc_rx_push),
				       .scc_rx_data(w_scc_rx_data),
				       .scc_rx_full(w_scc_rx_full),
				       .control(w_rvcontrol),
				       .resume_pc(w_resume_pc),
				       .bp_pc(w_bp_pc),
				       .bp_wp_addr(w_bp_wp_addr),
				       .bp_wp_val(w_bp_wp_val),
				       .rvstatus(w_rvstatus),
				       .states(w_states),
				       .sgi_mode(w_sgi_mode),				       
				       .epc(w_epc64),
				       .status_reg(w_status_reg),
				       .badvaddr(w_badvaddr64),
				       .wf_epc(w_wf_epc),
				       .wf_badv(w_wf_badv),
				       .wf_stat(w_wf_stat),
				       .cause(w_cause),
				       .dbg_frozen(w_dbg_frozen),
				       .dbg_wp_data(w_dbg_wp_data),
				       .dbg_trace_data(w_trace_data),
				       .dbg_trace_wptr(w_trace_wptr),
				       .dbg_trace_index(w_trace_index),
				       .trace_ring_wptr(r_dbg_rob_p3),  /* reg 0x1C repurposed: {l1d,core} r_rob_inflight */
				       .trace_overflow(w_trace_overflow),
				       .cur_asid(w_cur_asid),
				       .dbg_head_pc(w_dbg_head_pc[31:0]),
				       .dbg_head_status(w_dbg_head_status),
				       .l1i_flush_done(w_l1i_flush_done),
				       .l1d_flush_done(w_l1d_flush_done),
				       .l2_flush_done(w_l2_flush_done),				       
				       .rv_mem_addr(w_axi_addr),
				       .pc(w_pc),
				       .pc2(w_pc2),
				       .pc_valid(w_pc_valid),
				       .pc2_valid(w_pc2_valid),
				       .op(w_op),
				       .op2(w_op2),
				       
				       .branch_pc(w_branch_pc),
				       .branch_pc_valid(w_branch_val),
				       .branch_fault(w_branch_fault),

				       .mem_rsp_valid(w_mem_rsp_valid),
				       .mem_rsp_load_data(w_load_data),
				       .mem_req_addr(w_mem_req_addr),
				       .mem_req_valid(w_mem_req_valid),				       
				       
				       .retire_reg_ptr(w_reg_ptr0),
				       .retire_reg_data(w_reg_data0),
				       .retire_reg_valid(w_reg_val0),
				       .retire_reg_two_ptr(w_reg_ptr1),
				       .retire_reg_two_data(w_reg_data1),
				       .retire_reg_two_valid(w_reg_val1),

				       
				       /* PIPELINED (cnt_pipe, 10 stages) -- see the
					* declarations above.  Upper half is tied to 0
					* because no readback register exposes it; the
					* truncation is explicit, not implicit. */
				       .l1i_cache_accesses(64'd0),
				       .l1i_cache_hits(64'd0),
				       .l1d_cache_accesses(64'd0),
				       .l1d_cache_hits(64'd0),
				       .l2_cache_accesses(64'd0),
				       .l2_cache_hits(64'd0),
				       /*.l2_early_accesses(w_l2_early_accesses), */
				       .branch_faults('d0),
				       .axi_busy(w_axi_busy),				       
				       .dram_req_cnt(w_txn_cnt),
				       .dram_req_cycles(w_txn_lat),
				       .axi_reads(w_axi_reads),
				       .axi_writes(w_axi_writes),
				       .max_fetches(w_max_fetches),
				       .rv_reset(w_rvcontrol[0]),

				       .snoop_done_seq(w_snoop_done_seq),
				       .iommu_ctrl(w_iommu_ctrl),
				       .iommu_base(w_iommu_base),
				       .sys_reset_cnt(w_sys_reset_cnt),
				       .sys_reset_ack(w_sys_reset_ack),
				       .snoop_seq(w_snoop_seq),
				       .snoop_line(w_snoop_line),
				       .ring_tx_cons(w_ring_tx_cons),
				       .ring_rx_prod(w_ring_rx_prod),
				       .ring_scsi_cq_cons(w_ring_scsi_cq_cons),
				       .ring_scsi_rd_beats(w_ring_scsi_rd_beats),
				       .ring_scsi_rd_seq(w_ring_scsi_rd_seq),
				       .gio_ans_lo(w_gio_ans_lo),
				       .gio_ans_hi(w_gio_ans_hi),
				       .gio_ans_seq(w_gio_ans_seq),
				       .gio_cons(w_gio_cons),
				       .ext_irq(w_ext_irq),
				       .gio_prod(w_gio_prod),
				       .vdma_stat0(w_vdma_stat0),
				       .vdma_stat1(w_vdma_stat1),
				       .pmu_sel(w_pmu_sel),
				       .pmu_data(r_pmu_data),
				       .gio_pend(w_gio_pend),
				       .gio_pend_seq(w_gio_pend_seq),
				       .ext_flush_stat(w_ext_flush_stat),
				       .ext_flush_cycles(w_ext_flush_cycles),
				       .ext_pg_push(w_ext_pg_push),
				       .ext_pg_ppn(w_ext_pg_ppn),
				       .ext_pg_go(w_ext_pg_go),
				       .ext_pg_drop(w_ext_pg_drop),
				       .scsi_dbg(w_scsi_dbg),
				       .enet_tx_req_seq(w_enet_tx_req_seq),
				       .enet_tx_nbdp(w_enet_tx_nbdp),
				       .enet_rx_arm_seq(w_enet_rx_arm_seq),
				       .enet_rx_nbdp(w_enet_rx_nbdp),

				       .S_AXI_ACLK(s00_axi_aclk),
				       .S_AXI_ARESETN(s00_axi_aresetn),
				       .S_AXI_AWADDR(s00_axi_awaddr),
				       .S_AXI_AWPROT(s00_axi_awprot),
				       .S_AXI_AWVALID(s00_axi_awvalid),
				       .S_AXI_AWREADY(s00_axi_awready),
				       .S_AXI_WDATA(s00_axi_wdata),
				       .S_AXI_WSTRB(s00_axi_wstrb),
				       .S_AXI_WVALID(s00_axi_wvalid),
				       .S_AXI_WREADY(s00_axi_wready),
				       .S_AXI_BRESP(s00_axi_bresp),
				       .S_AXI_BVALID(s00_axi_bvalid),
				       .S_AXI_BREADY(s00_axi_bready),
				       .S_AXI_ARADDR(s00_axi_araddr),
				       .S_AXI_ARPROT(s00_axi_arprot),
				       .S_AXI_ARVALID(s00_axi_arvalid),
				       .S_AXI_ARREADY(s00_axi_arready),
				       .S_AXI_RDATA(s00_axi_rdata),
				       .S_AXI_RRESP(s00_axi_rresp),
				       .S_AXI_RVALID(s00_axi_rvalid),
				       .S_AXI_RREADY(s00_axi_rready)
				       );

   // Instantiation of Axi Bus Interface M00_AXI

   
   axi_is_the_worst_v1_0_M00_AXI # ( 
				     .C_M_TARGET_SLAVE_BASE_ADDR(0), 
				     .C_M_AXI_BURST_LEN(C_M00_AXI_BURST_LEN),
				     .C_M_AXI_ID_WIDTH(C_M00_AXI_ID_WIDTH), 
				     .C_M_AXI_ADDR_WIDTH(C_M00_AXI_ADDR_WIDTH),
				     .C_M_AXI_DATA_WIDTH(C_M00_AXI_DATA_WIDTH),
				     .C_M_AXI_AWUSER_WIDTH(C_M00_AXI_AWUSER_WIDTH),
				     .C_M_AXI_ARUSER_WIDTH(C_M00_AXI_ARUSER_WIDTH),
				     .C_M_AXI_WUSER_WIDTH(C_M00_AXI_WUSER_WIDTH),
				     .C_M_AXI_RUSER_WIDTH(C_M00_AXI_RUSER_WIDTH),
				     .C_M_AXI_BUSER_WIDTH(C_M00_AXI_BUSER_WIDTH)
				     )
   axi_is_the_worst_v1_0_M00_AXI_inst (
				       .rv_reset(w_rvcontrol[0]),
				       .step_txn(w_rvcontrol[16]),
				       .ack_txn(1'b0),
				       .baseaddr(w_baseaddr),
				       .addrmask(w_addrmask),
				       .cpuaddr(w_mem_req_addr),
				       .txn_lat(w_txn_lat),
				       .txn_cnt(w_txn_cnt),
				       .load_data(w_load_data),
				       .axi_busy(w_axi_busy),
				       .state(w_axistate),
				       .last_addr(w_last_addr),
				       .last_data(w_last_data),
				       .axi_reads(w_axi_reads),
				       .axi_writes(w_axi_writes),
				       .max_fetches(w_max_fetches),		
				       .sgi_mode(1'b0),   /* guest DRAM is pa = offset : no fold */
				       .mem_req_store_data(w_mem_req_store_data),
				       
				       .mem_req_valid(w_mem_req_valid),
				       .mem_req_tag(w_mem_req_tag),
				       .mem_opcode(w_mem_req_opcode),
				       .mem_mask(w_mem_req_mask),
				       .mem_rsp_valid(w_mem_rsp_valid),
				       .mem_rsp_bad(w_mem_rsp_bad),				       				       
				       .mem_rsp_tag(w_mem_rsp_tag),				       
				       .mem_req_gnt(w_mem_req_gnt),
				       .mem2_req_valid(w_mem2_req_valid),
				       .mem2_req_addr(w_mem2_req_addr),
				       .mem2_opcode(w_mem2_req_opcode),
				       .mem2_mask(w_mem2_req_mask),
				       .mem2_req_store_data(w_mem2_req_store_data),
				       .mem2_rsp_valid(w_mem2_rsp_valid),
				       .mem2_rsp_bad(w_mem2_rsp_bad),
				       .mem2_load_data(w_mem2_load_data),
				       .INIT_AXI_TXN(m00_axi_init_axi_txn),
				       .TXN_DONE(m00_axi_txn_done),
				       .ERROR(m00_axi_error),
				       .M_AXI_ACLK(m00_axi_aclk),
				       .M_AXI_ARESETN(m00_axi_aresetn),
				       .M_AXI_AWID(m00_axi_awid),
				       .M_AXI_AWADDR(m00_axi_awaddr),
				       .M_AXI_AWLEN(m00_axi_awlen),
				       .M_AXI_AWSIZE(m00_axi_awsize),
				       .M_AXI_AWBURST(m00_axi_awburst),
				       .M_AXI_AWLOCK(m00_axi_awlock),
				       .M_AXI_AWCACHE(m00_axi_awcache),
				       .M_AXI_AWPROT(m00_axi_awprot),
				       .M_AXI_AWQOS(m00_axi_awqos),
				       .M_AXI_AWUSER(m00_axi_awuser),
				       .M_AXI_AWVALID(m00_axi_awvalid),
				       .M_AXI_AWREADY(m00_axi_awready),
				       .M_AXI_WDATA(m00_axi_wdata),
				       .M_AXI_WSTRB(m00_axi_wstrb),
				       .M_AXI_WLAST(m00_axi_wlast),
				       .M_AXI_WUSER(m00_axi_wuser),
				       .M_AXI_WVALID(m00_axi_wvalid),
				       .M_AXI_WREADY(m00_axi_wready),
				       .M_AXI_BID(m00_axi_bid),
				       .M_AXI_BRESP(m00_axi_bresp),
				       .M_AXI_BUSER(m00_axi_buser),
				       .M_AXI_BVALID(m00_axi_bvalid),
				       .M_AXI_BREADY(m00_axi_bready),
				       .M_AXI_ARID(m00_axi_arid),
				       .M_AXI_ARADDR(m00_axi_araddr),
				       .M_AXI_ARLEN(m00_axi_arlen),
				       .M_AXI_ARSIZE(m00_axi_arsize),
				       .M_AXI_ARBURST(m00_axi_arburst),
				       .M_AXI_ARLOCK(m00_axi_arlock),
				       .M_AXI_ARCACHE(m00_axi_arcache),
				       .M_AXI_ARPROT(m00_axi_arprot),
				       .M_AXI_ARQOS(m00_axi_arqos),
				       .M_AXI_ARUSER(m00_axi_aruser),
				       .M_AXI_ARVALID(m00_axi_arvalid),
				       .M_AXI_ARREADY(m00_axi_arready),
				       .M_AXI_RID(m00_axi_rid),
				       .M_AXI_RDATA(m00_axi_rdata),
				       .M_AXI_RRESP(m00_axi_rresp),
				       .M_AXI_RLAST(m00_axi_rlast),
				       .M_AXI_RUSER(m00_axi_ruser),
				       .M_AXI_RVALID(m00_axi_rvalid),
				       .M_AXI_RREADY(m00_axi_rready)
				       );

   // Add user logic here

   /* the DMA mover, driven by the ARM's board model for its 53C810 (the
    * es40_soc dma_cmd_* port; docs/es40/scsi-53c810.md, the ARM-model route):
    *   write 0x1A : guest byte address        write 0x1B : [31] to guest, [23:0] bytes
    *   write 0x1C : a new value issues the command (the mover takes it when idle)
    *   read 0x25  : [31:16] commands done (mod 2^16), [1] busy
    * the staging side is fixed at MV_SPA, 8 MB into the window's staging region */
   localparam [31:0] MV_SPA = 32'h1e800000;
   wire w_mv_busy, w_mv_done;
   reg [31:0] r_mv_seq;
   reg r_mv_go;
   reg [15:0] r_mv_done_cnt;
   always @(posedge s00_axi_aclk)
     begin
	if(w_reset | w_rvcontrol[0])
	  begin
	     r_mv_seq <= w_ring_scsi_rd_seq;
	     r_mv_go <= 1'b0;
	     r_mv_done_cnt <= 16'd0;
	  end
	else
	  begin
	     r_mv_go <= (w_ring_scsi_rd_seq != r_mv_seq) & !w_mv_busy & !r_mv_go;
	     if((w_ring_scsi_rd_seq != r_mv_seq) & !w_mv_busy & !r_mv_go)
	       begin
		  r_mv_seq <= w_ring_scsi_rd_seq;
	       end
	     if(w_mv_done)
	       begin
		  r_mv_done_cnt <= r_mv_done_cnt + 16'd1;
	       end
	  end
     end

   wire [31:0] w_ext_flush_stat = {r_mv_done_cnt, 14'd0, 1'b0, w_mv_busy};   // S00_AXI read 0x25 : reads {done, 14'd0, busy, 0}
   wire [31:0] w_ext_flush_cycles = 32'd0;   // S00_AXI read 0x24
   /* Electric Vlasic ES40 : es40_soc = axpcore (21264) + the PA<43> split.  Guest
    * DRAM goes out on lane 0 of the M00 master; every I/O-space access (Tsunami,
    * the M1543C, flash, PCI config) becomes a record in the window's ring on lane
    * 1, served by es40_board_t on the ARM (docs/common/arm-window.md).
    *
    * DRAM layout (offsets from base, write 0x06; mask, write 0x08) - Kodiak's:
    *   0x00000000  guest RAM, pa = offset (256 MB : es40_board_t mem_bits 28)
    *   0x1e000000  the window's staging region (prod at +0x60, the ring at +0x200000)
    *
    * Kodiak's S00 register map is kept as-is; the ES40 uses (docs/es40/fpga-regs.md):
    *   write 0x04 (control) : [0] reset, [1] resume, [24] reset_pal_en, [25] reset_palmode
    *   write 0x05           : resume_pc (the SROM stub's entry)
    *   write 0x09 (bp_pc)   : reset_pal_base[31:0]   (the 21264 PAL_BASE at reset)
    *   write 0x0A (bp_wp_addr) : reset_i_ctl[31:0]
    *   write 0x20-0x23      : window ANS_LO, ANS_HI, ANS_SEQ, CONS
    *   write 0x2a (ext_irq) : alpha_eir[5:0] (Tsunami irq_h<5:0>)
    *   read 0x20 / 0x21     : window prod / {pend, pend_seq}
    *   read 0x2a / 0x2b     : cycle counter (the board model's clock) */
   wire [43:0] w_soc_mem_req_addr;
   /* cached PAs are below 2^PA_WIDTH (32) : the I/O half never reaches M00 */
   assign w_mem_req_addr = w_soc_mem_req_addr[35:0];
   wire [31:0] w_soc_mem2_req_addr;
   assign w_mem2_req_addr = {4'd0, w_soc_mem2_req_addr};
   wire [63:0] w_retire_pc, w_retire_two_pc, w_epc_soc;
   /* the retire ring's register writebacks (below) */
   wire [6:0]  w_rr_ptr0, w_rr_ptr1;
   wire [63:0] w_rr_data0, w_rr_data1;
   wire        w_rr_val0, w_rr_val1;
   assign w_pc = w_retire_pc[31:0];
   assign w_pc2 = w_retire_two_pc[31:0];
   assign w_epc64 = w_epc_soc;
   wire [4:0] w_l2state5;
   assign w_l2state = w_l2state5[3:0];
   wire [5:0] w_soc_inflight;
   assign w_inflight = w_soc_inflight;

   es40_soc
     es40soc0 (
	       .clk(s00_axi_aclk),
	       .reset(w_reset | w_rvcontrol[0]),
	       .syscall_emu(1'b0),
	       .core_state(w_state),
	       .l1i_state(),
	       .l1d_state(w_dstate),
	       .l2_state(w_l2state5),
	       .mmu_state(),
	       .rob_ptr(),
	       .memq_empty(w_memq_empty),
	       .putchar_fifo_out(w_putchar_fifo_out),
	       .putchar_fifo_empty(w_putchar_fifo_empty),
	       .putchar_fifo_pop(w_putchar_fifo_pop),
	       .putchar_fifo_wptr(w_putchar_fifo_wptr),
	       .putchar_fifo_rptr(w_putchar_fifo_rptr),
	       .took_exc(),
	       .took_exc_cause(),
	       .paging_active(),
	       .page_table_root(),
	       .extern_irq(1'b0),
	       .alpha_eir(w_ext_irq[5:0]),
	       .reset_pal_en(w_rvcontrol[24]),
	       .reset_palmode(w_rvcontrol[25]),
	       .reset_pal_base({32'd0, w_bp_pc}),
	       .reset_i_ctl({32'd0, w_bp_wp_addr}),
	       .resume(w_rvcontrol[1]),
	       .resume_pc({32'd0, w_resume_pc}),
	       .in_flush_mode(w_in_flush),
	       .ready_for_resume(w_ready),
	       .branch_pc(),
	       .branch_pc_valid(),
	       .branch_fault(),
	       .l1i_cache_accesses(w_l1i_cache_accesses),
	       .l1i_cache_hits(w_l1i_cache_hits),
	       .l1d_cache_accesses(w_l1d_cache_accesses),
	       .l1d_cache_hits(w_l1d_cache_hits),
	       .l2_cache_accesses(w_l2_cache_accesses),
	       .l2_cache_hits(w_l2_cache_hits),
	       .pmu_sel(w_pmu_sel_q),
	       .pmu_value(w_pmu_value),
	       .l1i_tlb_accesses(),
	       .l1i_tlb_hits(),
	       .l1d_tlb_accesses(),
	       .l1d_tlb_hits(),
	       .mem_req_valid(w_mem_req_valid),
	       .mem_req_addr(w_soc_mem_req_addr),
	       .mem_req_tag(w_mem_req_tag),
	       .mem_req_store_data(w_mem_req_store_data),
	       .mem_req_opcode(w_mem_req_opcode),
	       .mem_req_mask(w_mem_req_mask),
	       .mem_req_uncached(),
	       .mem_rsp_valid(w_mem_rsp_valid),
	       .mem_req_gnt(w_mem_req_gnt),
	       .mem_rsp_tag(w_mem_rsp_tag),
	       .mem_rsp_load_data(w_load_data),
	       .alloc_valid(),
	       .alloc_two_valid(),
	       .iq_one_valid(),
	       .iq_none_valid(),
	       .in_branch_recovery(),
	       .retire_reg_ptr(w_rr_ptr0),
	       .retire_reg_data(w_rr_data0),
	       .retire_reg_valid(w_rr_val0),
	       .retire_reg_two_ptr(w_rr_ptr1),
	       .retire_reg_two_data(w_rr_data1),
	       .retire_reg_two_valid(w_rr_val1),
	       .retire_valid(w_pc_valid),
	       .retire_two_valid(w_pc2_valid),
	       .rob_empty(),
	       .retire_pc(w_retire_pc),
	       .retire_two_pc(w_retire_two_pc),
	       .monitor_ack(1'b0),
	       .took_irq(),
	       .got_break(w_got_break),
	       .got_ud(w_got_ud),
	       .got_bad_addr(w_got_bad_addr),
	       .got_monitor(),
	       .inflight(w_soc_inflight),
	       .epc(w_epc_soc),
	       .restart_ack(),
	       .priv(),
	       .pending_irq(),
	       .win_cons(w_gio_cons),
	       .win_ans_lo(w_gio_ans_lo),
	       .win_ans_hi(w_gio_ans_hi),
	       .win_ans_seq(w_gio_ans_seq),
	       .win_prod(w_gio_prod),
	       .win_pend(w_gio_pend),
	       .win_pend_seq(w_gio_pend_seq),
	       .mem2_req_valid(w_mem2_req_valid),
	       .mem2_req_addr(w_soc_mem2_req_addr),
	       .mem2_req_opcode(w_mem2_req_opcode),
	       .mem2_req_store_data(w_mem2_req_store_data),
	       .mem2_req_mask(w_mem2_req_mask),
	       .mem2_rsp_valid(w_mem2_rsp_valid),
	       .mem2_rsp_load_data(w_mem2_load_data),
	       /* the DMA mover's command port: sym810.sv will drive it, nothing does yet */
	       .dma_cmd_valid(r_mv_go),
	       .dma_cmd_to_guest(w_ring_scsi_rd_beats[31]),
	       .dma_cmd_gpa(w_ring_scsi_cq_cons),
	       .dma_cmd_spa(MV_SPA),
	       .dma_cmd_len(w_ring_scsi_rd_beats[23:0]),
	       .dma_busy(w_mv_busy),
	       .dma_done(w_mv_done),
	       /* the 53C810 is the ARM's board model (sym_rtl 0) : sym810.sv idle */
	       .sym_rtl(1'b0),
	       .fb_decode(w_fb_decode),
	       .sym_cfg_cmd(8'd0),
	       .sym_io_base(24'd0),
	       .sym_mem_base(24'd0),
	       .sym_win_en(4'd0),
	       .sym_win_sg(4'd0),
	       .sym_win_base(48'd0),
	       .sym_win_mask(48'd0),
	       .sym_win_tba(100'd0),
	       .sym_ns_per_cycle(8'd10),
	       .sym_irq(),
	       .sym_insn_done(),
	       .sym_insn_dsp(),
	       .sym_acc_done(),
	       .sym_acc_st(),
	       .sym_acc_pa(),
	       .sym_acc_mask(),
	       .sym_acc_wdata(),
	       .sym_acc_rdata(),
	       .sym_dbg_regs(),
	       .sym_dbg_carry()
	       );

   /* retire ring (debug) : the last 512 retire cycles, both slots
    *   {pc[31:0], {v, reg_v, 23'd0, reg_ptr[6:0]}, data[31:0], data[63:32]} x 2 = 8 words.
    * write 0x0B (bp_wp_val) : match value, 0 = off.  the first retired register
    * write whose low 32 bits equal it triggers (so a sign-extended KSEG return
    * address works); the ring then records 16 more retire cycles and freezes
    * (until the core is reset).
    *   write 0x17 (dbg_trace_index) : {row[8:0], word[2:0]}
    *   read 0x18 : that word (registered : read it twice after a new index)
    *   read 0x19 : {r_rr_frozen, r_rr_trig, 5'd0, r_rr_wptr[8:0]} */
   reg [255:0] r_rr_mem [0:511];
   reg [8:0]   r_rr_wptr;
   reg 	       r_rr_trig, r_rr_frozen;
   reg [6:0]   r_rr_left;
   reg [255:0] r_rr_rd;
   wire        w_rr_any = w_pc_valid | w_pc2_valid;
   wire        w_rr_hit = (w_bp_wp_val != 32'd0) &
	       ((w_rr_val0 & (w_rr_data0[31:0] == w_bp_wp_val)) |
		(w_rr_val1 & (w_rr_data1[31:0] == w_bp_wp_val)));
   always @(posedge s00_axi_aclk)
     begin
	if(w_rr_any & !r_rr_frozen)
	  begin
	     r_rr_mem[r_rr_wptr] <= {w_rr_data1, 1'b0, w_rr_val1, w_pc2_valid, 22'd0, w_rr_ptr1, w_retire_two_pc[31:0],
				     w_rr_data0, 1'b0, w_rr_val0, w_pc_valid, 22'd0, w_rr_ptr0, w_retire_pc[31:0]};
	  end
	r_rr_rd <= r_rr_mem[w_trace_index[11:3]];
     end
   always @(posedge s00_axi_aclk)
     begin
	if(w_reset | w_rvcontrol[0])
	  begin
	     r_rr_wptr <= 9'd0;
	     r_rr_trig <= 1'b0;
	     r_rr_frozen <= 1'b0;
	     r_rr_left <= 7'd16;
	  end
	else if(w_rr_any & !r_rr_frozen)
	  begin
	     r_rr_wptr <= r_rr_wptr + 9'd1;
	     if(r_rr_trig | w_rr_hit)
	       begin
		  r_rr_trig <= 1'b1;
		  r_rr_left <= r_rr_left - 7'd1;
		  if(r_rr_left == 7'd1)
		    begin
		       r_rr_frozen <= 1'b1;
		    end
	       end
	  end
     end
   assign w_trace_data = (w_trace_index[2:0] == 3'd0) ? r_rr_rd[31:0] :
			 (w_trace_index[2:0] == 3'd1) ? r_rr_rd[63:32] :
			 (w_trace_index[2:0] == 3'd2) ? r_rr_rd[95:64] :
			 (w_trace_index[2:0] == 3'd3) ? r_rr_rd[127:96] :
			 (w_trace_index[2:0] == 3'd4) ? r_rr_rd[159:128] :
			 (w_trace_index[2:0] == 3'd5) ? r_rr_rd[191:160] :
			 (w_trace_index[2:0] == 3'd6) ? r_rr_rd[223:192] :
			 r_rr_rd[255:224];
   assign w_trace_wptr = {r_rr_frozen, r_rr_trig, 5'd0, r_rr_wptr};

   // tie-offs for the Henry/Kodiak status, debug taps and devices the ES40 does not have
   assign w_istate = 3'd0;
   assign w_l2rsp_state = 4'd0;
   assign w_dbg_rob_inflight = 32'd0;
   assign w_dbg_head_pc = 64'd0;
   assign w_dbg_head_status = 32'd0;
   assign w_dbg_frozen = 3'd0;
   assign w_dbg_wp_data = 32'd0;
   assign w_wf_epc = 32'd0;
   assign w_wf_badv = 32'd0;
   assign w_wf_stat = 32'd0;
   assign w_l1i_flush_done = 1'b0;
   assign w_l1d_flush_done = 1'b0;
   assign w_l2_flush_done = 1'b0;
   assign w_snoop_done_seq = 32'd0;
   assign w_iommu_ctrl = 32'd0;
   assign w_iommu_base = 32'd0;
   assign w_sys_reset_cnt = 32'd0;
   assign w_badvaddr64 = 64'd0;
   assign w_status_reg = 32'd0;
   assign w_cause = 5'd0;
   assign w_cur_asid = 8'd0;
   assign w_trace_overflow = 1'b0;
   assign w_trace_ring_wptr = 32'd0;
   assign w_reg_ptr0 = 5'd0;
   assign w_reg_ptr1 = 5'd0;
   assign w_reg_data0 = 32'd0;
   assign w_reg_data1 = 32'd0;
   assign w_reg_val0 = 1'b0;
   assign w_reg_val1 = 1'b0;
   assign w_ring_tx_cons = 32'd0;
   assign w_ring_rx_prod = 32'd0;
   assign w_vdma_stat0 = 32'd0;
   assign w_vdma_stat1 = 32'd0;
   assign w_scsi_dbg = 32'd0;
   assign w_enet_tx_req_seq = 32'd0;
   assign w_enet_tx_nbdp = 32'd0;
   assign w_enet_rx_arm_seq = 32'd0;
   assign w_enet_rx_nbdp = 32'd0;
   assign w_op             = 7'd0;
   assign w_op2            = 7'd0;
   assign w_branch_pc      = 32'd0;
   assign w_branch_val     = 1'b0;
   assign w_branch_fault   = 1'b0;

endmodule

/* cnt_pipe -- N-stage register pipeline for a wide debug-counter bus.
 *
 * Lives in THIS file on purpose: the IP's component.xml lists exactly four
 * source files, so a new cnt_pipe.v would be copied into hdl/ by
 * gen_mipscore.sh and then silently NOT compiled -- synthesis would fail on an
 * unresolved module.  Keeping it here means internal RTL edits still never
 * require re-packaging the IP.
 *
 * WHY IT EXISTS: the cache performance counters (l1i/l1d/l2 accesses and hits)
 * live deep inside the caches and feed a 64-entry AXI readback mux at the chip
 * edge -- a long route into wide combinational select logic, historically a
 * major source of timing pressure here.  Software samples these at Hz rates, so
 * latency is entirely free; pipelining lets the placer/router turn one long hop
 * into N short ones.
 *
 * THE ATTRIBUTES ARE NOT OPTIONAL.  A flop chain with no logic between stages is
 * precisely what Vivado's SRL inference targets: it packs all N stages into one
 * SRL16/SRL32 inside a SINGLE LUT at a SINGLE site.  That simulates identically
 * and reports the same latency while completely defeating the purpose, because
 * the long route remains a single hop into the SRL.  Both attributes are needed
 * -- shreg_extract disables the inference, srl_style pins the implementation to
 * real registers.  Verify it held: "LUT as Memory" in the utilization report
 * must NOT grow when this is added (6 * 32 * 10 = 1920 new FFs instead).
 */
module cnt_pipe(clk, in, out);
   parameter W = 32;
   parameter N = 10;
   input wire 		clk;
   input wire [W-1:0] 	in;
   output wire [W-1:0] 	out;

   (* shreg_extract = "no", srl_style = "register" *)
   reg [W-1:0] 		r_pipe [N-1:0];

   integer 		i;
   always @(posedge clk)
     begin
	r_pipe[0] <= in;
	for(i = 1; i < N; i = i + 1)
	  begin
	     r_pipe[i] <= r_pipe[i-1];
	  end
     end // always

   assign out = r_pipe[N-1];
endmodule // cnt_pipe

