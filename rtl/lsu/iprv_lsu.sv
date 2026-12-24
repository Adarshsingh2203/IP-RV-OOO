/* MODULE NAME : iprv_lsu.sv                                          */
/* PRODUCT(S)  : IP-RV-OOO                                            */
/*                                                                    */
/* MODULE DESCRIPTION :                                               */
/*      Load/store unit with circular load and store queues, store    */
/*      forwarding, memory-order speculation with replay and a        */
/*      single-outstanding data-memory interface.                     */
/*                                                                    */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                          */
/*      iprv_lsu                                                      */
/*      young (function)   - age comparison against a branch          */
/*      bmask (function)   - byte mask of an access                   */
/*      ext (function)     - load data extension                      */
/*      wt_hash (function) - wait table index                         */
/*                                                                    */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_lsu | Out-of-order load/store unit
 *
 * @desc
 *  LQ/SQ are circular and allocated at dispatch in program order (age
 *  = ring position) and freed at commit. Loads execute out of order
 *  after address generation; one load is processed per cycle (oldest
 *  ready first). The SQ is searched for the youngest older store that
 *  overlaps: full cover forwards the data, partial overlap waits, no
 *  overlap goes to the data interface. Loads may run past older stores
 *  whose address is unknown; when a store resolves its address it
 *  checks younger loads that already started and marks a hit for
 *  replay (full flush and refetch at commit). Livelock freedom is
 *  structural: a replay is taken only when the violated load is the
 *  ROB head, and stores write memory before they commit, so every
 *  older store has already left the SQ; the wait table is only a
 *  performance hint. Stores write memory only when they reach the ROB
 *  head (before they retire) so access faults stay precise; until then
 *  they forward to younger loads. A mispredict kills the younger
 *  entries so the survivors remain a prefix of each queue.
 *
 * @parm input  | clk_i, rst_ni        | Clock and active-low synchronous reset
 *       input  | flush_i              | Full pipeline flush
 *       input  | mp_i                 | Mispredict squash of entries younger than br_age_i
 *       input  | br_age_i [RW-1:0]    | Age (relative to ROB head) of the mispredicted branch
 *       input  | rob_head_i [RW-1:0]  | ROB head index
 *       input  | al_ld_i, al_st_i [1:0] | Dispatch slot allocates a load / store
 *       input  | al_rob_i [1:0][RW-1:0] | ROB index of allocated entries
 *       input  | al_pdst_i [1:0][PW-1:0] | Destination physical register of allocated loads
 *       input  | al_f3_i [1:0][2:0]   | funct3 of allocated entries
 *       input  | al_pc_i [1:0][63:0]  | PC of allocated entries (wait table index)
 *       output | lq_free_o, sq_free_o [3:0] | Free LQ / SQ entries
 *       output | lq_tail_o, sq_tail_o [2:0] | LQ / SQ tail ids for the next allocation
 *       input  | agu_v_i              | Address generation result valid
 *       input  | agu_st_i             | AGU result is for a store
 *       input  | agu_id_i [2:0]       | LQ/SQ id of the AGU result
 *       input  | agu_addr_i, agu_data_i [63:0] | Effective address and store data
 *       input  | agu_size_i [1:0]     | Access size 0=B 1=H 2=W 3=D
 *       input  | agu_mis_i            | Access is misaligned
 *       output | dn_v_o [1:0]         | ROB completion events (0: store/misaligned at AGU, 1: load result)
 *       output | dn_rob_o [1:0][RW-1:0] | ROB index for each completion
 *       output | wb_v_o                | Load writeback valid
 *       output | wb_pdst_o [PW-1:0]   | Load writeback physical register
 *       output | wb_data_o [63:0]     | Load writeback data
 *       input  | cm_ld_n_i [1:0]      | Number of loads committing this cycle
 *       input  | cm_st_i              | A store commits this cycle
 *       input  | st_head_i            | Oldest ROB entry is a store that may be written now
 *       input  | replay_v_i           | Replay taken (trains the wait table)
 *       input  | replay_pc_i [63:0]   | PC of the replayed load
 *       input  | ser_active_i         | Serialising instruction active; blocks memory issue
 *       output | lq_viol_o [1:0]      | Ordering violation of the oldest load [0] and next load [1]
 *       output | lq_exc_o [1:0]       | Exception on the oldest load [0] and next load [1]
 *       output | lq_hd_acc_o          | Oldest load exception is an access fault
 *       output | lq_hd_addr_o [63:0]  | Oldest load address
 *       output | sq_hd_exc_o, sq_hd_acc_o | Oldest store exception / access fault
 *       output | sq_hd_addr_o, sq_hd_data_o [63:0] | Oldest store address and data
 *       output | sq_hd_size_o [1:0]   | Oldest store size
 *       output | st_ok_o              | Oldest store has been written to memory
 *       output | st_active_o          | Oldest store write is in progress
 *       output | busy_o               | Data-memory request outstanding
 *       output | dmem_req_o, dmem_we_o | Data request and write enable
 *       output | dmem_addr_o, dmem_wdata_o [63:0] | Data address and write data
 *       output | dmem_size_o [1:0]    | Data access size
 *       input  | dmem_rvalid_i, dmem_err_i | Data response valid / error
 *       input  | dmem_rdata_i [63:0]  | Data response
 *       output | perf_fwd_o, perf_replay_o [31:0] | Store-forward and replay counters
 *
 * @rdesc Queue occupancy, completion/writeback events, commit-side head
 *        views, data-memory request and performance counters.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote Non-idempotent MMIO reads are not protected from
 *          speculation. One data-memory request is outstanding at a
 *          time; queues hold 8 entries each.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module iprv_lsu
  import iprv_pkg::*;
  import iprv_types_pkg::*;
