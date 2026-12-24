/* MODULE NAME : iprv_bpu.sv                                          */
/* PRODUCT(S)  : IP-RV-OOO                                            */
/*                                                                    */
/* MODULE DESCRIPTION :                                               */
/*      Branch prediction unit: TAGE-lite direction predictor, small  */
/*      BTB for JALR targets and a return address stack. Performance  */
/*      only; the backend verifies every prediction.                  */
/*                                                                    */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                          */
/*      iprv_bpu                                                      */
/*      i0, i1, i2 (functions)  - table index hashes                  */
/*      g1, g2 (functions)      - tag hashes                          */
/*      dir_pred (function)     - direction prediction                */
/*      ptr_next (function)     - return stack pointer update         */
/*      ctr_upd (function)      - tagged counter update               */
/*                                                                    */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_bpu | TAGE-lite branch predictor with BTB and return stack
 *
 * @desc
 *  Predicts up to two pre-decoded instructions per cycle as they enter
 *  the decode queue, so conditional-branch and JAL targets come from
 *  the instruction itself and the BTB only supplies indirect (JALR)
 *  targets. Direction is predicted by a bimodal base table plus two
 *  tagged tables (8-bit and 16-bit history); the provider is the
 *  longest-history hit. Tables are trained at commit with the history
 *  used at prediction time, so training is never speculative. The
 *  global history and return stack pointer are updated speculatively
 *  at prediction and restored on a mispredict. Slot 1 sees the
 *  speculative effects of slot 0. All state affects performance only.
 *
 * @parm parameter | None (localparams T0_N, TN, BTB_N; macros CFG_BPU_MODE, CFG_RAS_EN, CFG_BTB_EN)
 *       input  | clk_i                | Clock
 *       input  | rst_ni               | Active-low synchronous reset
 *       input  | pd_v_i [1:0]         | Slot present and fault-free
 *       input  | pd_cond_i [1:0]      | Slot is a conditional branch
 *       input  | pd_jal_i [1:0]       | Slot is a JAL
 *       input  | pd_jalr_i [1:0]      | Slot is a JALR
 *       input  | pd_call_i [1:0]      | Slot is a call (pushes return address)
 *       input  | pd_ret_i [1:0]       | Slot is a return (pops return address)
 *       input  | pd_pc_i [1:0][63:0]  | Slot PC
 *       input  | pd_ft_i [1:0][63:0]  | Slot fall-through PC
 *       input  | pd_tgt_i [1:0][63:0] | Static target (pc + imm) for branch / JAL
 *       input  | accept_i             | Slots are being committed to the decode queue
 *       output | taken_o [1:0]        | Predicted taken
 *       output | npc_o [1:0][63:0]    | Predicted next PC
 *       output | hist_o [1:0][GH-1:0] | Global history used for each slot's prediction
 *       output | ras_o [1:0][2:0]      | Return stack pointer after each slot
 *       input  | rec_v_i              | Mispredict recovery of speculative state
 *       input  | rec_hist_i [GH-1:0]  | History to restore
 *       input  | rec_ras_i [2:0]      | Return stack pointer to restore
 *       input  | upd_v_i              | Commit-time training update (one per cycle)
 *       input  | upd_jalr_i           | Update is for a JALR (trains the BTB)
 *       input  | upd_pc_i [63:0]      | Updated branch PC
 *       input  | upd_hist_i [GH-1:0]  | History used when the branch was predicted
 *       input  | upd_taken_i          | Actual direction
 *       input  | upd_tgt_i [63:0]     | Actual JALR target
 *
 * @rdesc taken_o/npc_o give the prediction per slot; hist_o/ras_o carry
 *        the speculative state snapshot to be saved with the branch.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote Direction tables are not reset (SRAM-like arrays) since
 *          contents only affect performance. CFG_BPU_MODE selects 0
 *          TAGE-lite, 1 bimodal only, 2 static backward-taken, 3 always
 *          not-taken; CFG_RAS_EN=0 / CFG_BTB_EN=0 remove the return
 *          stack / indirect-target buffer (JALR then falls through).
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module iprv_bpu
  import iprv_types_pkg::*;
