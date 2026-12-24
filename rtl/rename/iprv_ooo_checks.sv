/* MODULE NAME : iprv_ooo_checks.sv                                   */
/* PRODUCT(S)  : IP-RV-OOO                                            */
/*                                                                    */
/* MODULE DESCRIPTION :                                               */
/*      Sticky structural invariant checks for the rename / ROB /     */
/*      free-list state, usable in simulation and formal.             */
/*                                                                    */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                          */
/*      iprv_ooo_checks                                               */
/*                                                                    */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_ooo_checks | Rename/ROB/free-list invariant checker
 *
 * @desc
 *  Evaluates structural invariants of the rename state every cycle and
 *  accumulates violations into a sticky error vector. Error bits:
 *   0 physical register conservation: each register is in exactly one
 *     of {ARAT, free-list ring}
 *   1 speculative RAT maps two architectural registers to the same
 *     physical register (or x0 is remapped)
 *   2 in-flight destination count differs from ROB entries owning a
 *     destination (ring/ROB disagreement)
 *   3 ROB occupancy out of range
 *   4 ROB empty but speculative RAT != ARAT or free count != FLN
 *     (physical-register leak)
 *   5 a not-done ROB entry was committed
 *   6 free count out of range
 *   7 speculative RAT maps a register that is on the free list
 *     (use-after-free after a mispredict rollback)
 *
 * @parm input  | clk_i            | Clock
 *       input  | rst_ni           | Active-low synchronous reset; clears err_o
 *       input  | spec_rat_i       | Speculative RAT, 32 x PW
 *       input  | arat_i           | Architectural RAT, 32 x PW
 *       input  | ring_i           | Free-list ring contents, FLN x PW
 *       input  | head_i           | Free-list allocate pointer (FW+1 bits)
 *       input  | cpt_i            | Free-list commit pointer (FW+1 bits)
 *       input  | free_cnt_i       | Number of free physical registers
 *       input  | rob_cnt_i        | ROB occupancy
 *       input  | rob_dst_cnt_i    | ROB entries that own a destination
 *       input  | commit_notdone_i | A commit occurred on a not-done entry
 *       output | err_o [7:0]      | Sticky error bits
 *
 * @rdesc err_o holds the OR of all violations seen since reset.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote Checks are purely combinational on the sampled state; only
 *          err_o is registered.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module iprv_ooo_checks
  import iprv_types_pkg::*;
(
  input  logic                  clk_i,
  input  logic                  rst_ni,
  input  logic [31:0][PW-1:0]   spec_rat_i,
  input  logic [31:0][PW-1:0]   arat_i,
  input  logic [FLN-1:0][PW-1:0]  ring_i,
  input  logic [FW:0]            head_i,
  input  logic [FW:0]            cpt_i,
  input  logic [FW:0]            free_cnt_i,
  input  logic [RW:0]            rob_cnt_i,
  input  logic [RW:0]            rob_dst_cnt_i,
  input  logic                  commit_notdone_i,
  output logic [7:0]            err_o
);

  logic [7:0] now;

  always_comb begin
    logic [1:0] seen [NPHYS];
    logic [1:0] sseen [NPHYS];
    logic       bad0, bad1, eq;
    for (int p = 0; p < NPHYS; p++) begin seen[p] = 2'd0; sseen[p] = 2'd0; end
    for (int r = 0; r < 32; r++) begin
      if (int'(arat_i[r]) < NPHYS && seen[arat_i[r]] != 2'd3) seen[arat_i[r]] = seen[arat_i[r]] + 2'd1;
      if (int'(spec_rat_i[r]) < NPHYS && sseen[spec_rat_i[r]] != 2'd3) sseen[spec_rat_i[r]] = sseen[spec_rat_i[r]] + 2'd1;
    end
    for (int s = 0; s < FLN; s++) begin
      if (int'(ring_i[s]) < NPHYS && seen[ring_i[s]] != 2'd3) seen[ring_i[s]] = seen[ring_i[s]] + 2'd1;
    end
    bad0 = 1'b0;
    bad1 = 1'b0;
    for (int p = 0; p < NPHYS; p++) begin
      if (seen[p] != 2'd1)  bad0 = 1'b1;
      if (sseen[p] > 2'd1)  bad1 = 1'b1;
    end
    for (int r = 0; r < 32; r++) begin
      if (int'(arat_i[r]) >= NPHYS || int'(ring_i[r]) >= NPHYS) bad0 = 1'b1;
    end
    if (spec_rat_i[0] != '0) bad1 = 1'b1;
    eq = 1'b1;
    for (int r = 0; r < 32; r++) if (spec_rat_i[r] != arat_i[r]) eq = 1'b0;

    begin : uaf
      logic fr [NPHYS];
      for (int p = 0; p < NPHYS; p++) fr[p] = 1'b0;
      for (int k = 0; k < FLN; k++)
        if (k < int'(free_cnt_i) && int'(ring_i[(FW)'(head_i[FW-1:0] + (FW)'(k))]) < NPHYS) fr[ring_i[(FW)'(head_i[FW-1:0] + (FW)'(k))]] = 1'b1;
      now[7] = 1'b0;
      for (int r = 0; r < 32; r++) if (int'(spec_rat_i[r]) < NPHYS && fr[spec_rat_i[r]]) now[7] = 1'b1;
    end

    now[0] = bad0;
    now[1] = bad1;
    now[2] = (int'((FW+1)'(head_i - cpt_i)) != int'(rob_dst_cnt_i));
    now[3] = (int'(rob_cnt_i) > ROB_N);
    now[4] = (rob_cnt_i == '0) && (!eq || int'(free_cnt_i) != FLN);
    now[5] = commit_notdone_i;
    now[6] = (int'(free_cnt_i) > FLN);
  end

  always_ff @(posedge clk_i) begin
    if (!rst_ni) err_o <= '0;
    else         err_o <= err_o | now;
  end

endmodule