(
  input  logic                   clk_i,
  input  logic                   rst_ni,
  input  logic                   flush_i,
  input  logic                   mp_i,
  input  logic [RW-1:0]             br_age_i,
  input  logic [RW-1:0]             rob_head_i,
  input  logic [1:0]             al_ld_i,
  input  logic [1:0]             al_st_i,
  input  logic [1:0][RW-1:0]        al_rob_i,
  input  logic [1:0][PW-1:0]     al_pdst_i,
  input  logic [1:0][2:0]        al_f3_i,
  input  logic [1:0][63:0]       al_pc_i,
  output logic [3:0]             lq_free_o,
  output logic [3:0]             sq_free_o,
  output logic [2:0]             lq_tail_o,
  output logic [2:0]             sq_tail_o,
  input  logic                   agu_v_i,
  input  logic                   agu_st_i,
  input  logic [2:0]             agu_id_i,
  input  logic [63:0]            agu_addr_i,
  input  logic [63:0]            agu_data_i,
  input  logic [1:0]             agu_size_i,
  input  logic                   agu_mis_i,
  output logic [1:0]             dn_v_o,
  output logic [1:0][RW-1:0]        dn_rob_o,
  output logic                   wb_v_o,
  output logic [PW-1:0]          wb_pdst_o,
  output logic [63:0]            wb_data_o,
  input  logic [1:0]             cm_ld_n_i,
  input  logic                   cm_st_i,
  input  logic                   st_head_i,
  input  logic                   replay_v_i,
  input  logic [63:0]            replay_pc_i,
  input  logic                   ser_active_i,
  output logic [1:0]             lq_viol_o,
  output logic [1:0]             lq_exc_o,
  output logic                   lq_hd_acc_o,
  output logic [63:0]            lq_hd_addr_o,
  output logic                   sq_hd_exc_o,
  output logic                   sq_hd_acc_o,
  output logic [63:0]            sq_hd_addr_o,
  output logic [63:0]            sq_hd_data_o,
  output logic [1:0]             sq_hd_size_o,
  output logic                   st_ok_o,
  output logic                   st_active_o,
  output logic                   busy_o,
  output logic                   dmem_req_o,
  output logic                   dmem_we_o,
  output logic [63:0]            dmem_addr_o,
  output logic [1:0]             dmem_size_o,
  output logic [63:0]            dmem_wdata_o,
  input  logic                   dmem_rvalid_i,
  input  logic                   dmem_err_i,
  input  logic [63:0]            dmem_rdata_i,
  output logic [31:0]            perf_fwd_o,
  output logic [31:0]            perf_replay_o
);
  localparam int NLQ = 8;
  localparam int NSQ = 8;

