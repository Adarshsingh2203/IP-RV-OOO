/* MODULE NAME : iprv_frontend.sv                                     */
/* PRODUCT(S)  : IP-RV-OOO                                            */
/*                                                                    */
/* MODULE DESCRIPTION :                                               */
/*      Instruction frontend: 64-bit fetch, halfword queue, RVC       */
/*      expansion, 2-wide extraction into a 2-slot decode queue and   */
/*      branch prediction through iprv_bpu.                           */
/*                                                                    */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                          */
/*      iprv_frontend                                                 */
/*      hd (function)      - halfword queue data read                 */
/*      hf (function)      - halfword queue fault read                */
/*      is_link (function) - link register test                      */
/*                                                                    */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_frontend | Fetch, RVC expansion, prediction and decode queue
 *
 * @desc
 *  Fetches aligned 64-bit words into a halfword queue, extracts up to
 *  two instructions per cycle (16- or 32-bit, with RVC expansion) and
 *  loads them into a 2-slot decode queue when it has drained. The
 *  extracted instructions are pre-decoded and sent to iprv_bpu; a
 *  predicted-taken branch or jump redirects fetch from here. The
 *  backend redirects on mispredict, trap, interrupt, mret and fence.i.
 *  Slot 1 is only formed after a fault-free, not-predicted-taken
 *  slot 0. A response arriving for a request superseded by a redirect
 *  is dropped.
 *
 * @parm parameter | RESET_PC | Initial fetch PC
 *       input  | clk_i               | Clock
 *       input  | rst_ni              | Active-low synchronous reset
 *       output | imem_req_o          | Fetch request, held until response
 *       output | imem_addr_o [63:0]  | Fetch address (8-byte aligned)
 *       input  | imem_rvalid_i       | Fetch response valid
 *       input  | imem_err_i          | Fetch access error
 *       input  | imem_rdata_i [63:0] | Fetch data
 *       input  | redirect_i          | Backend redirect
 *       input  | redirect_pc_i [63:0] | Backend redirect target
 *       input  | rec_v_i             | Mispredict recovery of speculative predictor state
 *       input  | rec_hist_i [GH-1:0] | History to restore
 *       input  | rec_ras_i [2:0]     | Return stack pointer to restore
 *       input  | upd_v_i             | Commit-time predictor training
 *       input  | upd_jalr_i          | Training update is for a JALR
 *       input  | upd_pc_i [63:0]     | Trained branch PC
 *       input  | upd_hist_i [GH-1:0] | History used at prediction
 *       input  | upd_taken_i         | Actual direction
 *       input  | upd_tgt_i [63:0]    | Actual target
 *       output | dq_v_o [1:0]        | Decode queue slot valid
 *       output | dq_o [2]            | Decode queue entries
 *       input  | dq_take_i [1:0]     | Number of slots consumed this cycle (0..2)
 *       output | next_pc_o [63:0]    | PC of the oldest instruction not yet dispatched
 *
 * @rdesc Fetch request, decode queue contents and next sequential PC.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote The decode queue is refilled only when empty after this
 *          cycle's consumption. The halfword queue holds 16 entries and
 *          fetch pauses when more than 8 halfwords are queued.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module iprv_frontend
  import iprv_types_pkg::*;
