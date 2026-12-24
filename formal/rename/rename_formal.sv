/* MODULE NAME : rename_formal.sv                                       */
/* PRODUCT(S)  : IP-RV-OOO                                              */
/*                                                                      */
/* MODULE DESCRIPTION :                                                 */
/*      Formal harness for iprv_rename: legal-environment model,        */
/*      properties P1..P8 and strengthening lemmas L0..L3.              */
/*                                                                      */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                            */
/*      rename_formal (module)                                          */
/*      dut_ck_rat (function)                                           */
/*                                                                      */

/********************************************************************\
 * @locroutine IPRVOOO | rename_formal | Formal wrapper for iprv_rename
 *
 * @desc
 *  Drives iprv_rename with free inputs every cycle (cycle 0 is the
 *  reset cycle) and legalises them with assumptions: no simultaneous
 *  flush and checkpoint restore, slot 1 requests only with slot 0,
 *  destinations are never x0, allocations fit the free list,
 *  commits fit the in-flight count and checkpoint save/restore
 *  use valid, live checkpoint ids. A ghost model tracks the commit
 *  records, checkpoint validity/age, a location map for ARAT+ring
 *  and a chain of in-flight renames.
 *  Properties: P1 physical-register conservation (ARAT+ring is a
 *  permutation), P2 speculative RAT injective with x0 mapped to p0,
 *  P3 in-flight/free count range, P4 no free register is mapped in
 *  the speculative RAT, P5 allocated registers are fresh, P6 empty
 *  window implies spec RAT equals ARAT, P7 state after flush,
 *  P8 ring slot holds the allocated pdst. Lemmas: L0 location
 *  certificate, L1 rename chain equals spec RAT and stale values are
 *  consistent, L2 checkpoint RATs match the chain, L3 checkpoint
 *  range and age ordering. Lemmas are asserted by default and
 *  assumed when CFG_LEMMA_ASSUME is defined so that the other
 *  properties are checked as consequences.
 *
 * @parm logic/in                | clk          | Clock
 * @parm logic/in                | f_flush      | Flush (restore spec RAT from ARAT)
 * @parm logic/in                | f_ck_save    | Save a rename checkpoint
 * @parm logic [CKW-1:0]/in      | f_ck_save_id | Checkpoint slot to save
 * @parm logic/in                | f_ck_rest    | Restore a rename checkpoint
 * @parm logic [CKW-1:0]/in      | f_ck_rest_id | Checkpoint slot to restore
 * @parm logic [1:0]/in          | f_req_v      | Rename request valid per slot
 * @parm logic [1:0][4:0]/in     | f_rd         | Destination architectural reg
 * @parm logic [1:0][4:0]/in     | f_rs1        | Source 1 architectural reg
 * @parm logic [1:0][4:0]/in     | f_rs2        | Source 2 architectural reg
 * @parm logic [1:0]/in          | f_dst        | Slot allocates a destination
 * @parm logic [1:0]/in          | f_cmt_v      | Commit valid per slot
 * @parm logic [CKN-1:0]/in      | f_release    | Release (invalidate) checkpoint
 *
 * @rdesc None (properties only)
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote Checkpoint count is limited to NCK slots. Individual
 *          properties can be disabled with CFG_NO_<name>; cover
 *          points are enabled with CFG_COVER. Commit records are
 *          modelled as the oldest in-flight allocations, in order.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module rename_formal
  import iprv_types_pkg::*;
(
  input  logic                 clk,
  input  logic                 f_flush,
  input  logic                 f_ck_save,
  input  logic [CKW-1:0]       f_ck_save_id,
  input  logic                 f_ck_rest,
  input  logic [CKW-1:0]       f_ck_rest_id,
  input  logic [1:0]           f_req_v,
  input  logic [1:0][4:0]      f_rd,
  input  logic [1:0][4:0]      f_rs1,
  input  logic [1:0][4:0]      f_rs2,
  input  logic [1:0]           f_dst,
  input  logic [1:0]           f_cmt_v,
  input  logic [CKN-1:0]       f_release
);
  localparam int FWP = FW + 1;
  typedef logic [FW:0] ptr_t;

  logic init_q = 1'b1;
  always_ff @(posedge clk) init_q <= 1'b0;
  wire rst_n = !init_q;

  logic [1:0][PW-1:0] ps1, ps2, pdst, stale;
  logic [FW:0]        free_cnt;
  logic [31:0][PW-1:0] spec, arat;
  logic [FLN-1:0][PW-1:0] ring;
  ptr_t head, cpt;

  logic [1:0]           cmt_v;
  logic [1:0][4:0]      cmt_rd;
  logic [1:0][PW-1:0]   cmt_pdst, cmt_stale;

  iprv_rename dut (
    .clk_i(clk), .rst_ni(rst_n), .flush_i(f_flush),
    .ck_save_i(f_ck_save), .ck_save_id_i(f_ck_save_id),
    .ck_rest_i(f_ck_rest), .ck_rest_id_i(f_ck_rest_id),
    .req_v_i(f_req_v), .rd_i(f_rd), .rs1_i(f_rs1), .rs2_i(f_rs2), .dst_i(f_dst),
    .ps1_o(ps1), .ps2_o(ps2), .pdst_o(pdst), .stale_o(stale), .free_cnt_o(free_cnt),
    .cmt_v_i(cmt_v), .cmt_rd_i(cmt_rd), .cmt_pdst_i(cmt_pdst), .cmt_stale_i(cmt_stale),
    .spec_rat_o(spec), .arat_o(arat), .ring_o(ring), .head_o(head), .cpt_o(cpt)
  );

  logic [4:0]    rec_rd    [FLN];
  logic [PW-1:0] rec_pdst  [FLN];
  logic [PW-1:0] rec_stale [FLN];
  logic [CKN-1:0] ck_v;
  logic [CKN-1:0] yt [CKN];      /* yt[i][j]: checkpoint i is younger than j */
  logic flushed_q;
  /* Ghost location map: loc[p] = 0..31 if p is ARAT[r=loc], 32+s if p is ring slot s (a certificate that ARAT+ring is a permutation) */
  logic [(1<<PW)-1:0][PW-1:0] loc;

  ptr_t inflight, freec;
  assign inflight = head - cpt;
  assign freec    = cpt + ptr_t'(FLN) - head;

  logic a0, a1;
  assign a0 = f_req_v[0] && f_dst[0];
  assign a1 = f_req_v[1] && f_dst[1];

  logic [FW-1:0] cidx0, cidx1, hidx0, hidx1;
  assign cidx0 = cpt[FW-1:0];
  assign cidx1 = cpt[FW-1:0] + FW'(1);
  assign hidx0 = head[FW-1:0];
  assign hidx1 = head[FW-1:0] + FW'(a0);

  /* Commit records: oldest in-flight records, in order; a lone valid commit uses the oldest. */
  assign cmt_v = f_cmt_v;
  always_comb begin
    cmt_rd = '0; cmt_pdst = '0; cmt_stale = '0;
    if (cmt_v[0]) begin
      cmt_rd[0] = rec_rd[cidx0]; cmt_pdst[0] = rec_pdst[cidx0]; cmt_stale[0] = rec_stale[cidx0];
    end
    if (cmt_v[1]) begin
      logic [FW-1:0] k;
      k = cmt_v[0] ? cidx1 : cidx0;
      cmt_rd[1] = rec_rd[k]; cmt_pdst[1] = rec_pdst[k]; cmt_stale[1] = rec_stale[k];
    end
  end

  ptr_t ncm, nal;
  assign ncm = ptr_t'(f_cmt_v[0]) + ptr_t'(f_cmt_v[1]);
  assign nal = ptr_t'(a0) + ptr_t'(a1);

  /* checkpoint view (hierarchical reference into the DUT) */
  ptr_t ckh [CKN];
  ptr_t ckm [CKN];
  logic [CKN-1:0] ck_alive;
  always_comb begin
    for (int i = 0; i < CKN; i++) begin
      ckh[i]      = dut.ck_head_q[i];
      ckm[i]      = ckh[i] - cpt;
      ck_alive[i] = ck_v[i] && (ckm[i] <= inflight);
    end
  end

  always @(posedge clk) begin
    if (init_q) begin
      assume (f_cmt_v == 2'b00 && !f_flush && !f_ck_rest && !f_ck_save && f_req_v == 2'b00);
    end else begin
      assume (!(f_flush && f_ck_rest));
      assume (!(f_req_v[1] && !f_req_v[0]));
      assume (!(f_dst[0] && f_rd[0] == 5'd0));
      assume (!(f_dst[1] && f_rd[1] == 5'd0));
      assume (!((f_flush || f_ck_rest) && f_req_v != 2'b00));
      assume (nal <= freec);
      assume (ncm <= inflight);
      assume (!f_ck_save || (!f_flush && !f_ck_rest && f_req_v[0] && int'(f_ck_save_id) < NCK ));
      assume (!f_ck_save || !ck_v[f_ck_save_id]);
      assume (!f_ck_rest || (int'(f_ck_rest_id) < NCK && ck_alive[f_ck_rest_id]));
      assume (!f_ck_rest || (ncm <= (ckh[f_ck_rest_id] - cpt)));
    end
  end

  always_ff @(posedge clk) begin
    flushed_q <= 1'b0;
    if (init_q) begin
      ck_v <= '0;
      for (int p = 0; p < NPHYS; p++) loc[p] <= PW'(p);
    end else begin
      flushed_q <= f_flush;
      for (int p = 0; p < NPHYS; p++) begin
        if (cmt_v[0] && cmt_pdst[0] == PW'(p))  loc[p] <= PW'(cmt_rd[0]);
        if (cmt_v[0] && cmt_stale[0] == PW'(p)) loc[p] <= PW'(32) + PW'(cidx0);
        if (cmt_v[1] && cmt_pdst[1] == PW'(p))  loc[p] <= PW'(cmt_rd[1]);
        if (cmt_v[1] && cmt_stale[1] == PW'(p)) loc[p] <= PW'(32) + PW'(cmt_v[0] ? cidx1 : cidx0);
      end
      if (a0) begin
        rec_rd[hidx0] <= f_rd[0]; rec_pdst[hidx0] <= pdst[0]; rec_stale[hidx0] <= stale[0];
      end
      if (a1) begin
        rec_rd[hidx1] <= f_rd[1]; rec_pdst[hidx1] <= pdst[1]; rec_stale[hidx1] <= stale[1];
      end
      for (int i = 0; i < CKN; i++) begin
        if (f_flush || f_release[i] || (ckh[i] - cpt) < ncm ||
            (f_ck_rest && (i == int'(f_ck_rest_id) || yt[i][f_ck_rest_id])))
          ck_v[i] <= 1'b0;
      end
      if (f_ck_save) begin
        ck_v[f_ck_save_id] <= 1'b1;
        for (int j = 0; j < CKN; j++) begin
          yt[f_ck_save_id][j] <= 1'b1;
          yt[j][f_ck_save_id] <= 1'b0;
        end
      end
    end
  end

  logic [31:0][PW-1:0] chain;
  logic stale_ok, p8_ok;
  logic [CKN-1:0] ck_eq;
  always_comb begin
    logic [31:0][PW-1:0] cur;
    logic [FW-1:0] s;
    cur = arat; stale_ok = 1'b1; p8_ok = 1'b1; ck_eq = '1;
    for (int o = 0; o <= FLN; o++) begin
      for (int i = 0; i < CKN; i++)
        if (ck_v[i] && ckm[i] == ptr_t'(o)) ck_eq[i] = (cur == dut_ck_rat(i));
      if (o < FLN && ptr_t'(o) < inflight) begin
        s = cpt[FW-1:0] + FW'(o);
        stale_ok = stale_ok && (rec_stale[s] == cur[rec_rd[s]]) && (rec_rd[s] != 5'd0);
        p8_ok    = p8_ok && (ring[s] == rec_pdst[s]);
        cur[rec_rd[s]] = rec_pdst[s];
      end
    end
    chain = cur;
  end

/********************************************************************\
 * @locroutine IPRVOOO | dut_ck_rat | Read a DUT checkpoint RAT
 *
 * @desc
 *  Copies the saved rename table of checkpoint i out of the DUT
 *  (hierarchical reference) into a packed array for comparison
 *  with the chain model.
 *
 * @parm int/in | i | Checkpoint slot index
 *
 * @rdesc Packed 32-entry RAT of checkpoint i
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
  function automatic logic [31:0][PW-1:0] dut_ck_rat(input int i);
    logic [31:0][PW-1:0] r;
    for (int k = 0; k < 32; k++) r[k] = dut.ck_rat_q[i][k];
    return r;
  endfunction

  /* Lemmas (P3, P8, L*) are asserted by default; with CFG_LEMMA_ASSUME they are assumed so P1, P2, P4-P7 are checked as consequences. */
`ifdef CFG_LEMMA_ASSUME
 `define LEM assume
`else
 `define LEM assert
`endif
  logic p1_ok, p2_ok, p4_ok, p5_ok, p6_ok, l_ord_ok, l_ckv_ok, l0_ok;
  always_comb begin
    logic [FW-1:0] off;
    /* NPHYS entries (32 ARAT + FLN ring), all in range and pairwise distinct <=> each register appears exactly once */
    logic [NPHYS-1:0][PW-1:0] all;
    all = {ring, arat};
    p1_ok = 1'b1;
    for (int i = 0; i < NPHYS; i++) begin
      if (int'(all[i]) >= NPHYS) p1_ok = 1'b0;
      for (int j = i + 1; j < NPHYS; j++) if (all[i] == all[j]) p1_ok = 1'b0;
    end
    p2_ok = (spec[0] == '0);
    l0_ok = 1'b1;
    for (int r = 0; r < 32; r++)
      if (int'(arat[r]) >= NPHYS || loc[arat[r]] != PW'(r)) l0_ok = 1'b0;
    for (int s = 0; s < FLN; s++)
      if (int'(ring[s]) >= NPHYS || loc[ring[s]] != PW'(32 + s)) l0_ok = 1'b0;
    for (int i = 0; i < 32; i++) begin
      if (int'(spec[i]) >= NPHYS) p2_ok = 1'b0;
      for (int j = i + 1; j < 32; j++) if (spec[i] == spec[j]) p2_ok = 1'b0;
    end
    p4_ok = 1'b1;
    for (int s = 0; s < FLN; s++) begin
      off = FW'(s) - head[FW-1:0];
      if (ptr_t'(off) < freec)
        for (int r = 0; r < 32; r++) if (spec[r] == ring[s]) p4_ok = 1'b0;
    end
    p5_ok = 1'b1;
    for (int r = 0; r < 32; r++) begin
      if (a0 && (spec[r] == pdst[0] || arat[r] == pdst[0])) p5_ok = 1'b0;
      if (a1 && (spec[r] == pdst[1] || arat[r] == pdst[1])) p5_ok = 1'b0;
    end
    if (a0 && a1 && pdst[0] == pdst[1]) p5_ok = 1'b0;
    p6_ok = (head != cpt) || (spec == arat);
    /* L3: valid checkpoints lie in [cpt, head] and are ordered by age */
    l_ckv_ok = 1'b1; l_ord_ok = 1'b1;
    for (int i = 0; i < CKN; i++) begin
      if (ck_v[i] && !((ckh[i] - cpt) <= inflight)) l_ckv_ok = 1'b0;
      for (int j = 0; j < CKN; j++) begin
        if (ck_v[i] && ck_v[j] && i != j && yt[i][j] && !((ckh[i] - cpt) >= (ckh[j] - cpt))) l_ord_ok = 1'b0;
        if (ck_v[i] && ck_v[j] && i != j && (yt[i][j] == yt[j][i])) l_ord_ok = 1'b0;
        for (int k = 0; k < CKN; k++)
          if (ck_v[i] && ck_v[j] && ck_v[k] && yt[i][j] && yt[j][k] && !yt[i][k]) l_ord_ok = 1'b0;
      end
    end
  end

  always @(posedge clk) begin
    if (!init_q) begin
`ifndef CFG_NO_P1
      P1_conservation:  assert (p1_ok);
`endif
`ifndef CFG_NO_P2
      P2_spec_injective: assert (p2_ok);
`endif
`ifndef CFG_NO_P3
      P3_range:         `LEM (inflight <= ptr_t'(FLN) && free_cnt == freec);
`endif
`ifndef CFG_NO_P4
      P4_no_use_after_free: assert (p4_ok);
`endif
`ifndef CFG_NO_P5
      P5_alloc_fresh:   assert (p5_ok);
`endif
`ifndef CFG_NO_P6
      P6_empty_spec_eq_arat: assert (p6_ok);
`endif
`ifndef CFG_NO_P7
      P7_after_flush:   assert (!flushed_q || (head == cpt && spec == arat));
`endif
`ifndef CFG_NO_P8
      P8_ring_slot_pdst: `LEM (p8_ok);
`endif
`ifndef CFG_NO_L0
      L0_loc_certificate: `LEM (l0_ok);
`endif
`ifndef CFG_NO_L1
      L1_chain:         `LEM (chain == spec);
      L1_stale_chain:   `LEM (stale_ok && arat[0] == '0);
`endif
`ifndef CFG_NO_L2
      L2_ck_rat:        `LEM (ck_eq == '1);
`endif
`ifndef CFG_NO_L3
      L3_ck_range:      `LEM (l_ckv_ok);
      L3_ck_order:      `LEM (l_ord_ok);
`endif
`ifdef CFG_COVER
      COV_save_with_alloc: cover (f_ck_save && a0);
      COV_rest_alive: cover (f_ck_rest && ncm != 0);
`endif
    end
  end
endmodule
