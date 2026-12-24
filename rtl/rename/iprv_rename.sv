/* MODULE NAME : iprv_rename.sv                                       */
/* PRODUCT(S)  : IP-RV-OOO                                            */
/*                                                                    */
/* MODULE DESCRIPTION :                                               */
/*      Register rename: speculative RAT, architectural RAT and the   */
/*      physical-register free list, with branch checkpoints.         */
/*                                                                    */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                          */
/*      iprv_rename                                                   */
/*                                                                    */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_rename | Two-wide register rename with free-list ring
 *
 * @desc
 *  Maintains the speculative RAT, the architectural RAT (ARAT) and a
 *  ring of FLN = NPHYS-32 slots holding exactly the non-architectural
 *  physical registers (free + in-flight destinations). Pointers carry a
 *  wrap bit (FW+1 bits): head_q is the next slot to allocate (advances
 *  at rename), cpt_q is the oldest uncommitted slot (advances at
 *  commit). Free registers are slots [head, cpt+FLN); in-flight
 *  destinations are slots [cpt, head). At commit the stale mapping is
 *  written into the slot of the register that just became
 *  architectural, keeping the ring size at FLN. Flush sets head to cpt
 *  (after the commits of the same cycle), returning all uncommitted
 *  allocations at once. A mispredict restores the speculative RAT and
 *  head from the branch's checkpoint; the squashed allocations are the
 *  slots [ck_head, head).
 *
 * @parm input  | clk_i                | Clock
 *       input  | rst_ni               | Active-low synchronous reset
 *       input  | flush_i              | Full pipeline flush
 *       input  | ck_save_i            | Save post-group state into checkpoint ck_save_id_i
 *       input  | ck_save_id_i [CKW-1:0] | Checkpoint slot to save
 *       input  | ck_rest_i            | Restore checkpoint ck_rest_id_i (mispredict)
 *       input  | ck_rest_id_i [CKW-1:0] | Checkpoint slot to restore
 *       input  | req_v_i [1:0]        | Rename slot valid
 *       input  | rd_i [1:0][4:0]      | Destination architectural registers
 *       input  | rs1_i [1:0][4:0]     | Source 1 architectural registers
 *       input  | rs2_i [1:0][4:0]     | Source 2 architectural registers
 *       input  | dst_i [1:0]          | Slot writes a destination
 *       input  | cmt_v_i [1:0]        | Commit slot has a destination to retire
 *       input  | cmt_rd_i [1:0][4:0]  | Committing architectural destinations
 *       input  | cmt_pdst_i [1:0][PW-1:0]  | Committing physical destinations
 *       input  | cmt_stale_i [1:0][PW-1:0] | Stale mappings released by commit
 *       output | ps1_o, ps2_o [1:0][PW-1:0] | Renamed source physical registers
 *       output | pdst_o [1:0][PW-1:0] | Allocated destination (0 when no destination)
 *       output | stale_o [1:0][PW-1:0] | Previous mapping of the destination
 *       output | free_cnt_o [FW:0]    | Number of free physical registers
 *       output | spec_rat_o, arat_o [31:0][PW-1:0] | RAT contents for checks/observation
 *       output | ring_o [FLN-1:0][PW-1:0] | Free-list ring contents
 *       output | head_o, cpt_o [FW:0] | Free-list pointers
 *
 * @rdesc Renamed operands, allocated destinations, stale mappings and
 *        observation of the rename state.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote Slot 1 sees slot 0's allocation (bypass). Callers must not
 *          request more allocations than free_cnt_o permits.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module iprv_rename
  import iprv_types_pkg::*;
