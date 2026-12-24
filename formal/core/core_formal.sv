/* MODULE NAME : core_formal.sv                                         */
/* PRODUCT(S)  : IP-RV-OOO                                              */
/*                                                                      */
/* MODULE DESCRIPTION :                                                 */
/*      Core-level bounded-model-checking harness for iprv_ooo_core     */
/*      with free memory responses constrained to the request/valid     */
/*      protocol.                                                       */
/*                                                                      */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                            */
/*      core_formal (module)                                            */
/*                                                                      */

/********************************************************************\
 * @locroutine IPRVOOO | core_formal | Core-level BMC wrapper
 *
 * @desc
 *  Instantiates iprv_ooo_core, releases reset after two cycles and
 *  leaves memory responses, interrupts and time free. Assumes a
 *  response is only returned for an outstanding request. Asserts
 *  after reset: the internal invariant monitor reports no error
 *  (C1), ROB occupancy and free-list count stay within range
 *  (C2, C3) and ROB occupancy equals tail minus head (C4).
 *
 * @parm logic/in        | clk         | Clock
 * @parm logic/in        | imem_rvalid | Instruction memory response valid
 * @parm logic/in        | imem_err    | Instruction memory error
 * @parm logic [63:0]/in | imem_rdata  | Instruction memory read data
 * @parm logic/in        | dmem_rvalid | Data memory response valid
 * @parm logic/in        | dmem_err    | Data memory error
 * @parm logic [63:0]/in | dmem_rdata  | Data memory read data
 * @parm logic/in        | irq_msip    | Machine software interrupt
 * @parm logic/in        | irq_mtip    | Machine timer interrupt
 * @parm logic/in        | irq_meip    | Machine external interrupt
 * @parm logic [63:0]/in | time_in     | Platform time value
 *
 * @rdesc None (properties only)
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote Core outputs are connected to internal signals only and
 *          used by the assertions.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module core_formal
  import iprv_types_pkg::*;
(
  input  logic        clk,
  input  logic        imem_rvalid,
  input  logic        imem_err,
  input  logic [63:0] imem_rdata,
  input  logic        dmem_rvalid,
  input  logic        dmem_err,
  input  logic [63:0] dmem_rdata,
  input  logic        irq_msip,
  input  logic        irq_mtip,
  input  logic        irq_meip,
  input  logic [63:0] time_in
);
  logic [1:0] rst_cnt = 2'd0;
  always_ff @(posedge clk) if (rst_cnt != 2'd3) rst_cnt <= rst_cnt + 2'd1;
  wire rst_n = (rst_cnt >= 2'd2);

  logic        imem_req, dmem_req, dmem_we, wfi, t0v, t0st, t1v, ttrap;
  logic [63:0] imem_addr, dmem_addr, dmem_wdata, t0pc, t0rv, t0sa, t0sd, t1pc, t1rv, tc, ttv;
  logic [1:0]  dmem_size, t0ss;
  logic [31:0] t0i, t1i, pb, pm, pf, pr;
  logic [4:0]  t0rd, t1rd;
  logic [7:0]  chk_err;
  logic [RW:0] rob_cnt;
  logic [FW:0] free_cnt;

  iprv_ooo_core dut (
    .clk_i(clk), .rst_ni(rst_n),
    .imem_req_o(imem_req), .imem_addr_o(imem_addr), .imem_rvalid_i(imem_rvalid), .imem_err_i(imem_err), .imem_rdata_i(imem_rdata),
    .dmem_req_o(dmem_req), .dmem_we_o(dmem_we), .dmem_addr_o(dmem_addr), .dmem_size_o(dmem_size), .dmem_wdata_o(dmem_wdata),
    .dmem_rvalid_i(dmem_rvalid), .dmem_err_i(dmem_err), .dmem_rdata_i(dmem_rdata),
    .irq_msip_i(irq_msip), .irq_mtip_i(irq_mtip), .irq_meip_i(irq_meip), .time_i(time_in), .wfi_sleeping_o(wfi),
    .trace0_valid_o(t0v), .trace0_pc_o(t0pc), .trace0_insn_o(t0i), .trace0_rd_o(t0rd), .trace0_rdval_o(t0rv),
    .trace0_st_o(t0st), .trace0_st_addr_o(t0sa), .trace0_st_data_o(t0sd), .trace0_st_size_o(t0ss),
    .trace1_valid_o(t1v), .trace1_pc_o(t1pc), .trace1_insn_o(t1i), .trace1_rd_o(t1rd), .trace1_rdval_o(t1rv),
    .trace_trap_o(ttrap), .trace_cause_o(tc), .trace_tval_o(ttv),
    .perf_br_o(pb), .perf_mp_o(pm), .perf_fwd_o(pf), .perf_replay_o(pr),
    .chk_err_o(chk_err), .rob_cnt_o(rob_cnt), .free_cnt_o(free_cnt)
  );

  always @(posedge clk) begin
    assume (!imem_rvalid || imem_req);   /* a response only to an outstanding request */
    assume (!dmem_rvalid || dmem_req);
    if (rst_n) begin
      C1_chk_err_zero:   assert (chk_err == 8'd0);
      C2_rob_cnt_range:  assert (rob_cnt <= (RW+1)'(ROB_N));
      C3_free_cnt_range: assert (free_cnt <= (FW+1)'(FLN));
      C4_rob_ptr_consistent: assert (dut.rob_cnt == (dut.rob_tail_q - dut.rob_head_q) && dut.rob_cnt <= (RW+1)'(ROB_N));
    end
  end
endmodule