(
  input  logic                clk_i,
  input  logic                rst_ni,

  input  logic [1:0]          pd_v_i,
  input  logic [1:0]          pd_cond_i,
  input  logic [1:0]          pd_jal_i,
  input  logic [1:0]          pd_jalr_i,
  input  logic [1:0]          pd_call_i,
  input  logic [1:0]          pd_ret_i,
  input  logic [1:0][63:0]    pd_pc_i,
  input  logic [1:0][63:0]    pd_ft_i,
  input  logic [1:0][63:0]    pd_tgt_i,
  input  logic                accept_i,

  output logic [1:0]          taken_o,
  output logic [1:0][63:0]    npc_o,
  output logic [1:0][GH-1:0]  hist_o,
  output logic [1:0][2:0]     ras_o,

  input  logic                rec_v_i,
  input  logic [GH-1:0]       rec_hist_i,
  input  logic [2:0]          rec_ras_i,

  input  logic                upd_v_i,
  input  logic                upd_jalr_i,
  input  logic [63:0]         upd_pc_i,
  input  logic [GH-1:0]       upd_hist_i,
  input  logic                upd_taken_i,
  input  logic [63:0]         upd_tgt_i
);

  localparam int T0_N = 1024;
  localparam int TN   = 128;
  localparam int BTB_N = 16;
  /* Ablation switches (-DCFG_BPU_MODE=n): 0 TAGE-lite, 1 bimodal only, 2 static backward-taken/forward-not, 3 always not-taken.
     -DCFG_RAS_EN=0 / -DCFG_BTB_EN=0 remove the return stack / indirect-target buffer (JALR then falls through). */
`ifndef CFG_BPU_MODE
 `define CFG_BPU_MODE 0
`endif
`ifndef CFG_RAS_EN
 `define CFG_RAS_EN 1
`endif
`ifndef CFG_BTB_EN
 `define CFG_BTB_EN 1
`endif
  localparam int BPU_MODE = `CFG_BPU_MODE;
  localparam bit RAS_EN   = (`CFG_RAS_EN != 0);
  localparam bit BTB_EN   = (`CFG_BTB_EN != 0);

  typedef struct packed {
    logic       v;
    logic [7:0] tag;
    logic [2:0] ctr;
    logic       u;
  } te_t;

  logic [1:0] bim_q [T0_N];
  te_t        t1_q  [TN];
  te_t        t2_q  [TN];

  logic        btb_v_q [BTB_N];
  logic [15:0] btb_tag_q [BTB_N];
  logic [63:0] btb_tgt_q [BTB_N];

  logic [63:0] ras_q [8];
  logic [2:0]  ptr_q;
  logic [GH-1:0] hist_q;

