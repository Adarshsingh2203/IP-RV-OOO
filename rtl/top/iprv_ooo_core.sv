/* MODULE NAME : iprv_ooo_core.sv                                       */
/* PRODUCT(S)  : IP-RV-OOO                                              */
/*                                                                      */
/* MODULE DESCRIPTION :                                                 */
/*      Out-of-order RV64 core top level: frontend, rename, issue       */
/*      queues, execute, branch speculation with rename checkpoints,    */
/*      in-order commit, CSR/serial execution and retire trace.         */
/*                                                                      */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                            */
/*      iprv_ooo_core (module)                                          */
/*      wk_hit (function)                                               */
/*      misaligned (function)                                           */
/*      raise (task)                                                    */
/*                                                                      */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_ooo_core | Out-of-order core top level
 *
 * @desc
 *  Conditional branches and JALR are predicted in the frontend and
 *  each owns a rename checkpoint; JAL is resolved at predecode and
 *  needs none. A mispredict detected at execute squashes everything
 *  younger than the branch (by ROB age) and restores the speculative
 *  RAT and free-list head from the checkpoint. MRET, FENCE.I, traps
 *  and interrupts flush the whole machine at commit, recovering the
 *  rename state from the architectural RAT and the commit pointer.
 *  Atomics, CSR and system ops execute in order at the ROB head;
 *  ordinary loads/stores go through the AGU and the LSU.
 *
 * @parm parameter | RESET_PC | Reset program counter
 * @parm parameter | HARTID | Value returned by the hart-id CSR
 * @parm input  | clk_i, rst_ni | Clock and active-low reset
 * @parm output | imem_req_o, imem_addr_o[63:0] | Instruction fetch
 *                request and address
 * @parm input  | imem_rvalid_i, imem_err_i, imem_rdata_i[63:0] |
 *                Instruction fetch response valid, error and data
 * @parm output | dmem_req_o, dmem_we_o, dmem_addr_o[63:0],
 *                dmem_size_o[1:0], dmem_wdata_o[63:0] | Data memory
 *                request, write enable, address, size and write data
 * @parm input  | dmem_rvalid_i, dmem_err_i, dmem_rdata_i[63:0] |
 *                Data memory response valid, error and read data
 * @parm input  | irq_msip_i, irq_mtip_i, irq_meip_i | Machine
 *                software, timer and external interrupt requests
 * @parm input  | time_i[63:0] | Time counter value for the time CSR
 * @parm output | wfi_sleeping_o | High while the core waits in WFI
 * @parm output | trace0_*_o, trace1_*_o | Retire trace of commit
 *                channels 0 and 1 (valid, pc, insn, rd, rd value;
 *                channel 0 also carries store address/data/size)
 * @parm output | trace_trap_o, trace_cause_o[63:0], trace_tval_o[63:0]
 *                | Trap retire flag, cause and trap value
 * @parm output | perf_br_o, perf_mp_o, perf_fwd_o, perf_replay_o
 *                [31:0] | Counters: committed branches/JALR,
 *                mispredicts, store-to-load forwards, memory-order
 *                replays
 * @parm output | chk_err_o[7:0] | Invariant check error flags
 * @parm output | rob_cnt_o[RW:0], free_cnt_o[FW:0] | ROB occupancy
 *                and free physical register count
 *
 * @rdesc Outputs are the memory interfaces, retire trace and
 *        observability counters described above.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote Predictor training updates may be registered (UPD_REG)
 *          to keep commit off the predictor tables.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module iprv_ooo_core
  import iprv_pkg::*;
  import iprv_types_pkg::*;
#(
  parameter logic [63:0] RESET_PC = 64'h0000_0000_8000_0000,
  parameter logic [63:0] HARTID   = 64'd0
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  output logic        imem_req_o,
  output logic [63:0] imem_addr_o,
  input  logic        imem_rvalid_i,
  input  logic        imem_err_i,
  input  logic [63:0] imem_rdata_i,

  output logic        dmem_req_o,
  output logic        dmem_we_o,
  output logic [63:0] dmem_addr_o,
  output logic [1:0]  dmem_size_o,
  output logic [63:0] dmem_wdata_o,
  input  logic        dmem_rvalid_i,
  input  logic        dmem_err_i,
  input  logic [63:0] dmem_rdata_i,

  input  logic        irq_msip_i,
  input  logic        irq_mtip_i,
  input  logic        irq_meip_i,
  input  logic [63:0] time_i,
  output logic        wfi_sleeping_o,

  /* Retire trace (two commit channels; program order = channel 0 then channel 1) */
  output logic        trace0_valid_o,
  output logic [63:0] trace0_pc_o,
  output logic [31:0] trace0_insn_o,
  output logic [4:0]  trace0_rd_o,
  output logic [63:0] trace0_rdval_o,
  output logic        trace0_st_o,
  output logic [63:0] trace0_st_addr_o,
  output logic [63:0] trace0_st_data_o,
  output logic [1:0]  trace0_st_size_o,
  output logic        trace1_valid_o,
  output logic [63:0] trace1_pc_o,
  output logic [31:0] trace1_insn_o,
  output logic [4:0]  trace1_rd_o,
  output logic [63:0] trace1_rdval_o,
  output logic        trace_trap_o,
  output logic [63:0] trace_cause_o,
  output logic [63:0] trace_tval_o,

  /* Observability */
  output logic [31:0] perf_br_o,
  output logic [31:0] perf_mp_o,
  output logic [31:0] perf_fwd_o,
  output logic [31:0] perf_replay_o,
  output logic [7:0]  chk_err_o,
  output logic [RW:0]  rob_cnt_o,
  output logic [FW:0]  free_cnt_o
);

  /* Frontend */
  logic [1:0]  dq_v;
  dq_ent_t     dq [2];
  logic [1:0]  dq_take;
  logic [63:0] fe_next_pc;
  logic        fe_redirect;
  logic [63:0] fe_redirect_pc;
  logic        mp, upd_v, upd_jalr;
  logic [GH-1:0] rec_hist;
  logic [63:0] upd_pc;
  logic [CKW-1:0] ckx;
  logic [CKW:0] ck_head_q, ck_tail_q;
  logic [63:0] ck_npc_q [CKN];
  logic [GH-1:0] ck_hist_q [CKN];
  logic [2:0]  ck_ras_q [CKN];
  logic        ck_act_t_q [CKN];
  logic [63:0] ck_act_tgt_q [CKN];

  /* Predictor training is not architectural: register the commit-time update bundle so the
     commit decision does not fan into the BPU tables. */
  logic          upd_v_q, upd_jalr_q, upd_taken_q;
  logic [63:0]   upd_pc_q, upd_tgt_q;
  logic [GH-1:0] upd_hist_q;
  always_ff @(posedge clk_i) begin
    upd_v_q <= rst_ni && upd_v;
  end
  always_ff @(posedge clk_i) begin
    upd_jalr_q  <= upd_jalr;
    upd_pc_q    <= upd_pc;
    upd_hist_q  <= ck_hist_q[ck_tail_q[CKW-1:0]];
    upd_taken_q <= ck_act_t_q[ck_tail_q[CKW-1:0]];
    upd_tgt_q   <= ck_act_tgt_q[ck_tail_q[CKW-1:0]];
  end

  logic          upd_v_f, upd_jalr_f, upd_taken_f;
  logic [63:0]   upd_pc_f, upd_tgt_f;
  logic [GH-1:0] upd_hist_f;
  assign upd_v_f     = UPD_REG ? upd_v_q     : upd_v;
  assign upd_jalr_f  = UPD_REG ? upd_jalr_q  : upd_jalr;
  assign upd_pc_f    = UPD_REG ? upd_pc_q    : upd_pc;
  assign upd_hist_f  = UPD_REG ? upd_hist_q  : ck_hist_q[ck_tail_q[CKW-1:0]];
  assign upd_taken_f = UPD_REG ? upd_taken_q : ck_act_t_q[ck_tail_q[CKW-1:0]];
  assign upd_tgt_f   = UPD_REG ? upd_tgt_q   : ck_act_tgt_q[ck_tail_q[CKW-1:0]];

  iprv_frontend #(.RESET_PC(RESET_PC)) u_fe (
    .clk_i, .rst_ni,
    .imem_req_o, .imem_addr_o, .imem_rvalid_i, .imem_err_i, .imem_rdata_i,
    .redirect_i(fe_redirect), .redirect_pc_i(fe_redirect_pc),
    .rec_v_i(mp), .rec_hist_i(rec_hist), .rec_ras_i(ck_ras_q[ckx]),
    .upd_v_i(upd_v_f), .upd_jalr_i(upd_jalr_f), .upd_pc_i(upd_pc_f), .upd_hist_i(upd_hist_f),
    .upd_taken_i(upd_taken_f), .upd_tgt_i(upd_tgt_f),
    .dq_v_o(dq_v), .dq_o(dq), .dq_take_i(dq_take), .next_pc_o(fe_next_pc)
  );

  /* ROB */
  rob_ent_t      rob_q [ROB_N];
  logic [ROB_N-1:0] done_q;
  logic [RW:0]   rob_head_q, rob_tail_q;
  logic [RW:0]   rob_cnt;
  assign rob_cnt   = rob_tail_q - rob_head_q;
  assign rob_cnt_o = rob_cnt;

  /* Physical register file / ready table */
  logic [63:0]   prf_q [NPHYS];
  logic [NPHYS-1:0] rdy_q;

  /* Issue queues */
  iq_ent_t       ii [IQI_N];
  logic [IQI_N-1:0] ii_v;
  iq_ent_t       im [IQM_N];
  logic [IQM_N-1:0] im_v;

  /* Execute stage registers (2 integer ports) */
  logic [1:0]    iss_v_q;
  iq_ent_t       iss_q [2];
  logic [1:0]    wbq_v;
  logic [RW-1:0] wbq_rob [2];
  logic [PW-1:0] wbq_pdst [2];
  logic [63:0]   wbq_data [2];

  /* MUL/DIV */
  logic          md_busy_q, md_iss_v_q, md_kill_q;
  iq_ent_t       md_ent_q;

  logic [CKW:0]  ck_cnt;
  assign ck_cnt = ck_head_q - ck_tail_q;

  /* Address-generation queue (loads/stores), one AGU port */
  iq_ent_t       ia [IQA_N];
  logic [IQA_N-1:0] ia_v;
  logic          ag_v_q;
  iq_ent_t       ag_q;

  /* LSU interface nets */
  logic [3:0]    lq_free, sq_free;
  logic [2:0]    lq_tail_id, sq_tail_id;
  logic [1:0]    lsu_dn_v;
  logic [1:0][RW-1:0] lsu_dn_rob;
  logic          lsu_wb_v;
  logic [PW-1:0] lsu_wb_pdst;
  logic [63:0]   lsu_wb_data;
  logic [1:0]    lq_viol, lq_exc;
  logic          lq_hd_acc, sq_hd_exc, sq_hd_acc, lsu_st_ok, lsu_st_active, lsu_busy;
  logic [63:0]   lq_hd_addr, sq_hd_addr, sq_hd_data;
  logic [1:0]    sq_hd_size;
  logic          lsu_req, lsu_we;
  logic [63:0]   lsu_addr, lsu_wdata;
  logic [1:0]    lsu_size;
  logic          ser_busy;

  /* Wakeup tags: 0,1 = integer select, 2 = MD done, 3 = serial finish */
  logic [3:0]    wk_v;
  logic [PW-1:0] wk_tag [4];