#(
  parameter logic [63:0] RESET_PC = 64'h0000_0000_8000_0000
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  output logic        imem_req_o,
  output logic [63:0] imem_addr_o,
  input  logic        imem_rvalid_i,
  input  logic        imem_err_i,
  input  logic [63:0] imem_rdata_i,

  input  logic        redirect_i,
  input  logic [63:0] redirect_pc_i,
  input  logic        rec_v_i,
  input  logic [GH-1:0] rec_hist_i,
  input  logic [2:0]  rec_ras_i,
  input  logic        upd_v_i,
  input  logic        upd_jalr_i,
  input  logic [63:0] upd_pc_i,
  input  logic [GH-1:0] upd_hist_i,
  input  logic        upd_taken_i,
  input  logic [63:0] upd_tgt_i,

  output logic [1:0]  dq_v_o,
  output dq_ent_t     dq_o [2],
  input  logic [1:0]  dq_take_i,
  output logic [63:0] next_pc_o
);

  localparam int QN = 16;

  logic [15:0] hq_d [QN];
  logic        hq_f [QN];
  logic [3:0]  hq_wr_q, hq_rd_q;
  logic [4:0]  hq_cnt_q;
  logic [63:0] qpc_q;           /* pc of halfword at hq_rd_q */

  logic        req_q, drop_q;
  logic [60:0] areq_q, newa_q;
  logic [1:0]  off_q, newoff_q;

  assign imem_req_o  = req_q;
  assign imem_addr_o = {areq_q, 3'b000};

/********************************************************************\
 * @locroutine IPRVOOO | hd | Read halfword queue data
 *
 * @desc
 *  Returns the data halfword stored at a halfword queue position.
 *
 * @parm input logic [3:0] | p | Queue position
 *
 * @rdesc 16-bit halfword at position p.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote None
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
  function automatic logic [15:0] hd(input logic [3:0] p);  return hq_d[p]; endfunction
/********************************************************************\
 * @locroutine IPRVOOO | hf | Read halfword queue fault flag
 *
 * @desc
 *  Returns the fetch-fault flag stored at a halfword queue position.
 *
 * @parm input logic [3:0] | p | Queue position
 *
 * @rdesc 1'b1 if the halfword was fetched with an access error.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote None
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
  function automatic logic        hf(input logic [3:0] p);  return hq_f[p]; endfunction

  logic [15:0] h0, h1, h2, h3;
  logic        f0, f1, f2, f3;
  assign h0 = hd(hq_rd_q);
  assign h1 = hd(hq_rd_q + 4'd1);
  assign h2 = hd(hq_rd_q + 4'd2);
  assign h3 = hd(hq_rd_q + 4'd3);
  assign f0 = hf(hq_rd_q);
  assign f1 = hf(hq_rd_q + 4'd1);
  assign f2 = hf(hq_rd_q + 4'd2);
  assign f3 = hf(hq_rd_q + 4'd3);

  logic c0, c1;
  logic [2:0] hw0, hw1;     /* halfwords consumed by slot 0/1 */
  assign c0  = (h0[1:0] != 2'b11);
  assign hw0 = c0 ? 3'd1 : 3'd2;
  assign c1  = c0 ? (h1[1:0] != 2'b11) : (h2[1:0] != 2'b11);
  assign hw1 = c1 ? 3'd1 : 3'd2;

  logic        v0, v1;
  logic [31:0] raw0, raw1, x0, x1;
  logic        fl0, fl1, il0, il1;
  logic [63:0] ftv0, ftv1;
  logic [63:0] pc0, pc1;

  assign pc0  = qpc_q;
  assign pc1  = qpc_q + (c0 ? 64'd2 : 64'd4);
  assign v0   = (hq_cnt_q >= 5'd1) && (c0 || f0 || hq_cnt_q >= 5'd2);
  assign raw0 = c0 ? {16'b0, h0} : {h1, h0};
  assign fl0  = f0 || (!c0 && f1);
  assign ftv0 = f0 ? pc0 : (pc0 + 64'd2);
  /* slot 1 is only formed from halfwords following a fault-free slot 0 */
  logic [2:0] need1;
  assign need1 = hw0 + (c1 ? 3'd1 : 3'd2);
  logic [15:0] g0, g1;
  logic        gf0, gf1;
  assign g0  = c0 ? h1 : h2;
  assign g1  = c0 ? h2 : h3;
  assign gf0 = c0 ? f1 : f2;
  assign gf1 = c0 ? f2 : f3;
  assign raw1 = c1 ? {16'b0, g0} : {g1, g0};
  assign fl1  = gf0 || (!c1 && gf1);
  assign ftv1 = gf0 ? pc1 : (pc1 + 64'd2);
  logic [1:0] bp_tk;
  logic v1r;   /* slot 1 raw availability */
  assign v1r  = v0 && !fl0 && (hq_cnt_q >= 5'(hw0) + 5'd1) && (c1 || gf0 || hq_cnt_q >= 5'(need1));
  assign v1   = v1r && !(bp_tk[0]);

  logic ill_c0, ill_c1;
  iprv_rvc_expand u_x0 (.c_i(raw0[15:0]), .insn_o(x0), .illegal_o(ill_c0));
  iprv_rvc_expand u_x1 (.c_i(raw1[15:0]), .insn_o(x1), .illegal_o(ill_c1));

  assign il0 = c0 && ill_c0;
  assign il1 = c1 && ill_c1;

  logic [1:0] dq_v_q;
  dq_ent_t    dq_q [2];

  /* Pre-decode and prediction */
  logic [31:0] pi0, pi1;
  assign pi0 = c0 ? x0 : raw0;
  assign pi1 = c1 ? x1 : raw1;
  logic [1:0]       pd_v, pd_cond, pd_jal, pd_jalr, pd_call, pd_ret;
  logic [1:0][63:0] pd_pc, pd_ft, pd_tgt;
  logic [1:0][63:0] bp_npc;
  logic [1:0][GH-1:0] bp_hist;
  logic [1:0][2:0]  bp_ras;

/********************************************************************\
 * @locroutine IPRVOOO | is_link | Test for a link register
 *
 * @desc
 *  Identifies x1 and x5, the registers that mark calls and returns.
 *
 * @parm input logic [4:0] | r | Register number
 *
 * @rdesc 1'b1 if r is x1 or x5.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote None
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
  function automatic logic is_link(input logic [4:0] r);
    return (r == 5'd1) || (r == 5'd5);
  endfunction

  always_comb begin
    logic [31:0] ii [2];
    ii[0] = pi0; ii[1] = pi1;
    pd_v[0] = v0 && !fl0 && !il0;
    pd_v[1] = v1r && !fl1 && !il1;
    pd_pc[0] = pc0; pd_pc[1] = pc1;
    pd_ft[0] = pc0 + (c0 ? 64'd2 : 64'd4);
    pd_ft[1] = pc1 + (c1 ? 64'd2 : 64'd4);
    for (int s = 0; s < 2; s++) begin
      pd_cond[s] = (ii[s][6:0] == 7'b1100011);
      pd_jal[s]  = (ii[s][6:0] == 7'b1101111);
      pd_jalr[s] = (ii[s][6:0] == 7'b1100111);
      pd_call[s] = (pd_jal[s] || pd_jalr[s]) && is_link(ii[s][11:7]);
      pd_ret[s]  = pd_jalr[s] && is_link(ii[s][19:15]) && (ii[s][19:15] != ii[s][11:7]);
      pd_tgt[s]  = pd_pc[s] + (pd_jal[s] ? {{43{ii[s][31]}}, ii[s][31], ii[s][19:12], ii[s][20], ii[s][30:21], 1'b0}
                                         : {{51{ii[s][31]}}, ii[s][31], ii[s][7], ii[s][30:25], ii[s][11:8], 1'b0});
    end
  end

  logic bp_accept;
  iprv_bpu u_bpu (
    .clk_i, .rst_ni,
    .pd_v_i(pd_v), .pd_cond_i(pd_cond), .pd_jal_i(pd_jal), .pd_jalr_i(pd_jalr), .pd_call_i(pd_call), .pd_ret_i(pd_ret),
    .pd_pc_i(pd_pc), .pd_ft_i(pd_ft), .pd_tgt_i(pd_tgt), .accept_i(bp_accept),
    .taken_o(bp_tk), .npc_o(bp_npc), .hist_o(bp_hist), .ras_o(bp_ras),
    .rec_v_i, .rec_hist_i, .rec_ras_i,
    .upd_v_i, .upd_jalr_i, .upd_pc_i, .upd_hist_i, .upd_taken_i, .upd_tgt_i
  );

  logic [1:0] n_rem;
  always_comb begin
    n_rem = 2'(dq_v_q[0]) + 2'(dq_v_q[1]) - dq_take_i;
  end
  logic refill;
  assign refill = (n_rem == 2'd0) && !redirect_i;

  logic [2:0] pop_hw;
  assign pop_hw = refill ? (v0 ? (v1 ? (hw0 + hw1) : hw0) : 3'd0) : 3'd0;
  assign bp_accept = refill && v0;

  /* internal redirect: a predicted-taken instruction in the slots being accepted */
  logic        ir;
  logic [63:0] ir_pc;
  assign ir    = bp_accept && (bp_tk[0] || (v1 && bp_tk[1]));
  assign ir_pc = bp_tk[0] ? bp_npc[0] : bp_npc[1];
  logic        redir_any;
  logic [63:0] redir_pc;
  assign redir_any = redirect_i || ir;
  assign redir_pc  = redirect_i ? redirect_pc_i : ir_pc;

  dq_ent_t e0, e1;
  always_comb begin
    e0 = '{pc: pc0, raw: raw0, insn: c0 ? x0 : raw0, is_c: c0, cill: il0, fault: fl0, ftval: ftv0,
           pred_taken: bp_tk[0], pred_npc: bp_npc[0], hist: bp_hist[0], ras: bp_ras[0]};
    e1 = '{pc: pc1, raw: raw1, insn: c1 ? x1 : raw1, is_c: c1, cill: il1, fault: fl1, ftval: ftv1,
           pred_taken: bp_tk[1], pred_npc: bp_npc[1], hist: bp_hist[1], ras: bp_ras[1]};
  end

  assign dq_v_o    = dq_v_q;
  assign dq_o[0]   = dq_q[0];
  assign dq_o[1]   = dq_q[1];
  assign next_pc_o = dq_v_q[0] ? dq_q[0].pc : qpc_q;

  /* Fetch response handling */
  logic        resp, append;
  logic [2:0]  nadd;
  assign resp   = req_q && imem_rvalid_i;
  assign append = resp && !drop_q && !redir_any;
  assign nadd   = 3'd4 - {1'b0, off_q};

  logic [4:0] cnt_after;
  assign cnt_after = hq_cnt_q - 5'(pop_hw) + (append ? 5'(nadd) : 5'd0);

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      hq_wr_q  <= '0;
      hq_rd_q  <= '0;
      hq_cnt_q <= '0;
      qpc_q    <= RESET_PC;
      req_q    <= 1'b1;
      drop_q   <= 1'b0;
      areq_q   <= RESET_PC[63:3];
      off_q    <= RESET_PC[2:1];
      newa_q   <= '0;
      newoff_q <= '0;
      dq_v_q   <= '0;
      for (int i = 0; i < 2; i++) dq_q[i] <= '0;
    end else begin
      /* decode queue */
      if (dq_take_i == 2'd1 && dq_v_q == 2'b11) begin
        dq_q[0]  <= dq_q[1];
        dq_v_q   <= 2'b01;
      end else if (n_rem == 2'd0) begin
        dq_v_q <= {v1, v0};
        dq_q[0] <= e0;
        dq_q[1] <= e1;
      end

      /* halfword queue */
      if (append) begin
        for (int j = 0; j < 4; j++) begin
          if (j >= int'(off_q)) begin
            hq_d[hq_wr_q + 4'(j) - 4'(off_q)] <= imem_rdata_i[16*j +: 16];
            hq_f[hq_wr_q + 4'(j) - 4'(off_q)] <= imem_err_i;
          end
        end
        hq_wr_q <= hq_wr_q + 4'(nadd);
      end
      hq_rd_q  <= hq_rd_q + 4'(pop_hw);
      hq_cnt_q <= cnt_after;
      qpc_q    <= qpc_q + 64'(pop_hw) * 64'd2;

      /* fetch request control */
      if (redir_any) begin
        hq_wr_q  <= '0;
        hq_rd_q  <= '0;
        hq_cnt_q <= '0;
        qpc_q    <= redir_pc;
        if (redirect_i) dq_v_q <= '0;
        if (req_q && !imem_rvalid_i) begin
          drop_q   <= 1'b1;
          newa_q   <= redir_pc[63:3];
          newoff_q <= redir_pc[2:1];
        end else begin
          drop_q <= 1'b0;
          req_q  <= 1'b1;
          areq_q <= redir_pc[63:3];
          off_q  <= redir_pc[2:1];
        end
      end else if (resp) begin
        if (drop_q) begin
          drop_q <= 1'b0;
          areq_q <= newa_q;
          off_q  <= newoff_q;
          req_q  <= 1'b1;
        end else begin
          areq_q <= areq_q + 61'd1;
          off_q  <= 2'd0;
          req_q  <= (cnt_after <= 5'd8);
        end
      end else if (!req_q && cnt_after <= 5'd8) begin
        req_q <= 1'b1;
      end
    end
  end

endmodule