/********************************************************************\
 * @locroutine IPRVOOO | i0 | Bimodal table index
 *
 * @desc
 *  Index into the bimodal base table taken from PC bits [10:1].
 *
 * @parm input logic [63:0] | pc | Branch PC
 *
 * @rdesc 10-bit bimodal table index.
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
  function automatic logic [9:0] i0(input logic [63:0] pc);
    return pc[10:1];
  endfunction
/********************************************************************\
 * @locroutine IPRVOOO | i1 | Tagged table 1 index
 *
 * @desc
 *  Index into tagged table T1: PC bits [7:1] folded with 7 history bits.
 *
 * @parm input logic [63:0]   | pc | Branch PC
 *       input logic [GH-1:0] | h  | Global history
 *
 * @rdesc 7-bit T1 index.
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
  function automatic logic [6:0] i1(input logic [63:0] pc, input logic [GH-1:0] h);
    return pc[7:1] ^ h[6:0];
  endfunction
/********************************************************************\
 * @locroutine IPRVOOO | g1 | Tagged table 1 tag
 *
 * @desc
 *  Tag for T1: PC bits [15:8] XORed with the low 8 history bits.
 *
 * @parm input logic [63:0]   | pc | Branch PC
 *       input logic [GH-1:0] | h  | Global history
 *
 * @rdesc 8-bit T1 tag.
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
  function automatic logic [7:0] g1(input logic [63:0] pc, input logic [GH-1:0] h);
    return pc[15:8] ^ h[7:0];
  endfunction
/********************************************************************\
 * @locroutine IPRVOOO | i2 | Tagged table 2 index
 *
 * @desc
 *  Index into tagged table T2: PC bits [7:1] folded with the full
 *  16-bit history.
 *
 * @parm input logic [63:0]   | pc | Branch PC
 *       input logic [GH-1:0] | h  | Global history
 *
 * @rdesc 7-bit T2 index.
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
  function automatic logic [6:0] i2(input logic [63:0] pc, input logic [GH-1:0] h);
    return pc[7:1] ^ h[6:0] ^ h[13:7] ^ {5'b0, h[15:14]};
  endfunction
/********************************************************************\
 * @locroutine IPRVOOO | g2 | Tagged table 2 tag
 *
 * @desc
 *  Tag for T2: PC bits [15:8] folded with the full 16-bit history.
 *
 * @parm input logic [63:0]   | pc | Branch PC
 *       input logic [GH-1:0] | h  | Global history
 *
 * @rdesc 8-bit T2 tag.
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
  function automatic logic [7:0] g2(input logic [63:0] pc, input logic [GH-1:0] h);
    return pc[15:8] ^ h[7:0] ^ h[15:8] ^ {h[3:0], 4'b0};
  endfunction

/********************************************************************\
 * @locroutine IPRVOOO | dir_pred | Direction prediction for a PC and history
 *
 * @desc
 *  Looks up T2 then T1 (longest history first); the first tag hit
 *  provides the prediction (counter MSB). Falls back to the bimodal
 *  table when neither tagged table hits.
 *
 * @parm input logic [63:0]   | pc | Branch PC
 *       input logic [GH-1:0] | h  | Global history used for the lookup
 *
 * @rdesc 1'b1 when the branch is predicted taken.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote Reads the module's table state directly.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
  function automatic logic dir_pred(input logic [63:0] pc, input logic [GH-1:0] h);
    te_t e1, e2;
    e1 = t1_q[i1(pc, h)];
    e2 = t2_q[i2(pc, h)];
    if (e2.v && e2.tag == g2(pc, h))      return e2.ctr[2];
    else if (e1.v && e1.tag == g1(pc, h)) return e1.ctr[2];
    else                                  return bim_q[i0(pc)][1];
  endfunction

  /* Prediction: two slots, slot 1 sees slot 0's speculative effects */
  logic          pr0, pr1;
  logic          tk0, tk1;
  logic [GH-1:0] histA, histB;
  logic [2:0]    ptr_a, ptr_b;
  logic [63:0]   top0, top1, bt0, bt1, tg0, tg1;
  logic          bh0, bh1, hv0, hv1;
  logic          v1e;