/********************************************************************\
 * @locroutine IPRVOOO | young | Entry is younger than a branch
 *
 * @desc
 *  Compares the age of a ROB entry (distance from the ROB head) with
 *  the age of a branch.
 *
 * @parm input logic [RW-1:0] | rob  | ROB index of the entry
 *       input logic [RW-1:0] | head | ROB head index
 *       input logic [RW-1:0] | bage | Age of the branch relative to head
 *
 * @rdesc 1'b1 if the entry is younger than the branch.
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
  function automatic logic young(input logic [RW-1:0] rob, input logic [RW-1:0] head, input logic [RW-1:0] bage);
    return (rob_idx_t'(rob - head) > bage);
  endfunction

/********************************************************************\
 * @locroutine IPRVOOO | bmask | Byte mask of an aligned access
 *
 * @desc
 *  Builds the mask of bytes touched by an aligned access within its
 *  8-byte block.
 *
 * @parm input logic [2:0] | off | Byte offset within the block
 *       input logic [1:0] | sz  | Access size 0=B 1=H 2=W 3=D
 *
 * @rdesc 8-bit byte-enable mask.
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
  function automatic logic [7:0] bmask(input logic [2:0] off, input logic [1:0] sz);
    logic [15:0] m;
    m = (16'd1 << (16'd1 << sz)) - 16'd1;
    return 8'(m << off);
  endfunction

/********************************************************************\
 * @locroutine IPRVOOO | ext | Sign/zero extend load data
 *
 * @desc
 *  Extends the low byte, halfword or word of the data to 64 bits per
 *  the load funct3 (sign-extended unless f3[2] selects unsigned).
 *
 * @parm input logic [63:0] | d  | Data aligned to bit 0
 *       input logic [2:0]  | f3 | Load funct3
 *
 * @rdesc 64-bit extended load value.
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
  function automatic logic [63:0] ext(input logic [63:0] d, input logic [2:0] f3);
    unique case (f3[1:0])
      2'd0:    return f3[2] ? {56'b0, d[7:0]}  : {{56{d[7]}},  d[7:0]};
      2'd1:    return f3[2] ? {48'b0, d[15:0]} : {{48{d[15]}}, d[15:0]};
      2'd2:    return f3[2] ? {32'b0, d[31:0]} : {{32{d[31]}}, d[31:0]};
      default: return d;
    endcase
  endfunction

/********************************************************************\
 * @locroutine IPRVOOO | wt_hash | Wait table index
 *
 * @desc
 *  Hashes PC bits [8:1] into a 4-bit index of the load wait table.
 *
 * @parm input logic [8:1] | pc | Load PC bits [8:1]
 *
 * @rdesc 4-bit wait table index.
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
  function automatic logic [3:0] wt_hash(input logic [8:1] pc);
    return pc[4:1] ^ pc[8:5];
  endfunction

  /* State */
  logic [3:0]      lq_head_q, lq_tail_q, sq_head_q, sq_tail_q;
  logic [3:0]      lq_cnt, sq_cnt;
  assign lq_cnt = lq_tail_q - lq_head_q;
  assign sq_cnt = sq_tail_q - sq_head_q;

  logic [NLQ-1:0]  lq_av_q, lq_st_q, lq_viol_q, lq_exc_q, lq_acc_q, lq_wait_q;
  logic [RW-1:0]      lq_rob_q  [NLQ];
  logic [PW-1:0]   lq_pdst_q [NLQ];
  logic [2:0]      lq_f3_q   [NLQ];
  logic [3:0]      lq_snap_q [NLQ];   /* SQ tail when the load was allocated (older stores = [sq_head, snap)) */
  logic [63:0]     lq_addr_q [NLQ];

  logic [NSQ-1:0]  sq_av_q, sq_exc_q, sq_acc_q;
  logic [RW-1:0]      sq_rob_q  [NSQ];
  logic [3:0]      sq_snap_q [NSQ];   /* LQ tail when the store was allocated (younger loads = [snap, lq_tail)) */
  logic [63:0]     sq_addr_q [NSQ];
  logic [63:0]     sq_data_q [NSQ];
  logic [1:0]      sq_size_q [NSQ];
  logic            sq_started_q, sq_ok_q;

  logic            busy_q, kind_q, fl_drop_q;
  logic [63:0]     ma_q, mw_q;
  logic [1:0]      ms_q;
  logic [2:0]      fl_lq_q, fl_f3_q;
  logic [RW-1:0]      fl_rob_q;
  logic [PW-1:0]   fl_pdst_q;

  logic            lres_v_q, lres_exc_q;
  logic [RW-1:0]      lres_rob_q;
  logic [PW-1:0]   lres_pdst_q;
  logic [63:0]     lres_data_q;

  logic [15:0]     wt_q;
  logic [15:0]     wt_cnt_q;

  /* Allocation ids */
  logic [2:0] lq_id [2];
  logic [2:0] sq_id [2];
  logic [3:0] ld_snap [2];
  logic [3:0] st_snap [2];
  always_comb begin
    lq_id[0]   = lq_tail_q[2:0];
    lq_id[1]   = lq_tail_q[2:0] + 3'(al_ld_i[0]);
    sq_id[0]   = sq_tail_q[2:0];
    sq_id[1]   = sq_tail_q[2:0] + 3'(al_st_i[0]);
    ld_snap[0] = sq_tail_q;
    ld_snap[1] = sq_tail_q + 4'(al_st_i[0]);
    st_snap[0] = lq_tail_q;
    st_snap[1] = lq_tail_q + 4'(al_ld_i[0]);
  end
  assign lq_free_o = 4'(NLQ) - lq_cnt;
  assign sq_free_o = 4'(NSQ) - sq_cnt;
  assign lq_tail_o = lq_tail_q[2:0];
  assign sq_tail_o = sq_tail_q[2:0];

  /* Mispredict kill: survivors form a prefix */
  logic [3:0] lq_tail_kill, sq_tail_kill;
  always_comb begin
    logic [3:0] ns, nq;
    logic [2:0] idx;
    ns = '0; nq = '0;
    for (int r = 0; r < NLQ; r++) begin
      idx = lq_head_q[2:0] + 3'(r);
      if (4'(r) < lq_cnt && !young(lq_rob_q[idx], rob_head_i, br_age_i)) ns = ns + 4'd1;
    end
    for (int r = 0; r < NSQ; r++) begin
      idx = sq_head_q[2:0] + 3'(r);
      if (4'(r) < sq_cnt && !young(sq_rob_q[idx], rob_head_i, br_age_i)) nq = nq + 4'd1;
    end
    lq_tail_kill = lq_head_q + ns;
    sq_tail_kill = sq_head_q + nq;
  end

  /* Head views for commit */
  logic [2:0] hl0, hl1, hs;
  assign hl0 = lq_head_q[2:0];
  assign hl1 = lq_head_q[2:0] + 3'd1;
  assign hs  = sq_head_q[2:0];
  assign lq_viol_o    = {lq_viol_q[hl1], lq_viol_q[hl0]};
  assign lq_exc_o     = {lq_exc_q[hl1], lq_exc_q[hl0]};
  assign lq_hd_acc_o  = lq_acc_q[hl0];
  assign lq_hd_addr_o = lq_addr_q[hl0];
  assign sq_hd_exc_o  = sq_exc_q[hs];
  assign sq_hd_acc_o  = sq_acc_q[hs];
  assign sq_hd_addr_o = sq_addr_q[hs];
  assign sq_hd_data_o = sq_data_q[hs];
  assign sq_hd_size_o = sq_size_q[hs];
  assign st_ok_o      = sq_ok_q;
  assign st_active_o  = sq_started_q;
  assign busy_o       = busy_q;

  assign dmem_req_o   = busy_q;
  assign dmem_we_o    = kind_q;
  assign dmem_addr_o  = ma_q;
  assign dmem_size_o  = ms_q;
  assign dmem_wdata_o = mw_q;

  /* Load candidate and store search */
  logic        cand_v, blocked, do_fwd, do_dmem, st_go;
  logic [2:0]  ci;
  logic [63:0] fwd_val;
  always_comb begin
    logic [2:0]  idx, j;
    logic [63:0] la, sa;
    logic [7:0]  lmask, smask;
    logic [3:0]  nold;
    logic        unk, m_v, m_cov, wait_eff, can_issue;
    logic [2:0]  m_j;

    cand_v = 1'b0; ci = '0;
    for (int r = NLQ - 1; r >= 0; r--) begin
      idx = lq_head_q[2:0] + 3'(r);
      if (4'(r) < lq_cnt && lq_av_q[idx] && !lq_st_q[idx] && !lq_exc_q[idx] &&
          !(mp_i && young(lq_rob_q[idx], rob_head_i, br_age_i))) begin
        cand_v = 1'b1; ci = idx;
      end
    end

    la    = lq_addr_q[ci];
    lmask = bmask(la[2:0], lq_f3_q[ci][1:0]);
    nold  = lq_snap_q[ci] - sq_head_q;
    wait_eff = lq_wait_q[ci];
    unk = 1'b0; m_v = 1'b0; m_cov = 1'b0; m_j = '0; sa = '0; smask = '0;
    for (int r = 0; r < NSQ; r++) begin
      j = sq_head_q[2:0] + 3'(r);
      if (4'(r) < nold) begin
        if (!sq_av_q[j]) begin
          if (wait_eff) unk = 1'b1;
        end else begin
          sa    = sq_addr_q[j];
          smask = bmask(sa[2:0], sq_size_q[j]);
          if (sa[63:3] == la[63:3] && (smask & lmask) != 8'd0) begin
            m_v   = 1'b1;
            m_j   = j;
            m_cov = ((smask & lmask) == lmask);
          end
        end
      end
    end
    blocked = unk || (m_v && !m_cov);
    st_go   = st_head_i && (sq_cnt != 4'd0) && sq_av_q[hs] && !sq_exc_q[hs] && !sq_started_q && !busy_q &&
              !ser_active_i && !flush_i;
    can_issue = cand_v && !busy_q && !ser_active_i && !st_go && !(agu_v_i && agu_st_i) && !flush_i;
    do_fwd    = can_issue && !blocked && m_v;
    do_dmem   = can_issue && !blocked && !m_v;
    fwd_val   = ext(sq_data_q[m_j] >> {la[2:0] - sq_addr_q[m_j][2:0], 3'b000}, lq_f3_q[ci]);
  end

  /* Completion / writeback outputs */
  logic lres_kill;
  assign lres_kill   = flush_i || (mp_i && young(lres_rob_q, rob_head_i, br_age_i));
  assign dn_v_o[0]   = agu_v_i && (agu_st_i || agu_mis_i);
  assign dn_rob_o[0] = agu_st_i ? sq_rob_q[agu_id_i] : lq_rob_q[agu_id_i];
  assign dn_v_o[1]   = lres_v_q && !lres_kill;
  assign dn_rob_o[1] = lres_rob_q;
  assign wb_v_o      = dn_v_o[1] && !lres_exc_q && (lres_pdst_q != '0);
  assign wb_pdst_o   = lres_pdst_q;
  assign wb_data_o   = lres_data_q;

  /* in-flight load response dropped (squashed or flushed while outstanding) */
  logic drop_now;
  assign drop_now = fl_drop_q || flush_i || (mp_i && young(fl_rob_q, rob_head_i, br_age_i));

  /* Sequential state */
  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      lq_head_q <= '0; lq_tail_q <= '0; sq_head_q <= '0; sq_tail_q <= '0;
      lq_av_q <= '0; lq_st_q <= '0; lq_viol_q <= '0; lq_exc_q <= '0; lq_acc_q <= '0; lq_wait_q <= '0;
      sq_av_q <= '0; sq_exc_q <= '0; sq_acc_q <= '0;
      sq_started_q <= 1'b0; sq_ok_q <= 1'b0;
      busy_q <= 1'b0; kind_q <= 1'b0; fl_drop_q <= 1'b0;
      lres_v_q <= 1'b0; lres_exc_q <= 1'b0;
      wt_q <= '0; wt_cnt_q <= '0;
      perf_fwd_o <= '0; perf_replay_o <= '0;
    end else begin
      lres_v_q <= 1'b0;
      wt_cnt_q <= wt_cnt_q + 16'd1;
      if (wt_cnt_q == '1) wt_q <= '0;

      /* allocation */
      for (int s = 0; s < 2; s++) begin
        if (al_ld_i[s]) begin
          lq_rob_q[lq_id[s]]  <= al_rob_i[s];
          lq_pdst_q[lq_id[s]] <= al_pdst_i[s];
          lq_f3_q[lq_id[s]]   <= al_f3_i[s];
          lq_snap_q[lq_id[s]] <= ld_snap[s];
          lq_av_q[lq_id[s]]   <= 1'b0;
          lq_st_q[lq_id[s]]   <= 1'b0;
          lq_viol_q[lq_id[s]] <= 1'b0;
          lq_exc_q[lq_id[s]]  <= 1'b0;
          lq_acc_q[lq_id[s]]  <= 1'b0;
          lq_wait_q[lq_id[s]] <= wt_q[wt_hash(al_pc_i[s][8:1])];
        end
        if (al_st_i[s]) begin
          sq_rob_q[sq_id[s]]  <= al_rob_i[s];
          sq_snap_q[sq_id[s]] <= st_snap[s];
          sq_av_q[sq_id[s]]   <= 1'b0;
          sq_exc_q[sq_id[s]]  <= 1'b0;
          sq_acc_q[sq_id[s]]  <= 1'b0;
        end
      end
      lq_tail_q <= lq_tail_q + 4'(al_ld_i[0]) + 4'(al_ld_i[1]);
      sq_tail_q <= sq_tail_q + 4'(al_st_i[0]) + 4'(al_st_i[1]);

      /* AGU result; a resolving store checks younger loads that already started */
      if (agu_v_i) begin
        if (agu_st_i) begin
          sq_addr_q[agu_id_i] <= agu_addr_i;
          sq_data_q[agu_id_i] <= agu_data_i;
          sq_size_q[agu_id_i] <= agu_size_i;
          sq_av_q[agu_id_i]   <= 1'b1;
          sq_exc_q[agu_id_i]  <= agu_mis_i;
          for (int r = 0; r < NLQ; r++) begin
            logic [2:0] idx;
            idx = lq_head_q[2:0] + 3'(r);
            if (4'(r) < lq_cnt && 4'(r) >= (sq_snap_q[agu_id_i] - lq_head_q) && lq_st_q[idx] &&
                lq_addr_q[idx][63:3] == agu_addr_i[63:3] &&
                (bmask(lq_addr_q[idx][2:0], lq_f3_q[idx][1:0]) & bmask(agu_addr_i[2:0], agu_size_i)) != 8'd0)
              lq_viol_q[idx] <= 1'b1;
          end
        end else begin
          lq_addr_q[agu_id_i] <= agu_addr_i;
          lq_av_q[agu_id_i]   <= 1'b1;
          lq_exc_q[agu_id_i]  <= agu_mis_i;
        end
      end

      /* load issue: forward from the SQ or go to the D-interface */
      if (do_fwd) begin
        lq_st_q[ci]  <= 1'b1;
        lres_v_q     <= 1'b1;
        lres_exc_q   <= 1'b0;
        lres_rob_q   <= lq_rob_q[ci];
        lres_pdst_q  <= lq_pdst_q[ci];
        lres_data_q  <= fwd_val;
        perf_fwd_o   <= perf_fwd_o + 32'd1;
      end
      if (do_dmem) begin
        lq_st_q[ci]  <= 1'b1;
        busy_q       <= 1'b1;
        kind_q       <= 1'b0;
        ma_q         <= lq_addr_q[ci];
        ms_q         <= lq_f3_q[ci][1:0];
        fl_lq_q      <= ci;
        fl_f3_q      <= lq_f3_q[ci];
        fl_rob_q     <= lq_rob_q[ci];
        fl_pdst_q    <= lq_pdst_q[ci];
        fl_drop_q    <= 1'b0;
      end
      if (st_go) begin
        busy_q       <= 1'b1;
        kind_q       <= 1'b1;
        ma_q         <= sq_addr_q[hs];
        ms_q         <= sq_size_q[hs];
        mw_q         <= sq_data_q[hs];
        sq_started_q <= 1'b1;
      end

      /* D-interface response */
      if (busy_q && !kind_q && drop_now) fl_drop_q <= 1'b1;
      if (busy_q && dmem_rvalid_i) begin
        busy_q <= 1'b0;
        if (kind_q) begin
          if (dmem_err_i) begin
            sq_exc_q[hs] <= 1'b1;
            sq_acc_q[hs] <= 1'b1;
          end else begin
            sq_ok_q <= 1'b1;
          end
        end else if (!drop_now) begin
          lres_v_q    <= 1'b1;
          lres_exc_q  <= dmem_err_i;
          lres_rob_q  <= fl_rob_q;
          lres_pdst_q <= fl_pdst_q;
          lres_data_q <= ext(dmem_rdata_i, fl_f3_q);
          if (dmem_err_i) begin
            lq_exc_q[fl_lq_q] <= 1'b1;
            lq_acc_q[fl_lq_q] <= 1'b1;
          end
        end
      end

      /* commit and replay bookkeeping */
      lq_head_q <= lq_head_q + 4'(cm_ld_n_i);
      if (cm_st_i) begin
        sq_head_q    <= sq_head_q + 4'd1;
        sq_started_q <= 1'b0;
        sq_ok_q      <= 1'b0;
      end
      if (replay_v_i) begin
        wt_q[wt_hash(replay_pc_i[8:1])] <= 1'b1;
        perf_replay_o <= perf_replay_o + 32'd1;
      end

      /* squash */
      if (mp_i) begin
        lq_tail_q <= lq_tail_kill;
        sq_tail_q <= sq_tail_kill;
      end
      if (flush_i) begin
        lq_head_q <= '0; lq_tail_q <= '0; sq_head_q <= '0; sq_tail_q <= '0;
        sq_started_q <= 1'b0; sq_ok_q <= 1'b0;
        lres_v_q <= 1'b0;
        if (busy_q) fl_drop_q <= 1'b1;
      end
    end
  end

endmodule