/********************************************************************\
 * @locroutine IPRVOOO | wk_hit | Wakeup tag match
 *
 * @desc
 *  Returns true when physical register ps matches any of the four
 *  wakeup tags whose valid bit is set.
 *
 * @parm input logic [PW-1:0] | ps | Physical register to look up
 *       input logic [3:0]    | v  | Valid bit of each wakeup tag
 *       input logic [PW-1:0] | t0 | Wakeup tag 0 (integer port 0)
 *       input logic [PW-1:0] | t1 | Wakeup tag 1 (integer port 1)
 *       input logic [PW-1:0] | t2 | Wakeup tag 2 (MUL/DIV done)
 *       input logic [PW-1:0] | t3 | Wakeup tag 3 (serial finish)
 *
 * @rdesc 1 if ps is being woken by any valid tag, else 0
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
  function automatic logic wk_hit(input logic [PW-1:0] ps, input logic [3:0] v, input logic [PW-1:0] t0,
                                  input logic [PW-1:0] t1, input logic [PW-1:0] t2, input logic [PW-1:0] t3);
    return (v[0] && t0 == ps) || (v[1] && t1 == ps) || (v[2] && t2 == ps) || (v[3] && t3 == ps);
  endfunction

  /* Rename */
  logic [1:0]          rn_req_v;
  logic [1:0][4:0]     rn_rd, rn_rs1, rn_rs2;
  logic [1:0]          rn_dst;
  logic [1:0][PW-1:0]  rn_ps1, rn_ps2, rn_pdst, rn_stale;
  logic [FW:0]         free_cnt;
  logic [1:0]          cmt_dst_v;
  logic [1:0][4:0]     cmt_rd;
  logic [1:0][PW-1:0]  cmt_pdst, cmt_stale;
  logic [31:0][PW-1:0] spec_rat, arat;
  logic [FLN-1:0][PW-1:0] ring;
  logic [FW:0]         fl_head, fl_cpt;
  logic                flush, ck_save;

  assign free_cnt_o = free_cnt;

  iprv_rename u_rn (
    .clk_i, .rst_ni, .flush_i(flush),
    .ck_save_i(ck_save), .ck_save_id_i(ck_head_q[CKW-1:0]), .ck_rest_i(mp), .ck_rest_id_i(ckx),
    .req_v_i(rn_req_v), .rd_i(rn_rd), .rs1_i(rn_rs1), .rs2_i(rn_rs2), .dst_i(rn_dst),
    .ps1_o(rn_ps1), .ps2_o(rn_ps2), .pdst_o(rn_pdst), .stale_o(rn_stale), .free_cnt_o(free_cnt),
    .cmt_v_i(cmt_dst_v), .cmt_rd_i(cmt_rd), .cmt_pdst_i(cmt_pdst), .cmt_stale_i(cmt_stale),
    .spec_rat_o(spec_rat), .arat_o(arat), .ring_o(ring), .head_o(fl_head), .cpt_o(fl_cpt)
  );

  /* Decode and dispatch */
  fu_e         d_fu [2];
  alu_op_e     d_aop [2];
  logic [1:0]  d_aw, d_uimm, d_wr;
  logic [63:0] d_imm [2];
  logic [1:0]  d_exc, d_int, d_md, d_br, d_dst, d_n1, d_n2, d_ld, d_st, d_agu, d_ser;
  rob_kind_e   d_kind [2];
  logic [63:0] d_rawtv [2];

  for (genvar s = 0; s < 2; s++) begin : g_dec
    iprv_decode u_dec (.insn_i(dq[s].insn), .fu_o(d_fu[s]), .alu_op_o(d_aop[s]), .alu_w_o(d_aw[s]),
                       .use_imm_o(d_uimm[s]), .wr_rd_o(d_wr[s]), .imm_o(d_imm[s]));
    assign d_rawtv[s] = dq[s].is_c ? {48'b0, dq[s].raw[15:0]} : {32'b0, dq[s].raw};
    always_comb begin
      logic plain;
      d_exc[s] = dq[s].fault || dq[s].cill || (d_fu[s] == FU_ILL);
      plain = (d_fu[s] == FU_ALU) || (d_fu[s] == FU_LUI) || (d_fu[s] == FU_AUIPC) || (d_fu[s] == FU_JAL) ||
              (d_fu[s] == FU_JALR) || (d_fu[s] == FU_BRANCH) || (d_fu[s] == FU_MUL) || (d_fu[s] == FU_DIV);
      d_ld[s]   = !d_exc[s] && (d_fu[s] == FU_LOAD);
      d_st[s]   = !d_exc[s] && (d_fu[s] == FU_STORE);
      d_agu[s]  = d_ld[s] || d_st[s];
      d_ser[s]  = !d_exc[s] && !plain && !d_agu[s];
      d_kind[s] = d_exc[s] ? K_EXC : (plain ? K_PLAIN : (d_ld[s] ? K_LOAD : (d_st[s] ? K_STORE : K_SERIAL)));
      d_md[s]   = !d_exc[s] && ((d_fu[s] == FU_MUL) || (d_fu[s] == FU_DIV));
      d_int[s]  = !d_exc[s] && plain && !d_md[s];
      d_br[s]   = !d_exc[s] && ((d_fu[s] == FU_BRANCH) || (d_fu[s] == FU_JALR));
      d_dst[s]  = !d_exc[s] && d_wr[s] && (dq[s].insn[11:7] != 5'd0);
      d_n1[s]   = d_int[s] && ((d_fu[s] == FU_ALU) || (d_fu[s] == FU_JALR) || (d_fu[s] == FU_BRANCH));
      d_n1[s]   = d_n1[s] || d_md[s] || d_agu[s];
      d_n2[s]   = (d_int[s] && (((d_fu[s] == FU_ALU) && !d_uimm[s]) || (d_fu[s] == FU_BRANCH))) || d_md[s] || d_st[s];
    end
  end

  /* issue queue free-slot search */
  localparam int IIW = $clog2(IQI_N);
  localparam int MIW = $clog2(IQM_N);
  localparam int AIW = $clog2(IQA_N);
  logic [IIW-1:0] fa_i, fb_i;
  logic [MIW-1:0] fa_m, fb_m;
  logic [5:0] ifree;
  logic [5:0] mfree;
  always_comb begin
    logic av, bv;
    ifree = '0; fa_i = '0; fb_i = '0; av = 1'b0; bv = 1'b0;
    for (int i = 0; i < IQI_N; i++) begin
      if (!ii_v[i]) begin
        ifree = ifree + 6'd1;
        if (!av) begin fa_i = IIW'(i); av = 1'b1; end
        else if (!bv) begin fb_i = IIW'(i); bv = 1'b1; end
      end
    end
  end
  always_comb begin
    logic av, bv;
    mfree = '0; fa_m = '0; fb_m = '0; av = 1'b0; bv = 1'b0;
    for (int i = 0; i < IQM_N; i++) begin
      if (!im_v[i]) begin
        mfree = mfree + 6'd1;
        if (!av) begin fa_m = MIW'(i); av = 1'b1; end
        else if (!bv) begin fb_m = MIW'(i); bv = 1'b1; end
      end
    end
  end

  logic [1:0] disp_ok;
  logic [2:0] ni, nm;
  logic [3:0] na, nl, ns_;
  logic [5:0] afree;
  logic [AIW-1:0] fa_a, fb_a;
  always_comb begin
    logic av, bv;
    afree = '0; fa_a = '0; fb_a = '0; av = 1'b0; bv = 1'b0;
    for (int i = 0; i < IQA_N; i++) begin
      if (!ia_v[i]) begin
        afree = afree + 6'd1;
        if (!av) begin fa_a = AIW'(i); av = 1'b1; end
        else if (!bv) begin fb_a = AIW'(i); bv = 1'b1; end
      end
    end
  end
  /* a serial uop (CSR/AMO/system) in flight blocks younger memory uops: it runs at the ROB head with an idle LSU */
  always_comb begin
    logic [RW-1:0] off;
    ser_busy = 1'b0;
    for (int i = 0; i < ROB_N; i++) begin
      off = RW'(i) - rob_head_q[RW-1:0];
      if ({1'b0, off} < rob_cnt && rob_q[i].kind == K_SERIAL) ser_busy = 1'b1;
    end
  end
  always_comb begin
    logic stall;
    stall = flush || mp;
    ni  = 3'(d_int[0]) + 3'(d_int[1]);
    nm  = 3'(d_md[0]) + 3'(d_md[1]);
    na  = 4'(d_agu[0]) + 4'(d_agu[1]);
    nl  = 4'(d_ld[0]) + 4'(d_ld[1]);
    ns_ = 4'(d_st[0]) + 4'(d_st[1]);
    disp_ok[0] = dq_v[0] && !stall && (rob_cnt <= (RW+1)'(ROB_N - 1)) && (free_cnt >= (FW+1)'(d_dst[0])) &&
                 (!d_int[0] || ifree >= 6'd1) && (!d_md[0] || mfree >= 6'd1) && (!d_br[0] || int'(ck_cnt) < NCK) &&
                 (!d_agu[0] || (afree >= 6'd1 && !ser_busy)) && (!d_ld[0] || lq_free >= 4'd1) &&
                 (!d_st[0] || sq_free >= 4'd1);
    disp_ok[1] = disp_ok[0] && dq_v[1] && !d_br[0] && (rob_cnt <= (RW+1)'(ROB_N - 2)) && (!d_br[1] || int'(ck_cnt) < NCK) &&
                 (free_cnt >= ((FW+1)'(d_dst[0]) + (FW+1)'(d_dst[1]))) &&
                 (ifree >= 6'(ni)) && (mfree >= 6'(nm)) &&
                 (afree >= 6'(na)) && (lq_free >= nl) && (sq_free >= ns_) && !(d_agu[1] && (d_ser[0] || ser_busy));
  end
  assign dq_take = 2'(disp_ok[0]) + 2'(disp_ok[1]);
  logic bs;   /* slot that owns the checkpoint */
  assign ck_save = (disp_ok[0] && d_br[0]) || (disp_ok[1] && d_br[1]);
  assign bs      = !(disp_ok[0] && d_br[0]);

  always_comb begin
    for (int s = 0; s < 2; s++) begin
      rn_rd[s]  = dq[s].insn[11:7];
      rn_rs1[s] = dq[s].insn[19:15];
      rn_rs2[s] = dq[s].insn[24:20];
    end
    rn_req_v = disp_ok;
    rn_dst   = d_dst;
  end

  /* New ROB / IQ entries */
  rob_ent_t ne_rob [2];
  iq_ent_t  ne_iq  [2];
  logic [IIW-1:0] int_idx [2];
  logic [MIW-1:0] md_idx  [2];
  logic [AIW-1:0] ag_idx  [2];
  always_comb begin
    for (int s = 0; s < 2; s++) begin
      logic r1, r2;
      ne_rob[s] = '0;
      ne_rob[s].pc        = dq[s].pc;
      ne_rob[s].raw       = dq[s].raw;
      ne_rob[s].insn      = dq[s].insn;
      ne_rob[s].is_c      = dq[s].is_c;
      ne_rob[s].rd        = dq[s].insn[11:7];
      ne_rob[s].has_dst   = d_dst[s];
      ne_rob[s].pdst      = rn_pdst[s];
      ne_rob[s].stale     = rn_stale[s];
      ne_rob[s].ps1       = rn_ps1[s];
      ne_rob[s].ps2       = rn_ps2[s];
      ne_rob[s].kind      = d_kind[s];
      ne_rob[s].has_ck    = d_br[s];
      ne_rob[s].exc_v     = d_exc[s];
      ne_rob[s].exc_cause = dq[s].fault ? 4'd1 : 4'd2;
      ne_rob[s].exc_tval  = dq[s].fault ? dq[s].ftval : d_rawtv[s];

      r1 = !d_n1[s] || rdy_q[rn_ps1[s]] || wk_hit(rn_ps1[s], wk_v, wk_tag[0], wk_tag[1], wk_tag[2], wk_tag[3]);
      r2 = !d_n2[s] || rdy_q[rn_ps2[s]] || wk_hit(rn_ps2[s], wk_v, wk_tag[0], wk_tag[1], wk_tag[2], wk_tag[3]);
      if (s == 1 && d_dst[0]) begin
        if (d_n1[1] && rn_ps1[1] == rn_pdst[0]) r1 = 1'b0;
        if (d_n2[1] && rn_ps2[1] == rn_pdst[0]) r2 = 1'b0;
      end
      ne_iq[s] = '0;
      ne_iq[s].rob_idx = (s == 0) ? rob_tail_q[RW-1:0] : rob_idx_t'(rob_tail_q[RW-1:0] + 1'b1);
      ne_iq[s].pdst    = rn_pdst[s];
      ne_iq[s].ps1     = d_n1[s] ? rn_ps1[s] : '0;
      ne_iq[s].ps2     = d_n2[s] ? rn_ps2[s] : '0;
      ne_iq[s].rdy1    = r1;
      ne_iq[s].rdy2    = r2;
      ne_iq[s].fu      = d_fu[s];
      ne_iq[s].alu_op  = d_aop[s];
      ne_iq[s].alu_w   = d_md[s] ? dq[s].insn[3] : d_aw[s];
      ne_iq[s].use_imm = d_uimm[s];
      ne_iq[s].imm     = d_imm[s];
      ne_iq[s].pc      = dq[s].pc;
      ne_iq[s].is_c    = dq[s].is_c;
      ne_iq[s].f3      = dq[s].insn[14:12];
      ne_iq[s].ck_id   = ck_head_q[CKW-1:0];
      ne_iq[s].lsq_id  = d_ld[s] ? (lq_tail_id + 3'((s == 1) && d_ld[0]))
                                 : (sq_tail_id + 3'((s == 1) && d_st[0]));
    end
    int_idx[0] = fa_i;
    int_idx[1] = (disp_ok[0] && d_int[0]) ? fb_i : fa_i;
    md_idx[0]  = fa_m;
    md_idx[1]  = (disp_ok[0] && d_md[0]) ? fb_m : fa_m;
    ag_idx[0]  = fa_a;
    ag_idx[1]  = (disp_ok[0] && d_agu[0]) ? fb_a : fa_a;
  end

  /* Issue: wakeup/select (INT: 2 ports, oldest first; port 1 also takes control uops) */
  logic [RW-1:0] rob_head6;
  assign rob_head6 = rob_head_q[RW-1:0];

  /* Mispredict squash: everything strictly younger (by ROB age) than the resolving branch dies. */
  logic [RW-1:0] br_age;
  logic [IQI_N-1:0] kill_ii;
  logic [IQM_N-1:0] kill_im;
  logic [IQA_N-1:0] kill_ia;
  logic        kill_x0, md_young, kill_ag;
  assign br_age = rob_idx_t'(iss_q[1].rob_idx - rob_head6);
  always_comb begin
    for (int i = 0; i < IQI_N; i++) kill_ii[i] = mp && (rob_idx_t'(ii[i].rob_idx - rob_head6) > br_age);
    for (int i = 0; i < IQM_N; i++) kill_im[i] = mp && (rob_idx_t'(im[i].rob_idx - rob_head6) > br_age);
    for (int i = 0; i < IQA_N; i++) kill_ia[i] = mp && (rob_idx_t'(ia[i].rob_idx - rob_head6) > br_age);
    kill_x0  = mp && iss_v_q[0] && (rob_idx_t'(iss_q[0].rob_idx - rob_head6) > br_age);
    kill_ag  = mp && ag_v_q && (rob_idx_t'(ag_q.rob_idx - rob_head6) > br_age);
    md_young = mp && md_busy_q && (rob_idx_t'(md_ent_q.rob_idx - rob_head6) > br_age);
  end

  /* Oldest-first select as a parallel "no older eligible entry" test (ROB ages are unique), so the
     select depth is logarithmic instead of a serial best-so-far chain. */
  logic        sel_v [2];
  logic [IIW-1:0] sel_i [2];
  if (PAR_SEL) begin : g_sel_par
  always_comb begin
    logic [RW-1:0] age [IQI_N];
    logic [IQI_N-1:0] el, el0, w1, w0;
    logic          isbr, older;
    for (int i = 0; i < IQI_N; i++) begin
      age[i] = rob_idx_t'(ii[i].rob_idx - rob_head6);
      el[i]  = ii_v[i] && ii[i].rdy1 && ii[i].rdy2 && !kill_ii[i];
    end
    for (int i = 0; i < IQI_N; i++) begin
      older = 1'b0;
      for (int j = 0; j < IQI_N; j++) if (el[j] && age[j] < age[i]) older = 1'b1;
      w1[i] = el[i] && !older;
    end
    for (int i = 0; i < IQI_N; i++) begin
      isbr  = (ii[i].fu == FU_BRANCH) || (ii[i].fu == FU_JALR);
      el0[i] = el[i] && !isbr && !w1[i];
    end
    for (int i = 0; i < IQI_N; i++) begin
      older = 1'b0;
      for (int j = 0; j < IQI_N; j++) if (el0[j] && age[j] < age[i]) older = 1'b1;
      w0[i] = el0[i] && !older;
    end
    sel_v[1] = |w1; sel_v[0] = |w0; sel_i[0] = '0; sel_i[1] = '0;
    for (int i = 0; i < IQI_N; i++) begin
      if (w1[i]) sel_i[1] = sel_i[1] | IIW'(i);
      if (w0[i]) sel_i[0] = sel_i[0] | IIW'(i);
    end
  end
  end else begin : g_sel_ser
  always_comb begin
    logic [RW:0] best0, best1;
    logic [RW-1:0] age;
    logic       el, isbr;
    sel_v[0] = 1'b0; sel_v[1] = 1'b0; sel_i[0] = '0; sel_i[1] = '0;
    best0 = '1; best1 = '1;
    for (int i = 0; i < IQI_N; i++) begin
      age = rob_idx_t'(ii[i].rob_idx - rob_head6);
      el  = ii_v[i] && ii[i].rdy1 && ii[i].rdy2 && !kill_ii[i];
      if (el && {1'b0, age} < best1) begin best1 = {1'b0, age}; sel_i[1] = IIW'(i); sel_v[1] = 1'b1; end
    end
    for (int i = 0; i < IQI_N; i++) begin
      age  = rob_idx_t'(ii[i].rob_idx - rob_head6);
      el   = ii_v[i] && ii[i].rdy1 && ii[i].rdy2 && !kill_ii[i];
      isbr = (ii[i].fu == FU_BRANCH) || (ii[i].fu == FU_JALR);
      if (el && !isbr && !(sel_v[1] && sel_i[1] == IIW'(i)) && {1'b0, age} < best0) begin
        best0 = {1'b0, age}; sel_i[0] = IIW'(i); sel_v[0] = 1'b1;
      end
    end
  end
  end

  logic       msel_v;
  logic [MIW-1:0] msel_i;
  if (PAR_SEL) begin : g_msel_par
  always_comb begin
    logic [RW-1:0] age [IQM_N];
    logic [IQM_N-1:0] el, w;
    logic          older;
    for (int i = 0; i < IQM_N; i++) begin
      age[i] = rob_idx_t'(im[i].rob_idx - rob_head6);
      el[i]  = im_v[i] && im[i].rdy1 && im[i].rdy2 && !md_busy_q && !kill_im[i];
    end
    msel_i = '0;
    for (int i = 0; i < IQM_N; i++) begin
      older = 1'b0;
      for (int j = 0; j < IQM_N; j++) if (el[j] && age[j] < age[i]) older = 1'b1;
      w[i] = el[i] && !older;
      if (w[i]) msel_i = msel_i | MIW'(i);
    end
    msel_v = |w;
  end
  end else begin : g_msel_ser
  always_comb begin
    logic [RW:0] best;
    logic [RW-1:0] age;
    msel_v = 1'b0; msel_i = '0; best = '1;
    for (int i = 0; i < IQM_N; i++) begin
      age = rob_idx_t'(im[i].rob_idx - rob_head6);
      if (im_v[i] && im[i].rdy1 && im[i].rdy2 && !md_busy_q && !kill_im[i] && {1'b0, age} < best) begin
        best = {1'b0, age}; msel_i = MIW'(i); msel_v = 1'b1;
      end
    end
  end
  end

  /* AGU queue select: oldest ready entry, one per cycle */
  logic       asel_v;
  logic [AIW-1:0] asel_i;
  if (PAR_SEL) begin : g_asel_par
  always_comb begin
    logic [RW-1:0] age [IQA_N];
    logic [IQA_N-1:0] el, w;
    logic          older;
    for (int i = 0; i < IQA_N; i++) begin
      age[i] = rob_idx_t'(ia[i].rob_idx - rob_head6);
      el[i]  = ia_v[i] && ia[i].rdy1 && ia[i].rdy2 && !kill_ia[i];
    end
    asel_i = '0;
    for (int i = 0; i < IQA_N; i++) begin
      older = 1'b0;
      for (int j = 0; j < IQA_N; j++) if (el[j] && age[j] < age[i]) older = 1'b1;
      w[i] = el[i] && !older;
      if (w[i]) asel_i = asel_i | AIW'(i);
    end
    asel_v = |w;
  end
  end else begin : g_asel_ser
  always_comb begin
    logic [RW:0] best;
    logic [RW-1:0] age;
    asel_v = 1'b0; asel_i = '0; best = '1;
    for (int i = 0; i < IQA_N; i++) begin
      age = rob_idx_t'(ia[i].rob_idx - rob_head6);
      if (ia_v[i] && ia[i].rdy1 && ia[i].rdy2 && !kill_ia[i] && {1'b0, age} < best) begin
        best = {1'b0, age}; asel_i = AIW'(i); asel_v = 1'b1;
      end
    end
  end
  end

  /* Execute: operand read with bypass from the previous cycle's integer results */
  logic [63:0] opa [4];
  logic [63:0] opb [4];
  iq_ent_t     xe [4];   /* [0],[1] integer ports, [2] MD start, [3] AGU */
  assign xe[0] = iss_q[0];
  assign xe[1] = iss_q[1];
  assign xe[2] = md_ent_q;
  assign xe[3] = ag_q;
  always_comb begin
    for (int p = 0; p < 4; p++) begin
      opa[p] = prf_q[xe[p].ps1];
      opb[p] = prf_q[xe[p].ps2];
      for (int k = 0; k < 2; k++) begin
        if (wbq_v[k] && wbq_pdst[k] != '0 && wbq_pdst[k] == xe[p].ps1) opa[p] = wbq_data[k];
        if (wbq_v[k] && wbq_pdst[k] != '0 && wbq_pdst[k] == xe[p].ps2) opb[p] = wbq_data[k];
      end
    end
  end

  logic [63:0] ex_res [2];
  logic        ex_ctl [2];
  logic        ex_taken [2];
  logic [63:0] ex_npc [2];
  for (genvar p = 0; p < 2; p++) begin : g_exi
    iprv_exec_int u_ex (
      .fu_i(iss_q[p].fu), .op_i(iss_q[p].alu_op), .w_i(iss_q[p].alu_w), .use_imm_i(iss_q[p].use_imm),
      .imm_i(iss_q[p].imm), .pc_i(iss_q[p].pc), .is_c_i(iss_q[p].is_c), .f3_i(iss_q[p].f3),
      .a_i(opa[p]), .b_i(opb[p]), .res_o(ex_res[p]), .is_ctl_o(ex_ctl[p]), .taken_o(ex_taken[p]), .next_pc_o(ex_npc[p])
    );
  end

  logic        md_done;
  logic [63:0] md_res;
  iprv_muldiv u_md (.clk_i, .rst_ni, .start_i(md_iss_v_q), .funct3_i(md_ent_q.f3), .is_w_i(md_ent_q.alu_w),
                    .a_i(opa[2]), .b_i(opb[2]), .done_o(md_done), .result_o(md_res));

  /* Branch resolution (port 1 only): compare the executed next-pc with the predicted one. */
  logic br_ex;
  assign br_ex    = iss_v_q[1] && ex_ctl[1] && ((iss_q[1].fu == FU_BRANCH) || (iss_q[1].fu == FU_JALR));
  assign ckx      = iss_q[1].ck_id;
  assign mp       = br_ex && !flush && (ex_npc[1] != ck_npc_q[ckx]);
  assign rec_hist = (iss_q[1].fu == FU_BRANCH) ? {ck_hist_q[ckx][GH-2:0], ex_taken[1]} : ck_hist_q[ckx];

  /* Head (serial) execution, interrupts, commit */
  rob_ent_t h0, h1;
  assign h0 = rob_q[rob_head_q[RW-1:0]];
  assign h1 = rob_q[rob_idx_t'(rob_head_q[RW-1:0] + 1'b1)];

  fu_e         h_fu;
  alu_op_e     h_aop;
  logic        h_aw, h_uimm, h_wr;
  logic [63:0] h_imm;
  iprv_decode u_hdec (.insn_i(h0.insn), .fu_o(h_fu), .alu_op_o(h_aop), .alu_w_o(h_aw), .use_imm_o(h_uimm),
                      .wr_rd_o(h_wr), .imm_o(h_imm));

  logic [4:0] h_rs1;
  logic [2:0] h_f3;
  assign h_rs1 = h0.insn[19:15];
  assign h_f3  = h0.insn[14:12];

  logic [63:0] rs1v, rs2v;
  assign rs1v = prf_q[h0.ps1];
  assign rs2v = prf_q[h0.ps2];

  /* CSR file */
  logic [63:0] csr_rdata, csr_trap_pc, csr_mepc, csr_irq_cause;
  logic        csr_exists, csr_irq_take, csr_irq_wake;
  priv_e       priv;
  logic        csr_tw;
  logic        csr_wr_en, csr_trap, csr_mret;
  logic [1:0]  instret_inc;
  logic [63:0] trap_cause, trap_tval, trap_epc;
  logic [63:0] csr_wdata_q;
  logic        csr_we_q;

  iprv_csr #(.HARTID(HARTID)) u_csr (
    .clk_i, .rst_ni,
    .addr_i(h0.insn[31:20]), .rdata_o(csr_rdata), .exists_o(csr_exists),
    .wr_en_i(csr_wr_en), .wr_data_i(csr_wdata_q),
    .trap_i(csr_trap), .trap_cause_i(trap_cause), .trap_epc_i(trap_epc),
    .trap_tval_i(trap_tval), .trap_pc_o(csr_trap_pc),
    .mret_i(csr_mret), .mepc_o(csr_mepc),
    .instret_inc_i(instret_inc),
    .irq_msip_i, .irq_mtip_i, .irq_meip_i, .time_i,
    .irq_take_o(csr_irq_take), .irq_cause_o(csr_irq_cause), .irq_wake_o(csr_irq_wake),
    .priv_o(priv), .tw_o(csr_tw)
  );

  logic [63:0] csr_src, csr_new;
  logic        csr_do_write, csr_priv_ok, csr_ro_violation;
  assign csr_src          = h_f3[2] ? h_imm : rs1v;
  assign csr_do_write     = (h_f3[1:0] == 2'b01) || (h_rs1 != 5'd0);
  assign csr_priv_ok      = (priv == PRIV_M) || (h0.insn[9:8] == 2'b00);
  assign csr_ro_violation = csr_do_write && (h0.insn[31:30] == 2'b11);
  always_comb begin
    unique case (h_f3[1:0])
      2'b01:   csr_new = csr_src;
      2'b10:   csr_new = csr_rdata | csr_src;
      default: csr_new = csr_rdata & ~csr_src;
    endcase
  end

  /* Serial FSM */
  typedef enum logic [1:0] {SF_IDLE, SF_MEM, SF_WFI, SF_FIN} sf_e;
  sf_e         sf_q;
  logic [63:0] res_q, mem_addr_q, mem_wdata_q, sf_cause_q, sf_tval_q;
  logic [1:0]  mem_size_q;
  logic        mem_we_q, amo_phase_q, st_commit_q, sf_exc_q;
  logic        resv_valid_q;
  logic [63:0] resv_addr_q;

  logic [4:0] amo_f5;
  assign amo_f5 = h0.insn[31:27];

  logic [63:0] ea, ld_ext, amo_old, amo_rhs, amo_new, raw_tval;
  logic        amo_w;
  logic [1:0]  sz_dec;
  assign ea       = rs1v;   /* AMO/LR/SC only; ordinary loads/stores use the AGU */
  assign amo_w    = (h_f3 == 3'b010);
  assign amo_old  = ld_ext;
  assign amo_rhs  = amo_w ? {{32{rs2v[31]}}, rs2v[31:0]} : rs2v;
  assign sz_dec   = amo_w ? 2'd2 : 2'd3;
  assign raw_tval = h0.is_c ? {48'b0, h0.raw[15:0]} : {32'b0, h0.raw};

  always_comb begin
    unique case (amo_f5)
      5'b00001: amo_new = amo_rhs;
      5'b00000: amo_new = amo_old + amo_rhs;
      5'b00100: amo_new = amo_old ^ amo_rhs;
      5'b01100: amo_new = amo_old & amo_rhs;
      5'b01000: amo_new = amo_old | amo_rhs;
      5'b10000: amo_new = ($signed(amo_old) < $signed(amo_rhs)) ? amo_old : amo_rhs;
      5'b10100: amo_new = ($signed(amo_old) < $signed(amo_rhs)) ? amo_rhs : amo_old;
      5'b11000: amo_new = (amo_w ? ({32'b0, amo_old[31:0]} < {32'b0, amo_rhs[31:0]}) : (amo_old < amo_rhs)) ? amo_old : amo_rhs;
      5'b11100: amo_new = (amo_w ? ({32'b0, amo_old[31:0]} < {32'b0, amo_rhs[31:0]}) : (amo_old < amo_rhs)) ? amo_rhs : amo_old;
      default:  amo_new = amo_rhs;
    endcase
  end

  always_comb begin
    unique case (mem_size_q)
      2'd0:    ld_ext = h_f3[2] ? {56'b0, dmem_rdata_i[7:0]}  : {{56{dmem_rdata_i[7]}},  dmem_rdata_i[7:0]};
      2'd1:    ld_ext = h_f3[2] ? {48'b0, dmem_rdata_i[15:0]} : {{48{dmem_rdata_i[15]}}, dmem_rdata_i[15:0]};
      2'd2:    ld_ext = h_f3[2] ? {32'b0, dmem_rdata_i[31:0]} : {{32{dmem_rdata_i[31]}}, dmem_rdata_i[31:0]};
      default: ld_ext = dmem_rdata_i;
    endcase
  end

/********************************************************************\
 * @locroutine IPRVOOO | misaligned | Alignment check
 *
 * @desc
 *  Checks whether address a is misaligned for an access of size
 *  2^sz bytes (0 = byte, 1 = half, 2 = word, 3 = double).
 *
 * @parm input logic [63:0] | a  | Access address
 *       input logic [1:0]  | sz | Access size, log2 of bytes
 *
 * @rdesc 1 if the address is misaligned for the size, else 0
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
  function automatic logic misaligned(input logic [63:0] a, input logic [1:0] sz);
    unique case (sz)
      2'd0:    return 1'b0;
      2'd1:    return a[0];
      2'd2:    return |a[1:0];
      default: return |a[2:0];
    endcase
  endfunction

  assign dmem_req_o     = lsu_req || (sf_q == SF_MEM);
  assign dmem_we_o      = (sf_q == SF_MEM) ? mem_we_q : lsu_we;
  assign dmem_addr_o    = (sf_q == SF_MEM) ? mem_addr_q : lsu_addr;
  assign dmem_size_o    = (sf_q == SF_MEM) ? mem_size_q : lsu_size;
  assign dmem_wdata_o   = (sf_q == SF_MEM) ? mem_wdata_q : lsu_wdata;
  assign wfi_sleeping_o = (sf_q == SF_WFI);

  /* Address generation (rs1 + imm), executed one cycle after AGU select */
  logic        agu_v, agu_st, agu_mis;
  logic [63:0] agu_addr;
  logic [1:0]  agu_size;
  assign agu_v    = ag_v_q && !kill_ag && !flush;
  assign agu_st   = (ag_q.fu == FU_STORE);
  assign agu_addr = opa[3] + ag_q.imm;
  assign agu_size = ag_q.f3[1:0];
  assign agu_mis  = misaligned(agu_addr, agu_size);

  logic [1:0]  cm_ld_n;
  logic        cm_st, st_head, replay_commit;
  logic [1:0]  al_ld, al_st;
  logic [1:0][RW-1:0] al_rob;
  logic [1:0][PW-1:0] al_pdst;
  logic [1:0][2:0]    al_f3;
  logic [1:0][63:0]   al_pc;
  always_comb begin
    for (int s = 0; s < 2; s++) begin
      al_ld[s]   = disp_ok[s] && d_ld[s];
      al_st[s]   = disp_ok[s] && d_st[s];
      al_rob[s]  = ne_iq[s].rob_idx;
      al_pdst[s] = d_dst[s] ? rn_pdst[s] : '0;
      al_f3[s]   = dq[s].insn[14:12];
      al_pc[s]   = dq[s].pc;
    end
  end

  iprv_lsu u_lsu (
    .clk_i, .rst_ni, .flush_i(flush), .mp_i(mp), .br_age_i(br_age), .rob_head_i(rob_head6),
    .al_ld_i(al_ld), .al_st_i(al_st), .al_rob_i(al_rob), .al_pdst_i(al_pdst), .al_f3_i(al_f3), .al_pc_i(al_pc),
    .lq_free_o(lq_free), .sq_free_o(sq_free), .lq_tail_o(lq_tail_id), .sq_tail_o(sq_tail_id),
    .agu_v_i(agu_v), .agu_st_i(agu_st), .agu_id_i(ag_q.lsq_id), .agu_addr_i(agu_addr), .agu_data_i(opb[3]),
    .agu_size_i(agu_size), .agu_mis_i(agu_mis),
    .dn_v_o(lsu_dn_v), .dn_rob_o(lsu_dn_rob), .wb_v_o(lsu_wb_v), .wb_pdst_o(lsu_wb_pdst), .wb_data_o(lsu_wb_data),
    .cm_ld_n_i(cm_ld_n), .cm_st_i(cm_st), .st_head_i(st_head),
    .replay_v_i(replay_commit), .replay_pc_i(h0.pc), .ser_active_i(sf_q != SF_IDLE),
    .lq_viol_o(lq_viol), .lq_exc_o(lq_exc), .lq_hd_acc_o(lq_hd_acc), .lq_hd_addr_o(lq_hd_addr),
    .sq_hd_exc_o(sq_hd_exc), .sq_hd_acc_o(sq_hd_acc), .sq_hd_addr_o(sq_hd_addr), .sq_hd_data_o(sq_hd_data),
    .sq_hd_size_o(sq_hd_size), .st_ok_o(lsu_st_ok), .st_active_o(lsu_st_active), .busy_o(lsu_busy),
    .dmem_req_o(lsu_req), .dmem_we_o(lsu_we), .dmem_addr_o(lsu_addr), .dmem_size_o(lsu_size),
    .dmem_wdata_o(lsu_wdata), .dmem_rvalid_i, .dmem_err_i, .dmem_rdata_i,
    .perf_fwd_o, .perf_replay_o
  );

  /* Commit / flush decisions */
  logic h0_valid, h0_done, h1_valid, h1_done, irq_fire, exc0, trap_commit, c0, c1;
  logic mret_commit, fencei_commit;
  logic h0_ld, h0_st, h1_ld, h0_ld_exc, h0_st_exc, h1_lsq_ok, h1_pairable;
  assign h0_valid = (rob_cnt != '0);
  assign h0_done  = done_q[rob_head_q[RW-1:0]];
  assign h1_valid = (rob_cnt >= (RW+1)'(2));
  assign h1_done  = done_q[rob_idx_t'(rob_head_q[RW-1:0] + 1'b1)];
  assign h0_ld    = (h0.kind == K_LOAD);
  assign h0_st    = (h0.kind == K_STORE);
  assign h1_ld    = (h1.kind == K_LOAD);
  assign h0_ld_exc = h0_ld && lq_exc[0];
  assign h0_st_exc = h0_st && sq_hd_exc;
  assign irq_fire = csr_irq_take && (sf_q == SF_IDLE) && !lsu_st_active && !(h0_valid && h0.kind == K_SERIAL && h0_done);
  assign exc0     = (h0.kind == K_EXC) || ((h0.kind == K_SERIAL) && sf_exc_q) || h0_ld_exc || h0_st_exc;
  assign trap_commit   = h0_valid && h0_done && !irq_fire && exc0;
  /* a load that a younger-issued older-store overlapped is replayed from its own PC */
  assign replay_commit = h0_valid && h0_done && !irq_fire && h0_ld && lq_viol[0];
  /* second commit slot: plain or load uops whose LQ flags (entry index depends on h0 being a load) are clean */
  assign h1_lsq_ok  = !h1_ld || !(h0_ld ? (lq_viol[1] || lq_exc[1]) : (lq_viol[0] || lq_exc[0]));
  assign h1_pairable = (h1.kind == K_PLAIN) || h1_ld;
  assign c0       = h0_valid && h0_done && !irq_fire && !exc0 && !replay_commit && (!h0_st || lsu_st_ok);
  assign c1       = c0 && ((h0.kind == K_PLAIN) || h0_ld) && h1_valid && h1_done && h1_pairable && h1_lsq_ok &&
                    !(h0.has_ck && h1.has_ck);   /* one predictor-training port */
  assign cm_ld_n  = 2'(c0 && h0_ld) + 2'(c1 && h1_ld);
  assign cm_st    = c0 && h0_st;
  assign st_head  = h0_valid && h0_st && h0_done && !irq_fire;
  logic c0_br, c1_br;
  assign c0_br    = c0 && h0.has_ck;
  assign c1_br    = c1 && h1.has_ck;
  assign upd_v    = c0_br || c1_br;
  assign upd_pc   = c0_br ? h0.pc : h1.pc;
  assign upd_jalr = c0_br ? (h0.insn[6:0] == 7'b1100111) : (h1.insn[6:0] == 7'b1100111);
  assign mret_commit   = c0 && (h0.kind == K_SERIAL) && (h_fu == FU_MRET);
  assign fencei_commit = c0 && (h0.kind == K_SERIAL) && (h_fu == FU_FENCE) && h_f3[0];
  assign flush    = irq_fire || trap_commit || mret_commit || fencei_commit || replay_commit;

  assign csr_trap    = irq_fire || trap_commit;
  assign csr_mret    = mret_commit;
  assign csr_wr_en   = c0 && (h0.kind == K_SERIAL) && csr_we_q && (h_fu == FU_CSR);
  assign instret_inc = 2'(c0) + 2'(c1);
  always_comb begin
    trap_cause = sf_cause_q;
    trap_tval  = sf_tval_q;
    if (irq_fire) begin
      trap_cause = csr_irq_cause; trap_tval = 64'd0;
    end else if (h0.kind == K_EXC) begin
      trap_cause = 64'(h0.exc_cause); trap_tval = h0.exc_tval;
    end else if (h0_ld) begin
      trap_cause = lq_hd_acc ? CAUSE_LD_ACCESS : CAUSE_LD_MISALIGN; trap_tval = lq_hd_addr;
    end else if (h0_st) begin
      trap_cause = sq_hd_acc ? CAUSE_ST_ACCESS : CAUSE_ST_MISALIGN; trap_tval = sq_hd_addr;
    end
  end
  assign trap_epc    = h0_valid ? h0.pc : fe_next_pc;

  logic [63:0] flush_pc;
  always_comb begin
    if (irq_fire || trap_commit) flush_pc = csr_trap_pc;
    else if (mret_commit)        flush_pc = csr_mepc;
    else if (replay_commit)      flush_pc = h0.pc;
    else                         flush_pc = h0.pc + (h0.is_c ? 64'd2 : 64'd4);
  end
  assign fe_redirect    = flush || mp;
  assign fe_redirect_pc = flush ? flush_pc : ex_npc[1];

  /* Rename commit interface */
  always_comb begin
    cmt_dst_v[0] = c0 && h0.has_dst;
    cmt_dst_v[1] = c1 && h1.has_dst;
    cmt_rd[0] = h0.rd;       cmt_pdst[0] = h0.pdst;   cmt_stale[0] = h0.stale;
    cmt_rd[1] = h1.rd;       cmt_pdst[1] = h1.pdst;   cmt_stale[1] = h1.stale;
  end

  /* Trace */
  assign trace0_valid_o   = TRACE_EN && c0;
  assign trace0_pc_o      = TRACE_EN ? h0.pc : 64'd0;
  assign trace0_insn_o    = TRACE_EN ? h0.raw : 32'd0;
  assign trace0_rd_o      = (TRACE_EN && h0.has_dst) ? h0.rd : 5'd0;
  assign trace0_rdval_o   = (TRACE_EN && h0.has_dst) ? prf_q[h0.pdst] : 64'd0;
  assign trace0_st_o      = TRACE_EN && c0 && (h0_st || ((h0.kind == K_SERIAL) && st_commit_q));
  assign trace0_st_addr_o = !TRACE_EN ? 64'd0 : h0_st ? sq_hd_addr : mem_addr_q;
  assign trace0_st_data_o = !TRACE_EN ? 64'd0 : h0_st ? sq_hd_data : mem_wdata_q;
  assign trace0_st_size_o = !TRACE_EN ? 2'd0  : h0_st ? sq_hd_size : mem_size_q;
  assign trace1_valid_o   = TRACE_EN && c1;
  assign trace1_pc_o      = TRACE_EN ? h1.pc : 64'd0;
  assign trace1_insn_o    = TRACE_EN ? h1.raw : 32'd0;
  assign trace1_rd_o      = (TRACE_EN && h1.has_dst) ? h1.rd : 5'd0;
  assign trace1_rdval_o   = (TRACE_EN && h1.has_dst) ? prf_q[h1.pdst] : 64'd0;
  assign trace_trap_o     = TRACE_EN && csr_trap;
  assign trace_cause_o    = TRACE_EN ? trap_cause : 64'd0;
  assign trace_tval_o     = TRACE_EN ? trap_tval : 64'd0;

  /* Serial execution trigger */
  logic ser_start;
  assign ser_start = h0_valid && (h0.kind == K_SERIAL) && !h0_done && (sf_q == SF_IDLE) && !irq_fire &&
                     !lsu_busy && !lsu_st_active;

  /* Invariant checks */
  logic [RW:0] rob_dst_cnt;
  always_comb begin
    logic [RW-1:0] off;
    rob_dst_cnt = '0;
    for (int i = 0; i < ROB_N; i++) begin
      off = RW'(i) - rob_head_q[RW-1:0];
      if ({1'b0, off} < rob_cnt && rob_q[i].has_dst) rob_dst_cnt = rob_dst_cnt + 1'b1;
    end
  end

  if (CHECKS_EN) begin : g_chk
    iprv_ooo_checks u_chk (
      .clk_i, .rst_ni,
      .spec_rat_i(spec_rat), .arat_i(arat), .ring_i(ring), .head_i(fl_head), .cpt_i(fl_cpt),
      .free_cnt_i(free_cnt), .rob_cnt_i(rob_cnt), .rob_dst_cnt_i(rob_dst_cnt),
      .commit_notdone_i((c0 && !h0_done) || (c1 && !h1_done)), .err_o(chk_err_o)
    );
  end else begin : g_nochk
    assign chk_err_o = '0;
  end

  /* Sequential state */
  logic [PW-1:0] wr_tag [4];
  logic [3:0]    wr_v;
  logic [63:0]   wr_data [4];

  /* Wakeup / write-port staging */
  always_comb begin
    wk_v      = '0;
    for (int k = 0; k < 4; k++) begin wk_tag[k] = '0; wr_tag[k] = '0; wr_data[k] = '0; end
    wr_v = '0;
    for (int p = 0; p < 2; p++) begin
      wk_v[p]   = sel_v[p] && (ii[sel_i[p]].pdst != '0);
      wk_tag[p] = ii[sel_i[p]].pdst;
      wr_v[p]   = wbq_v[p] && (wbq_pdst[p] != '0);
      wr_tag[p] = wbq_pdst[p];
      wr_data[p] = wbq_data[p];
    end
    wk_v[2]    = md_done && !md_kill_q && !flush && !md_young && (md_ent_q.pdst != '0);
    wk_tag[2]  = md_ent_q.pdst;
    wr_v[2]    = wk_v[2];
    wr_tag[2]  = md_ent_q.pdst;
    wr_data[2] = md_res;
    wk_v[3]    = ((sf_q == SF_FIN) && h0.has_dst && !sf_exc_q) || (lsu_wb_v && lsu_wb_pdst != '0);
    wk_tag[3]  = lsu_wb_v ? lsu_wb_pdst : h0.pdst;
    wr_v[3]    = wk_v[3];
    wr_tag[3]  = wk_tag[3];
    wr_data[3] = lsu_wb_v ? lsu_wb_data : res_q;
  end

/********************************************************************\
 * @locroutine IPRVOOO | raise | Raise a serial-execution exception
 *
 * @desc
 *  Records an exception for the serial op at the ROB head (flag,
 *  cause and trap value) and moves the serial FSM to its finish
 *  state. Uses non-blocking assignments, so it is only called from
 *  the sequential block.
 *
 * @parm input logic [63:0] | cause | Exception cause code
 *       input logic [63:0] | tval  | Trap value (faulting address/insn)
 *
 * @rdesc None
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
  task automatic raise(input logic [63:0] cause, input logic [63:0] tval);
    sf_exc_q    <= 1'b1;
    sf_cause_q  <= cause;
    sf_tval_q   <= tval;
    sf_q        <= SF_FIN;
  endtask

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      rob_head_q  <= '0;
      rob_tail_q  <= '0;
      done_q      <= '0;
      rdy_q       <= '1;
      ii_v        <= '0;
      im_v        <= '0;
      ia_v        <= '0;
      ag_v_q      <= 1'b0;
      iss_v_q     <= '0;
      wbq_v       <= '0;
      md_busy_q   <= 1'b0;
      md_iss_v_q  <= 1'b0;
      md_kill_q   <= 1'b0;
      ck_head_q   <= '0;
      ck_tail_q   <= '0;
      perf_br_o   <= '0;
      perf_mp_o   <= '0;
      sf_q        <= SF_IDLE;
      sf_exc_q    <= 1'b0;
      resv_valid_q <= 1'b0;
      csr_we_q    <= 1'b0;
      st_commit_q <= 1'b0;
      mem_we_q    <= 1'b0;
      amo_phase_q <= 1'b0;
      prf_q[0]    <= '0;
    end else begin
      /* PRF writes */
      for (int k = 0; k < 4; k++) if (wr_v[k]) prf_q[wr_tag[k]] <= wr_data[k];

      /* wakeup: ready table + IQ */
      for (int k = 0; k < 4; k++) if (wk_v[k]) rdy_q[wk_tag[k]] <= 1'b1;
      for (int s = 0; s < 2; s++) if (disp_ok[s] && d_dst[s]) rdy_q[rn_pdst[s]] <= 1'b0;

      for (int i = 0; i < IQI_N; i++) begin
        if (wk_hit(ii[i].ps1, wk_v, wk_tag[0], wk_tag[1], wk_tag[2], wk_tag[3])) ii[i].rdy1 <= 1'b1;
        if (wk_hit(ii[i].ps2, wk_v, wk_tag[0], wk_tag[1], wk_tag[2], wk_tag[3])) ii[i].rdy2 <= 1'b1;
      end
      for (int i = 0; i < IQM_N; i++) begin
        if (wk_hit(im[i].ps1, wk_v, wk_tag[0], wk_tag[1], wk_tag[2], wk_tag[3])) im[i].rdy1 <= 1'b1;
        if (wk_hit(im[i].ps2, wk_v, wk_tag[0], wk_tag[1], wk_tag[2], wk_tag[3])) im[i].rdy2 <= 1'b1;
      end
      for (int i = 0; i < IQA_N; i++) begin
        if (wk_hit(ia[i].ps1, wk_v, wk_tag[0], wk_tag[1], wk_tag[2], wk_tag[3])) ia[i].rdy1 <= 1'b1;
        if (wk_hit(ia[i].ps2, wk_v, wk_tag[0], wk_tag[1], wk_tag[2], wk_tag[3])) ia[i].rdy2 <= 1'b1;
      end

      /* AGU select -> address-generation stage */
      ag_v_q <= asel_v;
      ag_q   <= ia[asel_i];
      if (asel_v) ia_v[asel_i] <= 1'b0;

      /* LSU completion events */
      for (int k = 0; k < 2; k++) if (lsu_dn_v[k]) done_q[lsu_dn_rob[k]] <= 1'b1;

      /* select -> execute registers */
      for (int p = 0; p < 2; p++) begin
        iss_v_q[p] <= sel_v[p];
        iss_q[p]   <= ii[sel_i[p]];
        if (sel_v[p]) ii_v[sel_i[p]] <= 1'b0;
      end

      md_iss_v_q <= 1'b0;
      if (msel_v) begin
        md_busy_q  <= 1'b1;
        md_iss_v_q <= 1'b1;
        md_ent_q   <= im[msel_i];
        im_v[msel_i] <= 1'b0;
      end
      if ((flush && (md_busy_q || msel_v)) || md_young) md_kill_q <= 1'b1;
      if (md_done) begin
        md_busy_q <= 1'b0;
        md_kill_q <= 1'b0;
        if (!md_kill_q && !flush && !md_young) done_q[md_ent_q.rob_idx] <= 1'b1;
      end

      /* execute -> writeback registers */
      for (int p = 0; p < 2; p++) begin
        wbq_v[p]    <= iss_v_q[p] && !(p == 0 && kill_x0);
        wbq_rob[p]  <= iss_q[p].rob_idx;
        wbq_pdst[p] <= iss_q[p].pdst;
        wbq_data[p] <= ex_res[p];
        if (wbq_v[p]) done_q[wbq_rob[p]] <= 1'b1;
      end

      /* dispatch */
      for (int s = 0; s < 2; s++) begin
        if (disp_ok[s]) begin
          rob_q[ne_iq[s].rob_idx] <= ne_rob[s];
          done_q[ne_iq[s].rob_idx] <= d_exc[s];
          if (d_int[s]) begin ii_v[int_idx[s]] <= 1'b1; ii[int_idx[s]] <= ne_iq[s]; end
          if (d_md[s])  begin im_v[md_idx[s]]  <= 1'b1; im[md_idx[s]]  <= ne_iq[s]; end
          if (d_agu[s]) begin ia_v[ag_idx[s]]  <= 1'b1; ia[ag_idx[s]]  <= ne_iq[s]; end
        end
      end
      rob_tail_q <= rob_tail_q + (RW+1)'(disp_ok[0]) + (RW+1)'(disp_ok[1]);
      /* checkpoints / speculation bookkeeping */
      if (ck_save) begin
        ck_npc_q[ck_head_q[CKW-1:0]]  <= dq[bs].pred_npc;
        ck_hist_q[ck_head_q[CKW-1:0]] <= dq[bs].hist;
        ck_ras_q[ck_head_q[CKW-1:0]]  <= dq[bs].ras;
        ck_head_q <= ck_head_q + 1'b1;
      end
      if (br_ex) begin
        ck_act_t_q[ckx]   <= ex_taken[1];
        ck_act_tgt_q[ckx] <= ex_npc[1];
      end
      ck_tail_q <= ck_tail_q + (CKW+1)'(c0_br) + (CKW+1)'(c1_br);
      perf_br_o <= perf_br_o + 32'(c0_br) + 32'(c1_br);
      if (mp) begin
        /* keep the branch's own checkpoint (released at its commit), drop all younger ones */
        ck_head_q <= ck_tail_q + (CKW+1)'(CKW'(ckx - ck_tail_q[CKW-1:0])) + 1'b1;
        rob_tail_q <= rob_head_q + (RW+1)'(br_age) + 1'b1;
        perf_mp_o <= perf_mp_o + 32'd1;
        for (int i = 0; i < IQI_N; i++) if (kill_ii[i]) ii_v[i] <= 1'b0;
        for (int i = 0; i < IQM_N; i++) if (kill_im[i]) im_v[i] <= 1'b0;
        for (int i = 0; i < IQA_N; i++) if (kill_ia[i]) ia_v[i] <= 1'b0;
        if (asel_v && kill_ia[asel_i]) ag_v_q <= 1'b0;
      end

      /* commit */
      rob_head_q <= rob_head_q + (RW+1)'(c0) + (RW+1)'(c1);

      /* serial FSM */
      unique case (sf_q)
        SF_IDLE: begin
          if (ser_start) begin
            sf_exc_q    <= 1'b0;
            csr_we_q    <= 1'b0;
                  st_commit_q <= 1'b0;
            amo_phase_q <= 1'b0;
            sf_q        <= SF_FIN;
            unique case (h_fu)
              FU_AMO: begin
                mem_addr_q  <= ea;
                mem_size_q  <= sz_dec;
                mem_wdata_q <= rs2v;
                if (amo_f5 == 5'b00010) begin
                  mem_we_q <= 1'b0;
                  if (misaligned(ea, sz_dec)) raise(CAUSE_LD_MISALIGN, ea);
                  else sf_q <= SF_MEM;
                end else if (misaligned(ea, sz_dec)) begin
                  raise(CAUSE_ST_MISALIGN, ea);
                end else if (amo_f5 == 5'b00011) begin  /* SC */
                  if (resv_valid_q && resv_addr_q == ea) begin
                    mem_we_q    <= 1'b1;
                    amo_phase_q <= 1'b1;
                    res_q       <= 64'd0;
                    sf_q        <= SF_MEM;
                  end else begin
                    res_q <= 64'd1;
                  end
                  resv_valid_q <= 1'b0;
                end else begin
                  mem_we_q <= 1'b0;
                  sf_q     <= SF_MEM;
                end
              end
              FU_CSR: begin
                if (!csr_exists || !csr_priv_ok || csr_ro_violation) begin
                  raise(CAUSE_ILLEGAL, raw_tval);
                end else begin
                  res_q       <= csr_rdata;
                  csr_we_q    <= csr_do_write;
                  csr_wdata_q <= csr_new;
                end
              end
              FU_ECALL:  raise((priv == PRIV_U) ? CAUSE_ECALL_U : CAUSE_ECALL_M, 64'd0);
              FU_EBREAK: raise(CAUSE_BREAKPOINT, h0.pc);
              FU_MRET: begin
                if (priv != PRIV_M) raise(CAUSE_ILLEGAL, raw_tval);
              end
              FU_WFI: begin
                if (priv == PRIV_U && csr_tw) raise(CAUSE_ILLEGAL, raw_tval);
                else sf_q <= SF_WFI;
              end
              default: ;
            endcase
          end
        end

        SF_MEM: begin
          if (dmem_rvalid_i) begin
            if (dmem_err_i) begin
              raise(mem_we_q ? CAUSE_ST_ACCESS : ((h_fu == FU_AMO && amo_f5 != 5'b00010) ? CAUSE_ST_ACCESS : CAUSE_LD_ACCESS),
                    mem_addr_q);
            end else if (amo_f5 == 5'b00010) begin  /* LR */
              res_q        <= ld_ext;
              resv_valid_q <= 1'b1;
              resv_addr_q  <= mem_addr_q;
              sf_q         <= SF_FIN;
            end else if (amo_f5 == 5'b00011) begin  /* SC store done */
              st_commit_q <= 1'b1;
              sf_q        <= SF_FIN;
            end else if (!amo_phase_q) begin  /* AMO load done -> store */
              res_q       <= ld_ext;
              mem_wdata_q <= amo_new;
              amo_phase_q <= 1'b1;
              mem_we_q    <= 1'b1;
            end else begin
              st_commit_q <= 1'b1;
              sf_q        <= SF_FIN;
            end
          end
        end

        SF_WFI: if (csr_irq_wake) sf_q <= SF_FIN;

        SF_FIN: begin
          done_q[rob_head_q[RW-1:0]] <= 1'b1;
          sf_q <= SF_IDLE;
        end

        default: sf_q <= SF_IDLE;
      endcase

      /* flush (overrides everything above) */
      if (flush) begin
        rob_head_q <= '0;
        rob_tail_q <= '0;
        done_q     <= '0;
        rdy_q      <= '1;
        ii_v       <= '0;
        im_v       <= '0;
        ia_v       <= '0;
        ag_v_q     <= 1'b0;
        iss_v_q    <= '0;
        wbq_v      <= '0;
        ck_head_q  <= '0;
        ck_tail_q  <= '0;
        if (irq_fire || trap_commit) resv_valid_q <= 1'b0;
      end
    end
  end

endmodule
