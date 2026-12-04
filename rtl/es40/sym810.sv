`include "machine.vh"
// -----------------------------------------------------------------------------
// sym810.sv -- NCR / Symbios 53C810 PCI-SCSI I/O processor (docs/es40/scsi-53c810.md).
//
// Written against axpcore's behavioural model (sym810.{cc,hh}, itself from the NCR
// 53C810 Data Manual, May 1993) and checked against it in es40_tb; the comments
// name the C++ function each piece mirrors.  Section numbers are the manual's.
//
// This file so far: the operating registers (chapter 5) with their side effects,
// interrupt status, masking and stacking (chapter 2), the SCRIPTS processor
// (chapter 6) for every instruction class but the bus data phases, and the
// selection / general purpose timers in guest time.  No target is attached yet
// (tgt_present comes later with the virtual target): a SELECT always times out
// and a Block Move waits for a REQ that never comes, as the C++ model does with
// no disk.
//
// Three ways in to the register file, all through one byte port (read8/write8 in
// the C++), one byte a cycle, the host first:
//   host     the CPU's uncached beat to the I/O or memory BAR (es40_soc decodes
//            it): the enabled bytes in ascending order, as es40_board_t::sym_read/
//            sym_write, so a wide read of DSTAT/SIST clears them and a write that
//            ends in DSP<31:24> starts SCRIPTS with the whole new DSP
//   SCRIPTS  Read/Write instructions (source read, then result write)
//   SCRIPTS  a Memory Move whose source or destination is one of our own BARs
//            (drivers save and restore registers that way: the 53C810 has no
//            Load/Store), byte by byte as es40_board_t::pci_master
//
// Guest memory (SCRIPTS fetches, indirect / table indirect operands, Memory Move)
// is one 16-byte beat at a time through dma_snoop_shim, held until mem_rsp_valid.
// The PCI address goes through the Pchip0 DMA windows the board model programs
// (Tsunami HRM 10.1.4, es40_board_t::pci_window): direct mapped, or scatter-gather
// through an 8-byte PTE read from guest memory first (no TLB: one PTE read per
// access).  Tru64 puts its SCRIPTS in a scatter-gather window.  No window, a bad
// PTE, a PA outside guest RAM, or I/O space other than our own BAR is a master
// abort: DSTAT BF.
//
// Memory Move moves a word (4 bytes) at a time -- source and destination share
// A<1:0> -- reading the source word, then writing it, ascending.
// -----------------------------------------------------------------------------
module sym810
  (
   clk,
   reset,
   host_valid,
   host_st,
   host_line,
   host_mask,
   host_wdata,
   host_done,
   host_rdata,
   cfg_cmd,
   cfg_io_base,
   cfg_mem_base,
   win_en,
   win_sg,
   win_base,
   win_mask,
   win_tba,
   ns_per_cycle,
   irq,
   mem_req_valid,
   mem_req_addr,
   mem_req_opcode,
   mem_req_store_data,
   mem_req_mask,
   mem_rsp_valid,
   mem_rsp_load_data,
   dbg_insn_done,
   dbg_insn_dsp,
   dbg_regs,
   dbg_carry
   );
   input logic clk;
   input logic reset;
   // ---- the CPU's beat to a BAR: line = BAR offset<7:4>, mask = byte enables ----
   input logic host_valid;            /* a pulse; not again before host_done */
   input logic host_st;
   input logic [3:0] host_line;
   input logic [15:0] host_mask;
   input logic [127:0] host_wdata;
   output logic host_done;
   output logic [127:0] host_rdata;
   // ---- PCI configuration, owned by the board model ----
   input logic [7:0] cfg_cmd;         /* command<7:0>: [0] I/O, [1] memory, [2] bus master */
   input logic [31:8] cfg_io_base;    /* BAR0 */
   input logic [31:8] cfg_mem_base;   /* BAR1 */
   // ---- Pchip0 DMA windows 0-3 (WSBAn, WSMn, TBAn), owned by the board model ----
   input logic [3:0] win_en;
   input logic [3:0] win_sg;
   input logic [3:0][11:0] win_base;  /* WSBA<31:20> */
   input logic [3:0][11:0] win_mask;  /* WSM<31:20> */
   input logic [3:0][24:0] win_tba;   /* TBA<34:10> */
   // ---- guest time: the board model's ns per clock ----
   input logic [7:0] ns_per_cycle;
   output logic irq;                  /* INTA/, active high */
   // ---- guest memory: dma_snoop_shim upstream, 16-byte beats ----
   output logic mem_req_valid;
   output logic [`PA_WIDTH-1:0] mem_req_addr;
   output logic [4:0] mem_req_opcode;
   output logic [127:0] mem_req_store_data;
   output logic [15:0] mem_req_mask;
   input logic mem_rsp_valid;
   input logic [127:0] mem_rsp_load_data;
   // ---- es40_tb: one pulse per SCRIPTS instruction finished, and where it was ----
   output logic dbg_insn_done;
   output logic [31:0] dbg_insn_dsp;
   output logic [8*96-1:0] dbg_regs;  /* the register file, byte i at [8i+7:8i] */
   output logic dbg_carry;

   // =====================================================================
   //  Register offsets (Figure 5-1) and status bits
   // =====================================================================
   localparam SCNTL0 = 7'h00, SCNTL1 = 7'h01, SCNTL2 = 7'h02, SCNTL3 = 7'h03, SCID = 7'h04,
     SXFER = 7'h05, SDID = 7'h06, GPREG = 7'h07, SFBR = 7'h08, SOCL = 7'h09, SSID = 7'h0a,
     SBCL = 7'h0b, DSTAT = 7'h0c, SSTAT0 = 7'h0d, SSTAT1 = 7'h0e, SSTAT2 = 7'h0f, DSA = 7'h10,
     ISTAT = 7'h14, CTEST0 = 7'h18, CTEST1 = 7'h19, CTEST2 = 7'h1a, CTEST3 = 7'h1b, TEMP = 7'h1c,
     DFIFO = 7'h20, CTEST4 = 7'h21, CTEST5 = 7'h22, CTEST6 = 7'h23, DBC = 7'h24, DCMD = 7'h27,
     DNAD = 7'h28, DSP = 7'h2c, DSPS = 7'h30, SCRATCHA = 7'h34, DMODE = 7'h38, DIEN = 7'h39,
     DWT = 7'h3a, DCNTL = 7'h3b, ADDER = 7'h3c, SIEN0 = 7'h40, SIEN1 = 7'h41, SIST0 = 7'h42,
     SIST1 = 7'h43, SLPAR = 7'h44, MACNTL = 7'h46, GPCNTL = 7'h47, STIME0 = 7'h48,
     STIME1 = 7'h49, RESPID = 7'h4a, STEST0 = 7'h4c, STEST1 = 7'h4d, STEST2 = 7'h4e,
     STEST3 = 7'h4f, SIDL = 7'h50, SODL = 7'h54, SBDL = 7'h58, SCRATCHB = 7'h5c;
   localparam NREG = 96;

   /* ISTAT */
   localparam IS_ABRT = 8'h80, IS_SRST = 8'h40, IS_SIGP = 8'h20, IS_SEM = 8'h10, IS_CON = 8'h08,
     IS_INTF = 8'h04, IS_SIP = 8'h02, IS_DIP = 8'h01;
   /* DSTAT */
   localparam DS_DFE = 8'h80, DS_BF = 8'h20, DS_ABRT = 8'h10, DS_SSI = 8'h08, DS_SIR = 8'h04,
     DS_IID = 8'h01;
   /* SIST0 / SIST1 */
   localparam S0_MA = 8'h80, S0_CMP = 8'h40, S0_SEL = 8'h20, S0_RSL = 8'h10, S0_UDC = 8'h04,
     S0_RST = 8'h02;
   localparam S1_STO = 8'h04, S1_GEN = 8'h02;

   /* the SCRIPTS processor */
   typedef enum logic [4:0] {
      X_IDLE = 5'd0,     // not running
      X_F0 = 5'd1,       // fetch DCMD/DBC at DSP
      X_F1 = 5'd2,       // fetch DSPS at DSP + 4
      X_F2 = 5'd3,       // Memory Move: fetch the destination at DSP + 8
      X_EXEC = 5'd4,     // decode and run (re-entered while the bus blocks it)
      X_RW_WR = 5'd5,    // Read/Write: the result back through the byte port
      X_BM_TI0 = 5'd6,   // Block Move table indirect: count at DSA + offset
      X_BM_TI1 = 5'd7,   //   ... address at DSA + offset + 4
      X_BM_IND = 5'd8,   // Block Move indirect: address at DSPS
      X_BM_WAIT = 5'd9,  // Block Move: loaded, waiting for REQ
      X_SEL_TI = 5'd10,  // SELECT table indirect: the ID word at DSA + offset
      X_MM_RD = 5'd11,   // Memory Move: read the source word
      X_MM_WR = 5'd12,   //   ... write it to the destination
      X_DONE = 5'd13     // the instruction finished: single step?
   } xstate_t;

   /* the memory client */
   typedef enum logic [2:0] {
      M_IDLE = 3'd0,
      M_PTE = 3'd1,      // scatter-gather: the PTE beat
      M_ACC = 3'd2,      // the access beat
      M_DONE = 3'd3,     // pulse done
      M_ERR = 3'd4       // pulse done with a master abort
   } mstate_t;

   // =====================================================================
   //  State
   // =====================================================================
   logic [7:0] r_reg [0:NREG-1];
   logic [7:0] n_reg [0:NREG-1];
   logic [7:0] r_istat, n_istat;
   logic [7:0] r_dstat, n_dstat, r_sist0, n_sist0, r_sist1, n_sist1;
   logic [7:0] r_dstat_stk, n_dstat_stk, r_sist0_stk, n_sist0_stk, r_sist1_stk, n_sist1_stk;
   logic r_irq, n_irq;
   logic r_carry, n_carry;
   logic r_ddir, n_ddir;
   logic [31:0] r_adder, n_adder;
   logic [7:0] r_sidl, n_sidl;

   /* SCRIPTS */
   xstate_t r_xs, n_xs;
   logic [31:0] r_w0, n_w0;                 /* the fetched first longword until the rest arrives */
   logic [31:0] r_w1, n_w1;
   logic [31:0] r_mm_dst, n_mm_dst;         /* Memory Move destination (the TEMP shadow) */
   logic [31:0] r_mm_src, n_mm_src;         /* Memory Move: next source / destination / bytes left */
   logic [31:0] r_mm_cur, n_mm_cur;
   logic [23:0] r_mm_n, n_mm_n;
   logic [31:0] r_mm_word, n_mm_word;       /* the word in flight */
   logic [1:0] r_rb, n_rb;                  /* byte of a register word in flight */
   logic [7:0] r_rw_res, n_rw_res;          /* Read/Write result */
   logic [31:0] r_insn_dsp, n_insn_dsp;     /* where the running instruction was fetched */

   /* the bus, initiator side (no target yet) */
   logic r_atn, n_atn;
   logic r_ack_held, n_ack_held;
   logic r_ldsc, n_ldsc;
   logic r_won_arb, n_won_arb;
   logic r_bus_rst, n_bus_rst;
   logic [2:0] r_phase_latch, n_phase_latch;
   logic r_connected, n_connected;
   logic r_sel_pending, n_sel_pending;
   logic r_sel_armed, n_sel_armed;
   logic [47:0] r_sel_deadline, n_sel_deadline;
   logic r_gen_armed, n_gen_armed;
   logic [47:0] r_gen_deadline, n_gen_deadline;
   logic [47:0] r_ns;                       /* guest time */

   /* the host beat */
   logic r_h_busy, n_h_busy;
   logic r_h_st, n_h_st;
   logic [3:0] r_h_line, n_h_line;
   logic [15:0] r_h_mask, n_h_mask;
   logic [127:0] r_h_wdata, n_h_wdata;
   logic [127:0] r_h_rdata, n_h_rdata;
   logic r_h_done, n_h_done;

   /* the memory client */
   mstate_t r_ms, n_ms;
   logic [31:0] r_mc_pci, n_mc_pci;
   logic r_mc_wr, n_mc_wr;
   logic [31:0] r_mc_pa, n_mc_pa;
   logic [127:0] r_mc_data, n_mc_data;      /* store data in, load data out */
   logic [15:0] r_mc_mask, n_mc_mask;

   // =====================================================================
   //  Register views
   // =====================================================================
   wire [31:0] w_dsp = {r_reg[DSP+3], r_reg[DSP+2], r_reg[DSP+1], r_reg[DSP]};
   wire [31:0] w_dsps = {r_reg[DSPS+3], r_reg[DSPS+2], r_reg[DSPS+1], r_reg[DSPS]};
   wire [31:0] w_dsa = {r_reg[DSA+3], r_reg[DSA+2], r_reg[DSA+1], r_reg[DSA]};
   wire [31:0] w_temp = {r_reg[TEMP+3], r_reg[TEMP+2], r_reg[TEMP+1], r_reg[TEMP]};
   wire [23:0] w_dbc = {r_reg[DBC+2], r_reg[DBC+1], r_reg[DBC]};
   wire [7:0]  w_dcmd = r_reg[DCMD];
   wire        w_tgt_mode = r_reg[SCNTL0][0];

   function automatic [31:0] sext24(input logic [23:0] v);
      sext24 = {{8{v[23]}}, v};
   endfunction

   /* STIME0 SEL / STIME1 GEN: 0 disabled, else 100us << (code - 1) */
   function automatic [47:0] timer_ns(input logic [3:0] code);
      logic [47:0] t;
      t = 48'd100000 << (code - 4'd1);
      timer_ns = (code == 4'd0) ? 48'd0 : t;
   endfunction

   function automatic [3:0] lowest_set(input logic [15:0] m);
      logic [3:0] idx;
      idx = 4'd0;
      for(integer i = 15; i >= 0; i = i - 1)
	begin
	   if(m[i])
	     begin
		idx = i[3:0];
	     end
	end
      lowest_set = idx;
   endfunction

   // =====================================================================
   //  PCI address decode: our own BARs, then the Pchip0 windows
   // =====================================================================
   /* a SCRIPTS-side access to PCI address a, in I/O (io) or memory space, that
    * is one of our own registers (es40_board_t::sym_io_hit / sym_mem_hit) */
   function automatic logic self_hit(input logic [31:0] a, input logic io);
      logic hit;
      if(io)
	begin
	   hit = cfg_cmd[0] & (cfg_io_base != 24'd0) & (a[31:8] == cfg_io_base);
	end
      else
	begin
	   hit = cfg_cmd[1] & (cfg_mem_base != 24'd0) & (a[31:8] == cfg_mem_base);
	end
      self_hit = hit;
   endfunction

   /* the window that claims PCI address r_mc_pci (es40_board_t::pci_window) */
   logic       w_win_hit, w_win_sg;
   logic [1:0] w_win_idx;
   logic [31:0] w_win_m;
   logic [34:0] w_win_tba;
   always_comb
     begin
	w_win_hit = 1'b0;
	w_win_sg = 1'b0;
	w_win_idx = 2'd0;
	for(integer w = 3; w >= 0; w = w - 1)
	  begin
	     if(win_en[w] && (((r_mc_pci[31:20] ^ win_base[w]) & ~win_mask[w]) == 12'd0))
	       begin
		  w_win_hit = 1'b1;
		  w_win_sg = win_sg[w];
		  w_win_idx = w[1:0];
	       end
	  end
	w_win_m = {win_mask[w_win_idx], 20'hfffff};
	w_win_tba = {win_tba[w_win_idx], 10'd0};
     end // always_comb

   /* direct: TBA<34:n> : ad<n-1:0>; scatter-gather: the PTE at TBA<34:n-10> : ad<n-1:13> */
   wire [34:0] w_direct_pa = (w_win_tba & ~{3'd0, w_win_m}) | {3'd0, r_mc_pci & w_win_m};
   wire [34:0] w_pte_pa = (w_win_tba & ~{13'd0, w_win_m[31:10]}) |
	       {13'd0, (r_mc_pci[31:13] & w_win_m[31:13]), 3'd0};
   wire [63:0] w_pte = w_pte_pa[3] ? mem_rsp_load_data[127:64] : mem_rsp_load_data[63:0];
   wire [34:0] w_sg_pa = {w_pte[22:1], r_mc_pci[12:0]};

   logic t_mc_req, t_mc_wr;
   logic [31:0] t_mc_pci;
   logic [127:0] t_mc_wdata;
   logic [15:0] t_mc_wmask;

   // =====================================================================
   //  The memory client: one beat at PCI address r_mc_pci, held request in
   //  (t_mc_req from the SCRIPTS processor until w_mc_done)
   // =====================================================================
   /* a response is ours only if it answers the request now held: a restart or
    * halt can leave an earlier one in flight, which then finishes unheard */
   wire w_mc_mine = (r_mc_pci == t_mc_pci) & (r_mc_wr == t_mc_wr);
   wire w_mc_done = ((r_ms == M_DONE) | (r_ms == M_ERR)) & w_mc_mine;
   wire w_mc_err = (r_ms == M_ERR);

   always_comb
     begin
	n_ms = r_ms;
	n_mc_pci = r_mc_pci;
	n_mc_wr = r_mc_wr;
	n_mc_pa = r_mc_pa;
	n_mc_data = r_mc_data;
	n_mc_mask = r_mc_mask;
	mem_req_valid = 1'b0;
	mem_req_addr = {r_mc_pa[`PA_WIDTH-1:4], 4'd0};
	mem_req_opcode = r_mc_wr ? 5'd7 : 5'd4;
	mem_req_store_data = r_mc_data;
	mem_req_mask = r_mc_wr ? r_mc_mask : 16'd0;
	case(r_ms)
	  M_IDLE:
	    begin
	       if(t_mc_req)
		 begin
		    n_mc_pci = t_mc_pci;
		    n_mc_wr = t_mc_wr;
		    n_mc_data = t_mc_wdata;
		    n_mc_mask = t_mc_wmask;
		    n_ms = M_PTE;
		 end
	    end
	  M_PTE:
	    begin
	       /* the window decode of r_mc_pci, now registered */
	       if(!w_win_hit)
		 begin
		    n_ms = M_ERR;
		 end
	       else if(!w_win_sg)
		 begin
		    n_mc_pa = w_direct_pa[31:0];
		    n_ms = (w_direct_pa[34:28] == 7'd0) ? M_ACC : M_ERR;
		 end
	       else if(w_pte_pa[34:28] != 7'd0)
		 begin
		    n_ms = M_ERR;
		 end
	       else
		 begin
		    /* r_mc_pa holds the PTE's address while its beat is out */
		    mem_req_valid = 1'b1;
		    mem_req_addr = {w_pte_pa[`PA_WIDTH-1:4], 4'd0};
		    mem_req_opcode = 5'd4;
		    mem_req_mask = 16'd0;
		    n_mc_pa = w_pte_pa[31:0];
		    if(mem_rsp_valid)
		      begin
			 n_mc_pa = w_sg_pa[31:0];
			 n_ms = (w_pte[0] && (w_sg_pa[34:28] == 7'd0)) ? M_ACC : M_ERR;
		      end
		 end
	    end
	  M_ACC:
	    begin
	       mem_req_valid = 1'b1;
	       if(mem_rsp_valid)
		 begin
		    if(!r_mc_wr)
		      begin
			 n_mc_data = mem_rsp_load_data;
		      end
		    n_ms = M_DONE;
		 end
	    end
	  default:
	    begin
	       n_ms = M_IDLE;
	    end
	endcase // case (r_ms)
     end // always_comb

   // =====================================================================
   //  The byte port: read8 (combinational value; side effects in the main
   //  block) and write8, one access a cycle
   // =====================================================================
   logic t_bp_rd, t_bp_wr;
   logic [6:0] t_bp_off;
   logic [7:0] t_bp_wdata;
   logic [7:0] t_rd8;

   /* the target's bus phase (no target yet) */
   wire [2:0] w_tphase = 3'd0;

   always_comb
     begin
	case(t_bp_off)
	  SCNTL1: t_rd8 = (r_reg[SCNTL1] & ~8'h10) | (r_connected ? 8'h10 : 8'h00);
	  GPREG: t_rd8 = (r_reg[GPREG] & ~{6'd0, r_reg[GPCNTL][1:0]} & 8'h03) | {6'd0, r_reg[GPCNTL][1:0]};
	  SOCL: t_rd8 = (r_reg[SOCL] & ~8'h48) | (r_ack_held ? 8'h40 : 8'h00) | (r_atn ? 8'h08 : 8'h00);
	  SSID: t_rd8 = 8'h00;
	  SBCL: t_rd8 = (r_atn ? 8'h08 : 8'h00) | (r_ack_held ? 8'h40 : 8'h00) | (r_sel_pending ? 8'h10 : 8'h00) |
			(r_connected ? {!r_ack_held, 2'b01, 2'b00, w_tphase} : 8'h00);
	  DSTAT: t_rd8 = r_dstat | DS_DFE;
	  SSTAT0: t_rd8 = (r_won_arb ? 8'h04 : 8'h00) | (r_bus_rst ? 8'h02 : 8'h00);
	  SSTAT1: t_rd8 = {5'd0, r_phase_latch};
	  SSTAT2: t_rd8 = r_ldsc ? 8'h02 : 8'h00;
	  ISTAT: t_rd8 = (r_istat & ~IS_CON) | (r_connected ? IS_CON : 8'h00);
	  CTEST1: t_rd8 = 8'hf0;
	  CTEST2: t_rd8 = {r_ddir, r_istat[5], cfg_cmd[0], cfg_cmd[1], 3'd0, 1'b1};
	  CTEST3: t_rd8 = 8'h10 | (r_reg[CTEST3] & 8'h0a);
	  ADDER: t_rd8 = r_adder[7:0];
	  ADDER + 7'd1: t_rd8 = r_adder[15:8];
	  ADDER + 7'd2: t_rd8 = r_adder[23:16];
	  ADDER + 7'd3: t_rd8 = r_adder[31:24];
	  SIST0: t_rd8 = r_sist0;
	  SIST1: t_rd8 = r_sist1;
	  STEST0: t_rd8 = 8'h02;
	  STEST1: t_rd8 = r_reg[STEST1] & 8'h80;
	  SIDL: t_rd8 = r_sidl;
	  SBDL: t_rd8 = 8'h00;
	  default: t_rd8 = (t_bp_off >= 7'h60) ? 8'h00 : r_reg[t_bp_off];
	endcase // case (t_bp_off)
     end // always_comb

   // =====================================================================
   //  Who has the byte port this cycle: the host beat first, then SCRIPTS
   // =====================================================================
   wire [3:0] w_h_idx = lowest_set(r_h_mask);
   wire w_h_byte = r_h_busy & (r_h_mask != 16'd0);
   wire [127:0] w_h_wsh = r_h_wdata >> {w_h_idx, 3'd0};

   /* SCRIPTS Read/Write (DCMD 01 opcode 101-111): register a = DBC<22:16>, data8 = DBC<15:8> */
   wire [2:0] w_opc = w_dcmd[5:3];
   wire [2:0] w_oper = w_dcmd[2:0];
   wire [6:0] w_rw_a = w_dbc[22:16];
   wire [7:0] w_rw_d8 = w_dbc[15:8];

   /* Memory Move: the register byte of the word in flight when the source or
    * destination is our own BAR */
   wire w_mm_src_self = self_hit(r_mm_src, r_reg[DMODE][5]);
   wire w_mm_dst_self = self_hit(r_mm_cur, r_reg[DMODE][4]);
   /* the bytes of the word at r_mm_src / r_mm_cur that the move covers */
   wire [2:0] w_mm_lo = {1'b0, r_mm_src[1:0]};
   wire [24:0] w_mm_end = {1'b0, r_mm_n} + {22'd0, w_mm_lo};
   wire [2:0] w_mm_hi = (w_mm_end >= 25'd4) ? 3'd4 : w_mm_end[2:0];
   wire [3:0] w_mm_bmask = ((4'b1111 << w_mm_lo) & ~(4'b1111 << w_mm_hi));
   wire [2:0] w_mm_cnt = w_mm_hi - w_mm_lo;
   /* the first byte of the word the move covers, then the next */
   wire [1:0] w_mm_rb = (r_rb < r_mm_src[1:0]) ? r_mm_src[1:0] : r_rb;

   always_comb
     begin
	t_bp_rd = 1'b0;
	t_bp_wr = 1'b0;
	t_bp_off = 7'd0;
	t_bp_wdata = 8'd0;
	if(w_h_byte)
	  begin
	     t_bp_rd = !r_h_st;
	     t_bp_wr = r_h_st;
	     t_bp_off = {r_h_line[2:0], w_h_idx};   /* the upper half of the BAR mirrors the lower */
	     t_bp_wdata = w_h_wsh[7:0];
	  end
	else if((r_xs == X_EXEC) && (w_dcmd[7:6] == 2'b01) && (w_opc >= 3'd5) && (w_opc != 3'd5))
	  begin
	     t_bp_rd = 1'b1;
	     t_bp_off = w_rw_a;
	  end
	else if((r_xs == X_RW_WR) && !((w_opc == 3'd6) || (w_rw_a == SFBR)))
	  begin
	     t_bp_wr = 1'b1;
	     t_bp_off = w_rw_a;
	     t_bp_wdata = r_rw_res;
	  end
	else if((r_xs == X_MM_RD) && w_mm_src_self && w_mm_bmask[w_mm_rb])
	  begin
	     t_bp_rd = 1'b1;
	     t_bp_off = {r_mm_src[6:2], w_mm_rb};
	  end
	else if((r_xs == X_MM_WR) && w_mm_dst_self && w_mm_bmask[w_mm_rb])
	  begin
	     t_bp_wr = 1'b1;
	     t_bp_off = {r_mm_cur[6:2], w_mm_rb};
	     t_bp_wdata = (w_mm_rb == 2'd0) ? r_mm_word[7:0] :
			  (w_mm_rb == 2'd1) ? r_mm_word[15:8] :
			  (w_mm_rb == 2'd2) ? r_mm_word[23:16] : r_mm_word[31:24];
	  end
     end // always_comb

   // =====================================================================
   //  What the SCRIPTS processor asks the memory client for, by state
   // =====================================================================
   always_comb
     begin
	t_mc_req = 1'b0;
	t_mc_wr = 1'b0;
	t_mc_pci = w_dsp;
	t_mc_wdata = 128'd0;
	t_mc_wmask = 16'd0;
	case(r_xs)
	  X_F0:
	    begin
	       t_mc_req = 1'b1;
	    end
	  X_F1:
	    begin
	       t_mc_req = 1'b1;
	       t_mc_pci = w_dsp + 32'd4;
	    end
	  X_F2:
	    begin
	       t_mc_req = 1'b1;
	       t_mc_pci = w_dsp + 32'd8;
	    end
	  X_BM_TI0:
	    begin
	       t_mc_req = 1'b1;
	       t_mc_pci = w_dsa + sext24(w_dsps[23:0]);
	    end
	  X_BM_TI1:
	    begin
	       t_mc_req = 1'b1;
	       t_mc_pci = w_dsa + sext24(w_dsps[23:0]) + 32'd4;
	    end
	  X_BM_IND:
	    begin
	       t_mc_req = 1'b1;
	       t_mc_pci = w_dsps;
	    end
	  X_SEL_TI:
	    begin
	       t_mc_req = 1'b1;
	       t_mc_pci = w_dsa + sext24(w_dbc);
	    end
	  X_MM_RD:
	    begin
	       /* I/O space that is not our BAR is a master abort, with no cycle */
	       t_mc_req = !w_mm_src_self && !r_reg[DMODE][5];
	       t_mc_pci = r_mm_src;
	    end
	  X_MM_WR:
	    begin
	       t_mc_req = !w_mm_dst_self && !r_reg[DMODE][4];
	       t_mc_wr = 1'b1;
	       t_mc_pci = r_mm_cur;
	       t_mc_wdata = {4{r_mm_word}};
	       t_mc_wmask = {12'd0, w_mm_bmask} << {r_mm_cur[3:2], 2'd0};
	    end
	  default:
	    begin
	    end
	endcase // case (r_xs)
     end // always_comb

   /* the word of the client's beat at t_mc_pci */
   wire [31:0] w_mc_word = (t_mc_pci[3:2] == 2'd0) ? r_mc_data[31:0] :
	       (t_mc_pci[3:2] == 2'd1) ? r_mc_data[63:32] :
	       (t_mc_pci[3:2] == 2'd2) ? r_mc_data[95:64] : r_mc_data[127:96];

   // =====================================================================
   //  The main block: SCRIPTS, the byte port's side effects, timers,
   //  interrupts
   // =====================================================================
   logic [7:0] t_post_d, t_post_s0, t_post_s1;   /* posted this cycle (post_dma / post_scsi) */
   logic t_start, t_halt, t_soft_reset, t_insn_done;
   logic [7:0] t_src, t_res;
   logic [8:0] t_sum;
   logic t_taken, t_pm, t_dm;
   logic [31:0] t_target, t_word;
   logic t_stops;
   logic [7:0] t_nf0;

   always_comb
     begin
	for(integer i = 0; i < NREG; i = i + 1)
	  begin
	     n_reg[i] = r_reg[i];
	  end
	n_istat = r_istat;
	n_dstat = r_dstat;
	n_sist0 = r_sist0;
	n_sist1 = r_sist1;
	n_dstat_stk = r_dstat_stk;
	n_sist0_stk = r_sist0_stk;
	n_sist1_stk = r_sist1_stk;
	n_carry = r_carry;
	n_ddir = r_ddir;
	n_adder = r_adder;
	n_sidl = r_sidl;
	n_xs = r_xs;
	n_w0 = r_w0;
	n_w1 = r_w1;
	n_mm_dst = r_mm_dst;
	n_mm_src = r_mm_src;
	n_mm_cur = r_mm_cur;
	n_mm_n = r_mm_n;
	n_mm_word = r_mm_word;
	n_rb = r_rb;
	n_rw_res = r_rw_res;
	n_insn_dsp = r_insn_dsp;
	n_atn = r_atn;
	n_ack_held = r_ack_held;
	n_ldsc = r_ldsc;
	n_won_arb = r_won_arb;
	n_bus_rst = r_bus_rst;
	n_phase_latch = r_phase_latch;
	n_connected = r_connected;
	n_sel_pending = r_sel_pending;
	n_sel_armed = r_sel_armed;
	n_sel_deadline = r_sel_deadline;
	n_gen_armed = r_gen_armed;
	n_gen_deadline = r_gen_deadline;
	n_h_busy = r_h_busy;
	n_h_st = r_h_st;
	n_h_line = r_h_line;
	n_h_mask = r_h_mask;
	n_h_wdata = r_h_wdata;
	n_h_rdata = r_h_rdata;
	n_h_done = 1'b0;
	t_post_d = 8'd0;
	t_post_s0 = 8'd0;
	t_post_s1 = 8'd0;
	t_start = 1'b0;
	t_halt = 1'b0;
	t_soft_reset = 1'b0;
	t_insn_done = 1'b0;
	t_src = 8'd0;
	t_res = 8'd0;
	t_sum = 9'd0;
	t_taken = 1'b0;
	t_pm = 1'b0;
	t_dm = 1'b0;
	t_target = 32'd0;
	t_word = 32'd0;
	t_stops = 1'b0;
	t_nf0 = 8'd0;

	// -------------------------------------------------------------
	//  The SCRIPTS processor (sym810_t::step and the exec_* functions)
	// -------------------------------------------------------------
	case(r_xs)
	  X_F0:
	    begin
	       if(w_mc_done)
		 begin
		    t_word = w_mc_word;
		    n_w0 = t_word;
		    n_xs = X_F1;
		    if(w_mc_err)
		      begin
			 t_post_d = DS_BF;
		      end
		 end
	    end
	  X_F1:
	    begin
	       if(w_mc_done)
		 begin
		    t_word = w_mc_word;
		    n_w1 = t_word;
		    if(w_mc_err)
		      begin
			 t_post_d = DS_BF;
		      end
		    else if(r_w0[31:29] == 3'd6)
		      begin
			 n_xs = X_F2;
		      end
		    else
		      begin
			 /* DBC<23:0> and DCMD, DSPS; DSP points past the instruction */
			 {n_reg[DCMD], n_reg[DBC+2], n_reg[DBC+1], n_reg[DBC]} = r_w0;
			 {n_reg[DSPS+3], n_reg[DSPS+2], n_reg[DSPS+1], n_reg[DSPS]} = t_word;
			 {n_reg[DSP+3], n_reg[DSP+2], n_reg[DSP+1], n_reg[DSP]} = w_dsp + 32'd8;
			 n_insn_dsp = w_dsp;
			 n_xs = X_EXEC;
		      end
		 end
	    end
	  X_F2:
	    begin
	       if(w_mc_done)
		 begin
		    t_word = w_mc_word;
		    if(w_mc_err)
		      begin
			 t_post_d = DS_BF;
		      end
		    else
		      begin
			 {n_reg[DCMD], n_reg[DBC+2], n_reg[DBC+1], n_reg[DBC]} = r_w0;
			 {n_reg[DSPS+3], n_reg[DSPS+2], n_reg[DSPS+1], n_reg[DSPS]} = r_w1;
			 {n_reg[DSP+3], n_reg[DSP+2], n_reg[DSP+1], n_reg[DSP]} = w_dsp + 32'd12;
			 n_mm_dst = t_word;
			 n_insn_dsp = w_dsp;
			 n_xs = X_EXEC;
		      end
		 end
	    end
	  X_EXEC:
	    begin
	       case(w_dcmd[7:6])
		 2'b00:
		   begin
		      /* Block Move (exec_block_move): initiator MOVE, and CHMOV
		       * (opcode bit 27 clear) as MOVE on this narrow chip */
		      if(w_tgt_mode)
			begin
			   t_post_d = DS_IID;
			end
		      else if(w_dcmd[4])
			begin
			   n_xs = X_BM_TI0;
			end
		      else if(w_dcmd[5])
			begin
			   n_xs = X_BM_IND;
			end
		      else
			begin
			   {n_reg[DNAD+3], n_reg[DNAD+2], n_reg[DNAD+1], n_reg[DNAD]} = w_dsps;
			   n_reg[DFIFO] = {1'b0, w_dbc[6:0]};
			   n_xs = X_BM_WAIT;
			   if(w_dbc == 24'd0)
			     begin
				t_post_d = DS_IID;
			     end
			end
		   end
		 2'b01:
		   begin
		      if(w_opc >= 3'd5)
			begin
			   /* Read/Write (exec_rw) */
			   if(!w_h_byte)
			     begin
				t_src = (w_opc == 3'd5) ? r_reg[SFBR] : t_rd8;
				t_sum = 9'd0;
				case(w_oper)
				  3'd0:
				    begin
				       t_res = (w_opc == 3'd7) ? w_rw_d8 : t_src;
				    end
				  3'd1:
				    begin
				       t_res = {t_src[6:0], r_carry};
				       n_carry = t_src[7];
				    end
				  3'd2:
				    begin
				       t_res = t_src | w_rw_d8;
				    end
				  3'd3:
				    begin
				       t_res = t_src ^ w_rw_d8;
				    end
				  3'd4:
				    begin
				       t_res = t_src & w_rw_d8;
				    end
				  3'd5:
				    begin
				       t_res = {r_carry, t_src[7:1]};
				       n_carry = t_src[0];
				    end
				  3'd6:
				    begin
				       t_sum = {1'b0, t_src} + {1'b0, w_rw_d8};
				       t_res = t_sum[7:0];
				       n_carry = t_sum[8];
				    end
				  default:
				    begin
				       t_sum = {1'b0, t_src} + {1'b0, w_rw_d8} + {8'd0, r_carry};
				       t_res = t_sum[7:0];
				       n_carry = t_sum[8];
				    end
				endcase // case (w_oper)
				n_rw_res = t_res;
				n_xs = X_RW_WR;
			     end
			end
		      else
			begin
			   /* I/O (exec_io) */
			   if(w_dcmd[0] && (w_tgt_mode || (w_opc != 3'd0)))
			     begin
				t_post_d = DS_IID;
			     end
			   else
			     begin
				t_target = w_dcmd[2] ? (w_dsp + sext24(w_dsps[23:0])) : w_dsps;
				case(w_opc)
				  3'd0:
				    begin
				       /* SELECT: arbitration waits for bus free */
				       if(!r_connected && !r_sel_pending)
					 begin
					    if(w_dcmd[1])
					      begin
						 n_xs = X_SEL_TI;
					      end
					    else
					      begin
						 /* no target answers: SEL stays asserted until the
						  * time-out plus the 200us selection abort time */
						 n_reg[SDID] = {5'd0, w_dbc[18:16]};
						 n_atn = !w_tgt_mode && w_dcmd[0];
						 n_won_arb = 1'b1;
						 n_sel_pending = 1'b1;
						 n_sel_armed = (r_reg[STIME0][3:0] != 4'd0);
						 n_sel_deadline = r_ns + timer_ns(r_reg[STIME0][3:0]) + 48'd200000;
						 n_xs = X_DONE;
					      end
					 end
				    end
				  3'd1:
				    begin
				       /* DISCONNECT (target) / WAIT DISCONNECT: never connected */
				       n_xs = X_DONE;
				    end
				  3'd2:
				    begin
				       /* WAIT RESELECT / WAIT SELECT: nothing ever (re)selects us;
					* SIGP takes the alternate address */
				       if(r_istat[5])
					 begin
					    {n_reg[DSP+3], n_reg[DSP+2], n_reg[DSP+1], n_reg[DSP]} = t_target;
					    n_xs = X_DONE;
					 end
				    end
				  3'd3:
				    begin
				       /* SET: ACK<6> (connected only), ATN<3>, target mode<9>, carry<10> */
				       if(w_dbc[3] && !w_tgt_mode)
					 begin
					    n_atn = 1'b1;
					 end
				       if(w_dbc[9])
					 begin
					    n_reg[SCNTL0] = r_reg[SCNTL0] | 8'h01;
					 end
				       if(w_dbc[10])
					 begin
					    n_carry = 1'b1;
					 end
				       n_xs = X_DONE;
				    end
				  3'd4:
				    begin
				       /* CLEAR */
				       if(w_dbc[3])
					 begin
					    n_atn = 1'b0;
					 end
				       if(w_dbc[9])
					 begin
					    n_reg[SCNTL0] = r_reg[SCNTL0] & ~8'h01;
					 end
				       if(w_dbc[10])
					 begin
					    n_carry = 1'b0;
					 end
				       n_xs = X_DONE;
				    end
				  default:
				    begin
				       t_post_d = DS_IID;
				    end
				endcase // case (w_opc)
			     end
			end
		   end
		 2'b10:
		   begin
		      /* Transfer Control (exec_transfer) */
		      if((w_opc > 3'd3) || (w_dbc[21] && (w_dbc[18] || w_dbc[17])))
			begin
			   t_post_d = DS_IID;
			end
		      else if(w_dbc[16] && !w_dbc[21] && (r_sel_pending || !r_connected))
			begin
			   /* wait for a valid phase: no REQ ever comes */
			end
		      else
			begin
			   t_pm = w_tgt_mode ? r_atn : (r_phase_latch == w_dcmd[2:0]);
			   t_dm = ((r_reg[SFBR] ^ w_dbc[7:0]) & ~w_dbc[15:8]) == 8'd0;
			   if(w_dbc[21])
			     begin
				t_taken = (r_carry == w_dbc[19]);
			     end
			   else if(w_dbc[17] && w_dbc[18])
			     begin
				t_taken = w_dbc[19] ? (t_pm && t_dm) : (!t_pm && !t_dm);
			     end
			   else if(w_dbc[17])
			     begin
				t_taken = (t_pm == w_dbc[19]);
			     end
			   else if(w_dbc[18])
			     begin
				t_taken = (t_dm == w_dbc[19]);
			     end
			   else
			     begin
				t_taken = w_dbc[19];
			     end
			   t_target = w_dsps;
			   if(w_dbc[23])
			     begin
				t_target = w_dsp + sext24(w_dsps[23:0]);
				n_adder = t_target;
			     end
			   n_xs = X_DONE;
			   if(t_taken)
			     begin
				case(w_opc)
				  3'd0:
				    begin
				       {n_reg[DSP+3], n_reg[DSP+2], n_reg[DSP+1], n_reg[DSP]} = t_target;
				    end
				  3'd1:
				    begin
				       /* CALL: the return address to TEMP (one level, not a stack) */
				       {n_reg[TEMP+3], n_reg[TEMP+2], n_reg[TEMP+1], n_reg[TEMP]} = w_dsp;
				       {n_reg[DSP+3], n_reg[DSP+2], n_reg[DSP+1], n_reg[DSP]} = t_target;
				    end
				  3'd2:
				    begin
				       {n_reg[DSP+3], n_reg[DSP+2], n_reg[DSP+1], n_reg[DSP]} = w_temp;
				    end
				  default:
				    begin
				       /* INT: DSPS holds the vector; INTFLY sets ISTAT INTF and runs on */
				       if(w_dbc[20])
					 begin
					    n_istat = n_istat | IS_INTF;
					 end
				       else
					 begin
					    t_post_d = DS_SIR;
					 end
				    end
				endcase // case (w_opc)
			     end
			end
		   end
		 default:
		   begin
		      /* Memory Move (exec_memory_move): bits 29-24 zero (Load/Store are
		       * 53C810A), source and destination share A<1:0> */
		      if((w_dcmd[5:0] != 6'd0) || (w_dsps[1:0] != r_mm_dst[1:0]))
			begin
			   t_post_d = DS_IID;
			end
		      else
			begin
			   n_mm_src = w_dsps;
			   n_mm_cur = r_mm_dst;
			   n_mm_n = w_dbc;
			   n_rb = 2'd0;
			   n_xs = (w_dbc == 24'd0) ? X_DONE : X_MM_RD;
			   if(w_dbc == 24'd0)
			     begin
				{n_reg[DNAD+3], n_reg[DNAD+2], n_reg[DNAD+1], n_reg[DNAD]} = r_mm_dst;
			     end
			end
		   end
	       endcase // case (w_dcmd[7:6])
	    end
	  X_RW_WR:
	    begin
	       if((w_opc == 3'd6) || (w_rw_a == SFBR))
		 begin
		    n_reg[SFBR] = r_rw_res;
		    n_xs = X_DONE;
		 end
	       else if(!w_h_byte)
		 begin
		    /* the write itself is the byte port's (below) */
		    n_xs = X_DONE;
		 end
	    end
	  X_BM_TI0:
	    begin
	       n_adder = t_mc_pci;
	       if(w_mc_done)
		 begin
		    t_word = w_mc_word;
		    n_w0 = {8'd0, t_word[23:0]};
		    n_xs = X_BM_TI1;
		    if(w_mc_err)
		      begin
			 t_post_d = DS_BF;
		      end
		 end
	    end
	  X_BM_TI1:
	    begin
	       if(w_mc_done)
		 begin
		    t_word = w_mc_word;
		    if(w_mc_err)
		      begin
			 t_post_d = DS_BF;
		      end
		    else
		      begin
			 {n_reg[DBC+2], n_reg[DBC+1], n_reg[DBC]} = r_w0[23:0];
			 {n_reg[DNAD+3], n_reg[DNAD+2], n_reg[DNAD+1], n_reg[DNAD]} = t_word;
			 n_reg[DFIFO] = {1'b0, r_w0[6:0]};
			 n_xs = X_BM_WAIT;
			 if(r_w0[23:0] == 24'd0)
			   begin
			      t_post_d = DS_IID;
			   end
		      end
		 end
	    end
	  X_BM_IND:
	    begin
	       if(w_mc_done)
		 begin
		    t_word = w_mc_word;
		    if(w_mc_err)
		      begin
			 t_post_d = DS_BF;
		      end
		    else
		      begin
			 {n_reg[DNAD+3], n_reg[DNAD+2], n_reg[DNAD+1], n_reg[DNAD]} = t_word;
			 n_reg[DFIFO] = {1'b0, w_dbc[6:0]};
			 n_xs = X_BM_WAIT;
			 if(w_dbc == 24'd0)
			   begin
			      t_post_d = DS_IID;
			   end
		      end
		 end
	    end
	  X_BM_WAIT:
	    begin
	       /* waits for REQ: with no target, until ABRT */
	    end
	  X_SEL_TI:
	    begin
	       n_adder = t_mc_pci;
	       if(w_mc_done)
		 begin
		    t_word = w_mc_word;
		    if(w_mc_err)
		      begin
			 t_post_d = DS_BF;
		      end
		    else
		      begin
			 n_reg[SCNTL3] = t_word[31:24] & 8'h77;
			 n_reg[SXFER] = t_word[15:8];
			 n_reg[SDID] = {5'd0, t_word[18:16]};
			 n_atn = !w_tgt_mode && w_dcmd[0];
			 n_won_arb = 1'b1;
			 n_sel_pending = 1'b1;
			 n_sel_armed = (r_reg[STIME0][3:0] != 4'd0);
			 n_sel_deadline = r_ns + timer_ns(r_reg[STIME0][3:0]) + 48'd200000;
			 n_xs = X_DONE;
		      end
		 end
	    end
	  X_MM_RD:
	    begin
	       /* the source word: register bytes one a cycle, or a memory beat */
	       if(w_mm_src_self)
		 begin
		    if(!w_mm_bmask[w_mm_rb])
		      begin
			 n_rb = 2'd0;
			 n_xs = X_MM_WR;
		      end
		    else if(!w_h_byte)
		      begin
			 n_mm_word = (w_mm_rb == 2'd0) ? {r_mm_word[31:8], t_rd8} :
				     (w_mm_rb == 2'd1) ? {r_mm_word[31:16], t_rd8, r_mm_word[7:0]} :
				     (w_mm_rb == 2'd2) ? {r_mm_word[31:24], t_rd8, r_mm_word[15:0]} :
				     {t_rd8, r_mm_word[23:0]};
			 n_rb = w_mm_rb + 2'd1;
			 if(w_mm_rb == 2'd3)
			   begin
			      n_rb = 2'd0;
			      n_xs = X_MM_WR;
			   end
		      end
		 end
	       else
		 begin
		    if(r_reg[DMODE][5])
		      begin
			 /* I/O space that is not our BAR: master abort */
			 t_post_d = DS_BF;
		      end
		    else if(w_mc_done)
		      begin
			 n_mm_word = w_mc_word;
			 n_rb = 2'd0;
			 n_xs = X_MM_WR;
			 if(w_mc_err)
			   begin
			      t_post_d = DS_BF;
			   end
		      end
		 end
	    end
	  X_MM_WR:
	    begin
	       if(w_mm_dst_self)
		 begin
		    if(!w_mm_bmask[w_mm_rb] || ((w_mm_rb == 2'd3) && !w_h_byte))
		      begin
			 n_rb = 2'd0;
			 n_mm_src = {r_mm_src[31:2], 2'd0} + 32'd4;
			 n_mm_cur = {r_mm_cur[31:2], 2'd0} + 32'd4;
			 n_mm_n = r_mm_n - {21'd0, w_mm_cnt};
			 n_xs = (r_mm_n == {21'd0, w_mm_cnt}) ? X_DONE : X_MM_RD;
			 if(r_mm_n == {21'd0, w_mm_cnt})
			   begin
			      {n_reg[DNAD+3], n_reg[DNAD+2], n_reg[DNAD+1], n_reg[DNAD]} =
				{r_mm_cur[31:2], 2'd0} + {29'd0, w_mm_hi};
			   end
		      end
		    else if(!w_h_byte)
		      begin
			 /* the write itself is the byte port's (below) */
			 n_rb = w_mm_rb + 2'd1;
		      end
		 end
	       else
		 begin
		    if(r_reg[DMODE][4])
		      begin
			 t_post_d = DS_BF;
		      end
		    else if(w_mc_done)
		      begin
			 if(w_mc_err)
			   begin
			      t_post_d = DS_BF;
			   end
			 else
			   begin
			      n_mm_src = {r_mm_src[31:2], 2'd0} + 32'd4;
			      n_mm_cur = {r_mm_cur[31:2], 2'd0} + 32'd4;
			      n_mm_n = r_mm_n - {21'd0, w_mm_cnt};
			      n_xs = (r_mm_n == {21'd0, w_mm_cnt}) ? X_DONE : X_MM_RD;
			      if(r_mm_n == {21'd0, w_mm_cnt})
				begin
				   {n_reg[DNAD+3], n_reg[DNAD+2], n_reg[DNAD+1], n_reg[DNAD]} =
				     {r_mm_cur[31:2], 2'd0} + {29'd0, w_mm_hi};
				end
			   end
		      end
		 end
	    end
	  X_DONE:
	    begin
	       /* single step: stop after each instruction */
	       t_insn_done = 1'b1;
	       n_xs = X_F0;
	       if(r_reg[DCNTL][4])
		 begin
		    t_post_d = DS_SSI;
		 end
	    end
	  default:
	    begin
	    end
	endcase // case (r_xs)

	// -------------------------------------------------------------
	//  The byte port's side effects (sym810_t::read8 / write8)
	// -------------------------------------------------------------
	if(t_bp_rd)
	  begin
	     case(t_bp_off)
	       DSTAT:
		 begin
		    n_dstat = 8'd0;
		    n_istat = n_istat & ~IS_DIP;
		 end
	       CTEST2:
		 begin
		    n_istat = n_istat & ~IS_SIGP;
		 end
	       SIST0:
		 begin
		    n_sist0 = 8'd0;
		    if(r_sist1 == 8'd0)
		      begin
			 n_istat = n_istat & ~IS_SIP;
		      end
		 end
	       SIST1:
		 begin
		    n_sist1 = 8'd0;
		    if(r_sist0 == 8'd0)
		      begin
			 n_istat = n_istat & ~IS_SIP;
		      end
		 end
	       default:
		 begin
		 end
	     endcase // case (t_bp_off)
	  end
	if(t_bp_wr)
	  begin
	     case(t_bp_off)
	       SCNTL0:
		 begin
		    /* START (low-level arbitration) is not modelled */
		    n_reg[SCNTL0] = t_bp_wdata & ~8'h20;
		 end
	       SCNTL1:
		 begin
		    /* RST drives SRST/ until cleared (edge-triggered); CON is status, SST self-clears */
		    if(t_bp_wdata[3] && !r_bus_rst)
		      begin
			 n_bus_rst = 1'b1;
			 n_connected = 1'b0;
			 n_ack_held = 1'b0;
			 n_atn = 1'b0;
			 n_sel_pending = 1'b0;
			 t_post_s0 = t_post_s0 | S0_RST;
		      end
		    else if(!t_bp_wdata[3])
		      begin
			 n_bus_rst = 1'b0;
		      end
		    n_reg[SCNTL1] = t_bp_wdata & ~8'h11;
		 end
	       SCNTL2: n_reg[SCNTL2] = t_bp_wdata & 8'h80;
	       SCNTL3: n_reg[SCNTL3] = t_bp_wdata & 8'h77;
	       SCID: n_reg[SCID] = t_bp_wdata & 8'h67;
	       SDID: n_reg[SDID] = t_bp_wdata & 8'h07;
	       GPREG: n_reg[GPREG] = t_bp_wdata & 8'h03;
	       SOCL:
		 begin
		    n_reg[SOCL] = t_bp_wdata;
		    n_atn = t_bp_wdata[3];
		 end
	       SFBR, SSID, SBCL, DSTAT, SSTAT0, SSTAT1, SSTAT2, CTEST1, CTEST2, CTEST6,
	       ADDER, ADDER + 7'd1, ADDER + 7'd2, ADDER + 7'd3, SIST0, SIST1, STEST0, SIDL, SBDL:
		 begin
		    /* read only (SFBR: not by the CPU or a Memory Move, 5-12) */
		 end
	       ISTAT:
		 begin
		    if(t_bp_wdata[6])
		      begin
			 t_soft_reset = 1'b1;
		      end
		    else
		      begin
			 n_istat = n_istat & ~IS_SRST;
			 if(t_bp_wdata[7] && !r_istat[7])
			   begin
			      n_sel_pending = 1'b0;
			      t_post_d = t_post_d | DS_ABRT;
			   end
			 n_istat = (n_istat & ~(IS_ABRT | IS_SIGP | IS_SEM)) |
				   (t_bp_wdata & (IS_ABRT | IS_SIGP | IS_SEM));
			 if(t_bp_wdata[2])
			   begin
			      n_istat = n_istat & ~IS_INTF;
			   end
		      end
		 end
	       CTEST3: n_reg[CTEST3] = t_bp_wdata & 8'h0a;
	       DFIFO: n_reg[DFIFO] = t_bp_wdata & 8'h7f;
	       CTEST5: n_reg[CTEST5] = t_bp_wdata & 8'h18;
	       DSP + 7'd3:
		 begin
		    /* the upper byte starts SCRIPTS unless manual start mode (5-27) */
		    n_reg[DSP+3] = t_bp_wdata;
		    if(!r_reg[DMODE][0])
		      begin
			 t_start = 1'b1;
		      end
		 end
	       DMODE: n_reg[DMODE] = t_bp_wdata & 8'hf9;
	       DIEN: n_reg[DIEN] = t_bp_wdata & 8'h7d;
	       DCNTL:
		 begin
		    /* STD starts (manual start / single step) */
		    n_reg[DCNTL] = t_bp_wdata & 8'h19;
		    if(t_bp_wdata[2])
		      begin
			 t_start = 1'b1;
		      end
		 end
	       SIEN1: n_reg[SIEN1] = t_bp_wdata & 8'h07;
	       SLPAR: n_reg[SLPAR] = 8'h00;
	       MACNTL: n_reg[MACNTL] = t_bp_wdata & 8'h0f;
	       GPCNTL: n_reg[GPCNTL] = t_bp_wdata & 8'hc3;
	       STIME1:
		 begin
		    /* the general purpose timer runs from the write of a non-zero period */
		    n_reg[STIME1] = t_bp_wdata & 8'h0f;
		    n_gen_armed = (t_bp_wdata[3:0] != 4'd0);
		    n_gen_deadline = r_ns + timer_ns(t_bp_wdata[3:0]);
		 end
	       STEST1: n_reg[STEST1] = t_bp_wdata & 8'h80;
	       STEST2: n_reg[STEST2] = t_bp_wdata & 8'h9b;
	       STEST3: n_reg[STEST3] = t_bp_wdata & 8'hf5;
	       7'h15, 7'h16, 7'h17, 7'h45, 7'h4b, 7'h51, 7'h52, 7'h53, 7'h55, 7'h56, 7'h57,
	       7'h59, 7'h5a, 7'h5b:
		 begin
		    /* reserved */
		 end
	       default:
		 begin
		    if(t_bp_off < 7'h60)
		      begin
			 n_reg[t_bp_off] = t_bp_wdata;
		      end
		 end
	     endcase // case (t_bp_off)
	  end

	// -------------------------------------------------------------
	//  The host beat: one enabled byte a cycle, ascending
	// -------------------------------------------------------------
	if(host_valid && !r_h_busy)
	  begin
	     n_h_busy = 1'b1;
	     n_h_st = host_st;
	     n_h_line = host_line;
	     n_h_mask = host_mask;
	     n_h_wdata = host_wdata;
	     n_h_rdata = 128'd0;
	  end
	else if(r_h_busy)
	  begin
	     if(w_h_byte)
	       begin
		  n_h_mask = r_h_mask & ~(16'd1 << w_h_idx);
		  for(integer i = 0; i < 16; i = i + 1)
		    begin
		       if(!r_h_st && (w_h_idx == i[3:0]))
			 begin
			    n_h_rdata[i*8 +: 8] = t_rd8;
			 end
		    end
	       end
	     else
	       begin
		  n_h_busy = 1'b0;
		  n_h_done = 1'b1;
	       end
	  end

	// -------------------------------------------------------------
	//  Timers (sym810_t::tick), in guest time
	// -------------------------------------------------------------
	if(r_sel_pending && r_sel_armed && (r_ns >= r_sel_deadline))
	  begin
	     /* STO; SIST0 UDC is also set by a selection time-out (5-34) */
	     n_sel_pending = 1'b0;
	     n_atn = 1'b0;
	     t_post_s0 = t_post_s0 | S0_UDC;
	     t_post_s1 = t_post_s1 | S1_STO;
	  end
	if(r_gen_armed && (r_ns >= r_gen_deadline))
	  begin
	     n_gen_armed = 1'b0;
	     t_post_s1 = t_post_s1 | S1_GEN;
	  end

	// -------------------------------------------------------------
	//  Interrupts: unstack (once the first level is clear), then this
	//  cycle's posts (post_dma, post_scsi), then IRQ/
	// -------------------------------------------------------------
	if((n_istat & (IS_SIP | IS_DIP)) == 8'd0)
	  begin
	     if(n_dstat_stk != 8'd0)
	       begin
		  n_dstat = n_dstat | n_dstat_stk;
		  n_dstat_stk = 8'd0;
		  n_istat = n_istat | IS_DIP;
	       end
	     if((n_sist0_stk != 8'd0) || (n_sist1_stk != 8'd0))
	       begin
		  n_sist0 = n_sist0 | n_sist0_stk;
		  n_sist1 = n_sist1 | n_sist1_stk;
		  n_sist0_stk = 8'd0;
		  n_sist1_stk = 8'd0;
		  n_istat = n_istat | IS_SIP;
	       end
	  end
	if(t_post_d != 8'd0)
	  begin
	     /* every DMA interrupt is fatal and sets DIP even when masked */
	     if((n_istat & (IS_SIP | IS_DIP)) != 8'd0)
	       begin
		  n_dstat_stk = n_dstat_stk | t_post_d;
	       end
	     else
	       begin
		  n_dstat = n_dstat | t_post_d;
		  n_istat = n_istat | IS_DIP;
	       end
	     t_halt = 1'b1;
	  end
	if((t_post_s0 != 8'd0) || (t_post_s1 != 8'd0))
	  begin
	     /* initiator mode: CMP, SEL, RSL (and MA in target mode) are non-fatal,
	      * as are GEN and HTH; a masked non-fatal one only sets its SIST bit */
	     t_nf0 = S0_CMP | S0_SEL | S0_RSL | (w_tgt_mode ? S0_MA : 8'h00);
	     t_stops = ((t_post_s0 & ~t_nf0) != 8'd0) || ((t_post_s1 & S1_STO) != 8'd0) ||
		       ((t_post_s0 & r_reg[SIEN0]) != 8'd0) || ((t_post_s1 & r_reg[SIEN1]) != 8'd0);
	     if(!t_stops)
	       begin
		  n_sist0 = n_sist0 | t_post_s0;
		  n_sist1 = n_sist1 | t_post_s1;
	       end
	     else
	       begin
		  if((n_istat & (IS_SIP | IS_DIP)) != 8'd0)
		    begin
		       n_sist0_stk = n_sist0_stk | t_post_s0;
		       n_sist1_stk = n_sist1_stk | t_post_s1;
		    end
		  else
		    begin
		       n_sist0 = n_sist0 | t_post_s0;
		       n_sist1 = n_sist1 | t_post_s1;
		       n_istat = n_istat | IS_SIP;
		    end
		  t_halt = 1'b1;
	       end
	  end

	/* start(): not in reset or low-level mode; halt() wins over a start in the
	 * same cycle only when it comes from the instruction that was running */
	if(t_halt)
	  begin
	     n_xs = X_IDLE;
	  end
	if(t_start && !n_istat[6] && !n_reg[STEST2][0])
	  begin
	     n_xs = X_F0;
	  end

	/* ISTAT SRST: everything to its power-up value but SRST itself */
	if(t_soft_reset)
	  begin
	     for(integer i = 0; i < NREG; i = i + 1)
	       begin
		  n_reg[i] = 8'd0;
	       end
	     n_reg[SCNTL0] = 8'hc0;
	     n_reg[GPCNTL] = 8'h03;
	     n_istat = IS_SRST;
	     n_dstat = 8'd0;
	     n_sist0 = 8'd0;
	     n_sist1 = 8'd0;
	     n_dstat_stk = 8'd0;
	     n_sist0_stk = 8'd0;
	     n_sist1_stk = 8'd0;
	     n_carry = 1'b0;
	     n_adder = 32'd0;
	     n_sidl = 8'd0;
	     n_ddir = 1'b0;
	     n_xs = X_IDLE;
	     n_mm_dst = 32'd0;
	     n_connected = 1'b0;
	     n_atn = 1'b0;
	     n_ack_held = 1'b0;
	     n_ldsc = 1'b0;
	     n_won_arb = 1'b0;
	     n_bus_rst = 1'b0;
	     n_phase_latch = 3'd0;
	     n_sel_pending = 1'b0;
	     n_sel_armed = 1'b0;
	     n_gen_armed = 1'b0;
	  end

	/* IRQ/ follows the enabled first-level conditions; INTF is not maskable */
	n_irq = ((n_istat[0] && ((n_dstat & n_reg[DIEN]) != 8'd0)) ||
		 (n_istat[1] && (((n_sist0 & n_reg[SIEN0]) != 8'd0) || ((n_sist1 & n_reg[SIEN1]) != 8'd0))) ||
		 n_istat[2]);
     end // always_comb

   assign irq = r_irq;
   assign host_done = r_h_done;
   assign host_rdata = r_h_rdata;
   /* SCRIPTS events (sym810_t::insns): an instruction finished (X_DONE), and
    * any halt of running SCRIPTS (an interrupt, a faulting fetch, the single
    * step after X_DONE); each pulse is in the first cycle its effects are
    * visible in the registers */
   logic r_halt_insn;
   always_ff @(posedge clk)
     begin
	r_halt_insn <= reset ? 1'b0 : (t_halt & (r_xs != X_IDLE));
     end // always_ff
   assign dbg_insn_done = t_insn_done | r_halt_insn;
   assign dbg_insn_dsp = r_insn_dsp;
   assign dbg_carry = r_carry;
   always_comb
     begin
	for(integer i = 0; i < NREG; i = i + 1)
	  begin
	     dbg_regs[i*8 +: 8] = r_reg[i];
	  end
     end // always_comb

   always_ff @(posedge clk)
     begin
	for(integer i = 0; i < NREG; i = i + 1)
	  begin
	     r_reg[i] <= reset ? ((i == {25'd0, SCNTL0}) ? 8'hc0 : (i == {25'd0, GPCNTL}) ? 8'h03 : 8'h00) : n_reg[i];
	  end
     end // always_ff

   always_ff @(posedge clk)
     begin
	if(reset)
	  begin
	     r_istat <= 8'd0;
	     r_dstat <= 8'd0;
	     r_sist0 <= 8'd0;
	     r_sist1 <= 8'd0;
	     r_dstat_stk <= 8'd0;
	     r_sist0_stk <= 8'd0;
	     r_sist1_stk <= 8'd0;
	     r_irq <= 1'b0;
	     r_carry <= 1'b0;
	     r_ddir <= 1'b0;
	     r_adder <= 32'd0;
	     r_sidl <= 8'd0;
	     r_xs <= X_IDLE;
	     r_w0 <= 32'd0;
	     r_w1 <= 32'd0;
	     r_mm_dst <= 32'd0;
	     r_mm_src <= 32'd0;
	     r_mm_cur <= 32'd0;
	     r_mm_n <= 24'd0;
	     r_mm_word <= 32'd0;
	     r_rb <= 2'd0;
	     r_rw_res <= 8'd0;
	     r_insn_dsp <= 32'd0;
	     r_atn <= 1'b0;
	     r_ack_held <= 1'b0;
	     r_ldsc <= 1'b0;
	     r_won_arb <= 1'b0;
	     r_bus_rst <= 1'b0;
	     r_phase_latch <= 3'd0;
	     r_connected <= 1'b0;
	     r_sel_pending <= 1'b0;
	     r_sel_armed <= 1'b0;
	     r_sel_deadline <= 48'd0;
	     r_gen_armed <= 1'b0;
	     r_gen_deadline <= 48'd0;
	     r_ns <= 48'd0;
	     r_h_busy <= 1'b0;
	     r_h_st <= 1'b0;
	     r_h_line <= 4'd0;
	     r_h_mask <= 16'd0;
	     r_h_wdata <= 128'd0;
	     r_h_rdata <= 128'd0;
	     r_h_done <= 1'b0;
	     r_ms <= M_IDLE;
	     r_mc_pci <= 32'd0;
	     r_mc_wr <= 1'b0;
	     r_mc_pa <= 32'd0;
	     r_mc_data <= 128'd0;
	     r_mc_mask <= 16'd0;
	  end
	else
	  begin
	     r_istat <= n_istat;
	     r_dstat <= n_dstat;
	     r_sist0 <= n_sist0;
	     r_sist1 <= n_sist1;
	     r_dstat_stk <= n_dstat_stk;
	     r_sist0_stk <= n_sist0_stk;
	     r_sist1_stk <= n_sist1_stk;
	     r_irq <= n_irq;
	     r_carry <= n_carry;
	     r_ddir <= n_ddir;
	     r_adder <= n_adder;
	     r_sidl <= n_sidl;
	     r_xs <= n_xs;
	     r_w0 <= n_w0;
	     r_w1 <= n_w1;
	     r_mm_dst <= n_mm_dst;
	     r_mm_src <= n_mm_src;
	     r_mm_cur <= n_mm_cur;
	     r_mm_n <= n_mm_n;
	     r_mm_word <= n_mm_word;
	     r_rb <= n_rb;
	     r_rw_res <= n_rw_res;
	     r_insn_dsp <= n_insn_dsp;
	     r_atn <= n_atn;
	     r_ack_held <= n_ack_held;
	     r_ldsc <= n_ldsc;
	     r_won_arb <= n_won_arb;
	     r_bus_rst <= n_bus_rst;
	     r_phase_latch <= n_phase_latch;
	     r_connected <= n_connected;
	     r_sel_pending <= n_sel_pending;
	     r_sel_armed <= n_sel_armed;
	     r_sel_deadline <= n_sel_deadline;
	     r_gen_armed <= n_gen_armed;
	     r_gen_deadline <= n_gen_deadline;
	     r_ns <= r_ns + {40'd0, ns_per_cycle};
	     r_h_busy <= n_h_busy;
	     r_h_st <= n_h_st;
	     r_h_line <= n_h_line;
	     r_h_mask <= n_h_mask;
	     r_h_wdata <= n_h_wdata;
	     r_h_rdata <= n_h_rdata;
	     r_h_done <= n_h_done;
	     r_ms <= n_ms;
	     r_mc_pci <= n_mc_pci;
	     r_mc_wr <= n_mc_wr;
	     r_mc_pa <= n_mc_pa;
	     r_mc_data <= n_mc_data;
	     r_mc_mask <= n_mc_mask;
	  end
     end // always_ff

endmodule // sym810