/********************************************************************\
 * @locroutine IPRVOOO | ptr_next | Next return stack pointer
 *
 * @desc
 *  Applies a pop (return) and/or push (call) to the return stack pointer.
 *
 * @parm input logic [2:0] | p    | Current pointer
 *       input logic       | call | Instruction is a call
 *       input logic       | ret  | Instruction is a return
 *
 * @rdesc Updated 3-bit pointer (p - ret + call).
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
  function automatic logic [2:0] ptr_next(input logic [2:0] p, input logic call, input logic ret);
    return p - 3'(ret) + 3'(call);
  endfunction

  always_comb begin
    /* slot 0 */
    pr0   = (BPU_MODE >= 2) ? (BPU_MODE == 2 && pd_tgt_i[0] < pd_pc_i[0]) :
            (BPU_MODE == 1) ? bim_q[i0(pd_pc_i[0])][1] : dir_pred(pd_pc_i[0], hist_q);
    top0  = ras_q[3'(ptr_q - 3'd1)];
    bh0   = BTB_EN && btb_v_q[pd_pc_i[0][4:1]] && (btb_tag_q[pd_pc_i[0][4:1]] == pd_pc_i[0][20:5]);
    bt0   = btb_tgt_q[pd_pc_i[0][4:1]];
    hv0   = (RAS_EN && pd_ret_i[0]) || bh0;
    tg0   = (RAS_EN && pd_ret_i[0]) ? top0 : bt0;
    tk0   = pd_v_i[0] && (pd_jal_i[0] || (pd_cond_i[0] && pr0) || (pd_jalr_i[0] && hv0));
    taken_o[0] = tk0;
    npc_o[0]   = !tk0 ? pd_ft_i[0] : (pd_jalr_i[0] ? tg0 : pd_tgt_i[0]);
    hist_o[0]  = hist_q;
    ptr_a      = pd_v_i[0] ? ptr_next(ptr_q, pd_call_i[0], pd_ret_i[0]) : ptr_q;
    ras_o[0]   = ptr_a;
    histA      = (pd_v_i[0] && pd_cond_i[0]) ? {hist_q[GH-2:0], pr0} : hist_q;

    /* slot 1 (only meaningful when slot 0 is not taken) */
    pr1   = (BPU_MODE >= 2) ? (BPU_MODE == 2 && pd_tgt_i[1] < pd_pc_i[1]) :
            (BPU_MODE == 1) ? bim_q[i0(pd_pc_i[1])][1] : dir_pred(pd_pc_i[1], histA);
    top1  = (pd_v_i[0] && pd_call_i[0]) ? pd_ft_i[0] : ras_q[3'(ptr_a - 3'd1)];
    bh1   = BTB_EN && btb_v_q[pd_pc_i[1][4:1]] && (btb_tag_q[pd_pc_i[1][4:1]] == pd_pc_i[1][20:5]);
    bt1   = btb_tgt_q[pd_pc_i[1][4:1]];
    hv1   = (RAS_EN && pd_ret_i[1]) || bh1;
    tg1   = (RAS_EN && pd_ret_i[1]) ? top1 : bt1;
    tk1   = pd_v_i[1] && (pd_jal_i[1] || (pd_cond_i[1] && pr1) || (pd_jalr_i[1] && hv1));
    taken_o[1] = tk1;
    npc_o[1]   = !tk1 ? pd_ft_i[1] : (pd_jalr_i[1] ? tg1 : pd_tgt_i[1]);
    hist_o[1]  = histA;
    v1e        = pd_v_i[1] && !tk0;
    ptr_b      = v1e ? ptr_next(ptr_a, pd_call_i[1], pd_ret_i[1]) : ptr_a;
    ras_o[1]   = ptr_next(ptr_a, pd_call_i[1], pd_ret_i[1]);
    histB      = (v1e && pd_cond_i[1]) ? {histA[GH-2:0], pr1} : histA;
  end

  /* Training */
  te_t   u1, u2;
  logic  hit1, hit2, prov_pred, alt_pred, mis;
  logic [1:0] prov;
  logic [6:0] ix1, ix2;
  logic [7:0] tg_1, tg_2;
  logic [9:0] ix0;
  always_comb begin
    ix0  = i0(upd_pc_i);
    ix1  = i1(upd_pc_i, upd_hist_i);
    ix2  = i2(upd_pc_i, upd_hist_i);
    tg_1 = g1(upd_pc_i, upd_hist_i);
    tg_2 = g2(upd_pc_i, upd_hist_i);
    u1   = t1_q[ix1];
    u2   = t2_q[ix2];
    hit1 = u1.v && (u1.tag == tg_1);
    hit2 = u2.v && (u2.tag == tg_2);
    prov = (BPU_MODE != 0) ? 2'd0 : (hit2 ? 2'd2 : (hit1 ? 2'd1 : 2'd0));
    prov_pred = hit2 ? u2.ctr[2] : (hit1 ? u1.ctr[2] : bim_q[ix0][1]);
    alt_pred  = hit2 ? (hit1 ? u1.ctr[2] : bim_q[ix0][1]) : bim_q[ix0][1];
    mis = (prov_pred != upd_taken_i);
  end