(
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        flush_i,

  input  logic        ck_save_i,
  input  logic [CKW-1:0] ck_save_id_i,
  input  logic        ck_rest_i,
  input  logic [CKW-1:0] ck_rest_id_i,

  input  logic [1:0]            req_v_i,
  input  logic [1:0][4:0]       rd_i,
  input  logic [1:0][4:0]       rs1_i,
  input  logic [1:0][4:0]       rs2_i,
  input  logic [1:0]            dst_i,
  output logic [1:0][PW-1:0]    ps1_o,
  output logic [1:0][PW-1:0]    ps2_o,
  output logic [1:0][PW-1:0]    pdst_o,
  output logic [1:0][PW-1:0]    stale_o,
  output logic [FW:0]            free_cnt_o,

  input  logic [1:0]            cmt_v_i,
  input  logic [1:0][4:0]       cmt_rd_i,
  input  logic [1:0][PW-1:0]    cmt_pdst_i,
  input  logic [1:0][PW-1:0]    cmt_stale_i,

  output logic [31:0][PW-1:0]   spec_rat_o,
  output logic [31:0][PW-1:0]   arat_o,
  output logic [FLN-1:0][PW-1:0]  ring_o,
  output logic [FW:0]            head_o,
  output logic [FW:0]            cpt_o
);

  logic [PW-1:0] spec_q [32];
  logic [PW-1:0] arat_q [32];
  logic [PW-1:0] ring_q [FLN];
  logic [FW:0]    head_q, cpt_q;
  logic [PW-1:0] ck_rat_q [CKN][32];
  logic [FW:0]    ck_head_q [CKN];

  logic [FW:0] free_cnt_w;
  assign free_cnt_w = cpt_q + (FW+1)'(FLN) - head_q;
  assign free_cnt_o = free_cnt_w;

  logic a0, a1;
  assign a0 = req_v_i[0] && dst_i[0];
  assign a1 = req_v_i[1] && dst_i[1];

  logic [PW-1:0] np0, np1;
  assign np0 = ring_q[head_q[FW-1:0]];
  assign np1 = a0 ? ring_q[(FW)'(head_q[FW-1:0] + FW'(1))] : ring_q[head_q[FW-1:0]];

  logic [PW-1:0] nxt_q [32];
  always_comb begin
    for (int i = 0; i < 32; i++) nxt_q[i] = spec_q[i];
    if (a0) nxt_q[rd_i[0]] = np0;
    if (a1) nxt_q[rd_i[1]] = np1;
  end

  assign pdst_o[0] = dst_i[0] ? np0 : '0;
  assign pdst_o[1] = dst_i[1] ? np1 : '0;

  always_comb begin
    ps1_o[0]   = (rs1_i[0] == 5'd0) ? '0 : spec_q[rs1_i[0]];
    ps2_o[0]   = (rs2_i[0] == 5'd0) ? '0 : spec_q[rs2_i[0]];
    stale_o[0] = spec_q[rd_i[0]];
    ps1_o[1]   = (rs1_i[1] == 5'd0) ? '0 : ((a0 && rs1_i[1] == rd_i[0]) ? np0 : spec_q[rs1_i[1]]);
    ps2_o[1]   = (rs2_i[1] == 5'd0) ? '0 : ((a0 && rs2_i[1] == rd_i[0]) ? np0 : spec_q[rs2_i[1]]);
    stale_o[1] = (a0 && rd_i[1] == rd_i[0]) ? np0 : spec_q[rd_i[1]];
  end

  logic [1:0] c_dst;
  assign c_dst[0] = cmt_v_i[0];
  assign c_dst[1] = cmt_v_i[1];

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      for (int i = 0; i < 32; i++) begin
        spec_q[i] <= PW'(i);
        arat_q[i] <= PW'(i);
      end
      for (int i = 0; i < FLN; i++) ring_q[i] <= PW'(32 + i);
      head_q <= '0;
      cpt_q  <= '0;
    end else begin
      for (int i = 0; i < 32; i++) spec_q[i] <= nxt_q[i];
      head_q <= head_q + (FW+1)'(a0) + (FW+1)'(a1);
      if (ck_save_i) begin
        for (int i = 0; i < 32; i++) ck_rat_q[ck_save_id_i][i] <= nxt_q[i];
        ck_head_q[ck_save_id_i] <= head_q + (FW+1)'(a0) + (FW+1)'(a1);
      end
      if (ck_rest_i) begin
        for (int i = 0; i < 32; i++) spec_q[i] <= ck_rat_q[ck_rest_id_i][i];
        head_q <= ck_head_q[ck_rest_id_i];
      end

      if (c_dst[0]) begin
        arat_q[cmt_rd_i[0]] <= cmt_pdst_i[0];
        ring_q[cpt_q[FW-1:0]]  <= cmt_stale_i[0];
      end
      if (c_dst[1]) begin
        arat_q[cmt_rd_i[1]] <= cmt_pdst_i[1];
        ring_q[c_dst[0] ? (FW)'(cpt_q[FW-1:0] + FW'(1)) : cpt_q[FW-1:0]] <= cmt_stale_i[1];
      end
      cpt_q <= cpt_q + (FW+1)'(c_dst[0]) + (FW+1)'(c_dst[1]);

      /* Flush may coincide with a commit: use the post-commit state. */
      if (flush_i) begin
        for (int i = 0; i < 32; i++) spec_q[i] <= arat_q[i];
        if (c_dst[0]) spec_q[cmt_rd_i[0]] <= cmt_pdst_i[0];
        if (c_dst[1]) spec_q[cmt_rd_i[1]] <= cmt_pdst_i[1];
        head_q <= cpt_q + (FW+1)'(c_dst[0]) + (FW+1)'(c_dst[1]);
      end
    end
  end

  always_comb begin
    for (int i = 0; i < 32; i++) begin
      spec_rat_o[i] = spec_q[i];
      arat_o[i]     = arat_q[i];
    end
    for (int i = 0; i < FLN; i++) ring_o[i] = ring_q[i];
  end
  assign head_o = head_q;
  assign cpt_o  = cpt_q;

endmodule
