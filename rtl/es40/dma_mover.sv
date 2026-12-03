`include "machine.vh"
// -----------------------------------------------------------------------------
// dma_mover.sv -- one DMA channel between guest DRAM and the staging region.
//
// The 53C810's data mover (docs/es40/scsi-53c810.md, step 3): a block move copies
// LEN bytes between guest memory at any byte address and the ARM's staging buffer
// (16-byte aligned).  Every access is a 16-byte beat (opcode 4 load, 7 masked
// store) on one port, which goes through dma_snoop_shim: guest beats are snooped
// out of the core's caches (PRE, and POST for stores), staging beats are not.
// One access outstanding: the request is held until rsp_valid.
//
//   to_guest = 0 (guest -> staging, a DATA OUT / WRITE): staging chunk k gets
//     transfer bytes 16k..16k+15, which sit at guest byte offset off = gpa & 15 of
//     guest lines L and L+1.  Line L+1, once read, is line L of the next chunk.
//   to_guest = 1 (staging -> guest, a DATA IN / READ): guest line i gets transfer
//     bytes 16i-off..16i+15-off, the top of staging chunk i-1 (kept) and the
//     bottom of chunk i; the first and last guest lines are partial (byte mask).
// Both cases select 16 bytes out of a 32-byte pair {r_hi, r_lo} at a byte shift:
// off going to staging, 16-off going to the guest.
//
// cmd_valid is taken only when !busy; done pulses once the last access (and its
// POST snoop) has completed, so a device can raise its interrupt on it.
// -----------------------------------------------------------------------------
module dma_mover
  (
   input logic 			clk,
   input logic 			reset,
   // ---- command ----
   input logic 			cmd_valid,
   input logic 			cmd_to_guest,
   input logic [`PA_WIDTH-1:0] 	cmd_gpa,      // guest byte address
   input logic [`PA_WIDTH-1:0] 	cmd_spa,      // staging address, 16-byte aligned
   input logic [23:0] 		cmd_len,      // bytes, > 0
   output logic 		busy,
   output logic 		done,
   // ---- memory (dma_snoop_shim upstream) ----
   output logic 		req_valid,
   output logic [`PA_WIDTH-1:0] req_addr,
   output logic [4:0] 		req_opcode,
   output logic [127:0] 	req_store_data,
   output logic [15:0] 		req_mask,
   input logic 			rsp_valid,
   input logic [127:0] 		rsp_load_data
   );

   typedef enum logic [2:0] {
      S_IDLE = 3'd0,
      S_RD_A = 3'd1,   // to staging: read guest line L into r_lo
      S_RD_B = 3'd2,   // to staging: read guest line L+1 into r_hi
      S_WR_S = 3'd3,   // to staging: write staging chunk k
      S_RD_S = 3'd4,   // to guest: read staging chunk i into r_hi
      S_WR_G = 3'd5,   // to guest: write guest line i
      S_DONE = 3'd6,
      S_NEXT = 3'd7    // to staging: line L+1 carried into r_lo; does the next chunk need L+1?
   } state_t;

   state_t r_state, n_state;
   logic   r_to_guest, n_to_guest;
   logic [3:0] r_off, n_off;                    // gpa & 15
   logic [23:0] r_len, n_len;
   logic [19:0] r_k, n_k;                       // chunk (to staging) / guest line (to guest)
   logic [`PA_WIDTH-1:4] r_gline, n_gline;      // guest line of the current beat
   logic [`PA_WIDTH-1:4] r_sline, n_sline;      // staging line of the current beat
   logic [127:0] r_lo, n_lo;
   logic [127:0] r_hi, n_hi;

   /* bytes of the transfer left from chunk k (to staging) / guest-relative end (to guest) */
   wire [24:0] w_k16 = {1'b0, r_k, 4'd0};
   wire [24:0] w_rem = {1'b0, r_len} - w_k16;                       // to staging, > 0
   wire [4:0]  w_rem16 = (w_rem >= 25'd16) ? 5'd16 : w_rem[4:0];
   wire [24:0] w_gend = {1'b0, r_len} + {21'd0, r_off} - w_k16;     // to guest, > 0
   wire [4:0]  w_ghi = (w_gend >= 25'd16) ? 5'd16 : w_gend[4:0];
   wire [4:0]  w_glo = (r_k == 20'd0) ? {1'b0, r_off} : 5'd0;
   /* to staging: chunk k takes bytes off..off+rem16-1 of {line L+1, line L} */
   wire        w_need_hi = ({1'b0, r_off} + w_rem16) > 5'd16;
   /* to guest: staging chunk i exists (16i < len); guest lines = (off + len + 15) / 16 */
   wire        w_chunk_exists = w_k16 < {1'b0, r_len};
   wire        w_last_gline = w_gend <= 25'd16;
   wire        w_last_chunk = w_rem <= 25'd16;

   /* one byte-select for both directions */
   wire [4:0]   w_shift = r_to_guest ? (5'd16 - {1'b0, r_off}) : {1'b0, r_off};
   wire [255:0] w_pair = {r_hi, r_lo};
   wire [255:0] w_sel = w_pair >> {w_shift, 3'd0};

   function automatic [15:0] low_mask(input logic [4:0] n);
      logic [16:0] t;
      t = (17'd1 << n) - 17'd1;
      low_mask = t[15:0];
   endfunction

   always_ff @(posedge clk)
     begin
	if(reset)
	  begin
	     r_state <= S_IDLE;
	     r_to_guest <= 1'b0;
	     r_off <= 4'd0;
	     r_len <= 24'd0;
	     r_k <= 20'd0;
	     r_gline <= 'd0;
	     r_sline <= 'd0;
	     r_lo <= 128'd0;
	     r_hi <= 128'd0;
	  end
	else
	  begin
	     r_state <= n_state;
	     r_to_guest <= n_to_guest;
	     r_off <= n_off;
	     r_len <= n_len;
	     r_k <= n_k;
	     r_gline <= n_gline;
	     r_sline <= n_sline;
	     r_lo <= n_lo;
	     r_hi <= n_hi;
	  end
     end // always_ff

   always_comb
     begin
	n_state = r_state;
	n_to_guest = r_to_guest;
	n_off = r_off;
	n_len = r_len;
	n_k = r_k;
	n_gline = r_gline;
	n_sline = r_sline;
	n_lo = r_lo;
	n_hi = r_hi;
	busy = (r_state != S_IDLE);
	done = 1'b0;
	req_valid = 1'b0;
	req_addr = {r_gline, 4'd0};
	req_opcode = 5'd4;
	req_store_data = w_sel[127:0];
	req_mask = 16'd0;
	case(r_state)
	  S_IDLE:
	    begin
	       if(cmd_valid)
		 begin
		    n_to_guest = cmd_to_guest;
		    n_off = cmd_gpa[3:0];
		    n_len = cmd_len;
		    n_k = 20'd0;
		    n_gline = cmd_gpa[`PA_WIDTH-1:4];
		    n_sline = cmd_spa[`PA_WIDTH-1:4];
		    n_state = cmd_to_guest ? S_RD_S : S_RD_A;
		 end
	    end
	  S_RD_A:
	    begin
	       req_valid = 1'b1;
	       if(rsp_valid)
		 begin
		    n_lo = rsp_load_data;
		    n_state = w_need_hi ? S_RD_B : S_WR_S;
		 end
	    end
	  S_RD_B:
	    begin
	       req_valid = 1'b1;
	       req_addr = {r_gline + 1'b1, 4'd0};
	       if(rsp_valid)
		 begin
		    n_hi = rsp_load_data;
		    n_state = S_WR_S;
		 end
	    end
	  S_WR_S:
	    begin
	       req_valid = 1'b1;
	       req_addr = {r_sline, 4'd0};
	       req_opcode = 5'd7;
	       req_mask = low_mask(w_rem16);
	       if(rsp_valid)
		 begin
		    n_k = r_k + 20'd1;
		    n_sline = r_sline + 1'b1;
		    n_gline = r_gline + 1'b1;
		    if(w_last_chunk)
		      begin
			 n_state = S_DONE;
		      end
		    else if(w_need_hi)
		      begin
			 /* line L+1 is the next chunk's line L */
			 n_lo = r_hi;
			 n_state = S_NEXT;
		      end
		    else
		      begin
			 n_state = S_RD_A;
		      end
		 end
	    end
	  S_NEXT:
	    begin
	       n_state = w_need_hi ? S_RD_B : S_WR_S;
	    end
	  S_RD_S:
	    begin
	       if(w_chunk_exists)
		 begin
		    req_valid = 1'b1;
		    req_addr = {r_sline, 4'd0};
		    if(rsp_valid)
		      begin
			 n_hi = rsp_load_data;
			 n_state = S_WR_G;
		      end
		 end
	       else
		 begin
		    /* the last guest line holds only the top of the previous chunk */
		    n_state = S_WR_G;
		 end
	    end
	  S_WR_G:
	    begin
	       req_valid = 1'b1;
	       req_opcode = 5'd7;
	       req_mask = low_mask(w_ghi) & ~low_mask(w_glo);
	       if(rsp_valid)
		 begin
		    n_lo = r_hi;
		    n_k = r_k + 20'd1;
		    n_sline = r_sline + 1'b1;
		    n_gline = r_gline + 1'b1;
		    n_state = w_last_gline ? S_DONE : S_RD_S;
		 end
	    end
	  S_DONE:
	    begin
	       done = 1'b1;
	       n_state = S_IDLE;
	    end
	  default:
	    begin
	       n_state = S_IDLE;
	    end
	endcase // case (r_state)
     end // always_comb

endmodule // dma_mover