/********************************************************************\
 * @locroutine IPRVOOO | ctr_upd | Saturating 3-bit counter update
 *
 * @desc
 *  Increments the counter when taken and decrements it when not taken,
 *  saturating at 7 and 0.
 *
 * @parm input logic [2:0] | c | Current counter
 *       input logic       | t | Branch outcome (1 = taken)
 *
 * @rdesc Updated counter value.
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
  function automatic logic [2:0] ctr_upd(input logic [2:0] c, input logic t);
    if (t) return (c == 3'd7) ? c : c + 3'd1;
    else   return (c == 3'd0) ? c : c - 3'd1;
  endfunction

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      /* Direction tables are deliberately not reset (SRAM-like arrays): contents only affect performance. */
      for (int i = 0; i < BTB_N; i++) begin btb_v_q[i] <= 1'b0; btb_tag_q[i] <= '0; btb_tgt_q[i] <= '0; end
      for (int i = 0; i < 8; i++) ras_q[i] <= '0;
      ptr_q  <= '0;
      hist_q <= '0;
    end else begin
      /* speculative state */
      if (rec_v_i) begin
        hist_q <= rec_hist_i;
        ptr_q  <= rec_ras_i;
      end else if (accept_i) begin
        hist_q <= histB;
        ptr_q  <= ptr_b;
        if (pd_v_i[0] && pd_call_i[0]) ras_q[3'(ptr_q - 3'(pd_ret_i[0]))] <= pd_ft_i[0];
        if (v1e && pd_call_i[1])       ras_q[3'(ptr_a - 3'(pd_ret_i[1]))] <= pd_ft_i[1];
      end

      /* commit-time training */
      if (upd_v_i) begin
        if (upd_jalr_i) begin
          btb_v_q[upd_pc_i[4:1]]   <= 1'b1;
          btb_tag_q[upd_pc_i[4:1]] <= upd_pc_i[20:5];
          btb_tgt_q[upd_pc_i[4:1]] <= upd_tgt_i;
        end else begin
          if (prov == 2'd0) begin
            bim_q[ix0] <= upd_taken_i ? ((bim_q[ix0] == 2'd3) ? 2'd3 : bim_q[ix0] + 2'd1)
                                      : ((bim_q[ix0] == 2'd0) ? 2'd0 : bim_q[ix0] - 2'd1);
          end else if (prov == 2'd1) begin
            t1_q[ix1].ctr <= ctr_upd(u1.ctr, upd_taken_i);
            if (prov_pred != alt_pred) t1_q[ix1].u <= !mis;
          end else begin
            t2_q[ix2].ctr <= ctr_upd(u2.ctr, upd_taken_i);
            if (prov_pred != alt_pred) t2_q[ix2].u <= !mis;
          end
          /* allocate a longer-history entry on a misprediction */
          if (BPU_MODE == 0 && mis && prov != 2'd2) begin
            if (prov == 2'd0 && !(t1_q[ix1].v && t1_q[ix1].u)) begin
              t1_q[ix1] <= '{v: 1'b1, tag: tg_1, ctr: upd_taken_i ? 3'd4 : 3'd3, u: 1'b0};
            end else if (!(t2_q[ix2].v && t2_q[ix2].u)) begin
              t2_q[ix2] <= '{v: 1'b1, tag: tg_2, ctr: upd_taken_i ? 3'd4 : 3'd3, u: 1'b0};
            end else begin
              if (prov == 2'd0) t1_q[ix1].u <= 1'b0;
              t2_q[ix2].u <= 1'b0;
            end
          end
        end
      end
    end
  end

endmodule
