/* MODULE NAME : iprv_csr.sv                                            */
/* PRODUCT(S)  : IP-RV-OOO                                              */
/*                                                                      */
/* MODULE DESCRIPTION :                                                 */
/*      Machine/User-mode CSR file: reads are combinational, writes,    */
/*      traps and mret are applied on the clock edge.                   */
/*                                                                      */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                            */
/*      iprv_csr (module)                                               */
/*                                                                      */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_csr | Machine/User-mode CSR file
 *
 * @desc
 *  Implements mstatus, misa, mie, mip, mtvec, mscratch, mepc, mcause,
 *  mtval, the counters (mcycle, minstret, time, HPM range) and the ID
 *  registers. Reads are combinational on addr_i; CSR writes, trap entry
 *  and mret update state on the rising clock edge. Also computes the
 *  trap vector, pending-interrupt status and current privilege level.
 *
 * @parm logic [63:0]/param | HARTID         | Value returned by mhartid
 * @parm logic/in           | clk_i          | Clock
 * @parm logic/in           | rst_ni         | Synchronous active-low reset
 * @parm logic [11:0]/in    | addr_i         | CSR address for read/write
 * @parm logic [63:0]/out   | rdata_o        | Read data for addr_i
 * @parm logic/out          | exists_o       | CSR exists and is accessible
 *                                             at the current privilege
 * @parm logic/in           | wr_en_i        | CSR write enable
 * @parm logic [63:0]/in    | wr_data_i      | CSR write data
 * @parm logic/in           | trap_i         | Trap taken this cycle
 * @parm logic [63:0]/in    | trap_cause_i   | Trap cause (mcause value)
 * @parm logic [63:0]/in    | trap_epc_i     | PC saved to mepc on trap
 * @parm logic [63:0]/in    | trap_tval_i    | Value saved to mtval on trap
 * @parm logic [63:0]/out   | trap_pc_o      | Trap handler target PC
 * @parm logic/in           | mret_i         | mret executed this cycle
 * @parm logic [63:0]/out   | mepc_o         | Current mepc (mret target)
 * @parm logic [1:0]/in     | instret_inc_i  | Instructions retired this cycle
 * @parm logic/in           | irq_msip_i     | Machine software interrupt
 * @parm logic/in           | irq_mtip_i     | Machine timer interrupt
 * @parm logic/in           | irq_meip_i     | Machine external interrupt
 * @parm logic [63:0]/in    | time_i         | Platform time value (time CSR)
 * @parm logic/out          | irq_take_o     | Pending enabled interrupt can
 *                                             be taken now
 * @parm logic [63:0]/out   | irq_cause_o    | Cause of highest-priority
 *                                             pending interrupt
 * @parm logic/out          | irq_wake_o     | Enabled interrupt pending
 *                                             (wakes from WFI)
 * @parm priv_e/out         | priv_o         | Current privilege level
 * @parm logic/out          | tw_o           | mstatus.TW (trap WFI) bit
 *
 * @rdesc rdata_o/exists_o (read), trap_pc_o/mepc_o (trap flow),
 *        irq_take_o/irq_cause_o/irq_wake_o (interrupts), priv_o/tw_o.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote mip is read-only and driven from the irq inputs. Vectored
 *          mtvec applies only to interrupts. mepc bit 0 is forced to 0.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module iprv_csr
  import iprv_pkg::*;
#(
  parameter logic [63:0] HARTID = 64'd0
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  input  logic [11:0] addr_i,
  output logic [63:0] rdata_o,
  output logic        exists_o,

  input  logic        wr_en_i,
  input  logic [63:0] wr_data_i,

  input  logic        trap_i,
  input  logic [63:0] trap_cause_i,
  input  logic [63:0] trap_epc_i,
  input  logic [63:0] trap_tval_i,
  output logic [63:0] trap_pc_o,

  input  logic        mret_i,
  output logic [63:0] mepc_o,

  input  logic [1:0]  instret_inc_i,

  input  logic        irq_msip_i,
  input  logic        irq_mtip_i,
  input  logic        irq_meip_i,
  input  logic [63:0] time_i,
  output logic        irq_take_o,
  output logic [63:0] irq_cause_o,
  output logic        irq_wake_o,

  output priv_e       priv_o,
  output logic        tw_o
);

  priv_e       priv_q;
  logic        mie_q, mpie_q, tw_q;
  priv_e       mpp_q;
  logic [63:0] mtvec_q, mscratch_q, mepc_q, mcause_q, mtval_q;
  logic [11:0] mie_csr_q;       /* only bits 3, 7, 11 are used */
  logic [2:0]  mcounteren_q;
  logic [2:0]  mcountinh_q;
  logic [63:0] mcycle_q, minstret_q;

  logic [63:0] mip_v;
  assign mip_v = {52'b0, irq_meip_i, 3'b0, irq_mtip_i, 3'b0, irq_msip_i, 3'b0};

  logic [63:0] mstatus_v;
  assign mstatus_v = {30'b0, 2'b10, 10'b0, tw_q, 8'b0, mpp_q[1:0] == 2'b11 ? 2'b11 : 2'b00, 3'b0, mpie_q, 3'b0, mie_q, 3'b0};

  logic [63:0] pend;
  assign pend        = mip_v & {52'b0, mie_csr_q};
  assign irq_wake_o  = |pend;
  assign irq_take_o  = irq_wake_o && (mie_q || priv_q == PRIV_U);
  assign irq_cause_o = pend[11] ? CAUSE_INT_MEI : (pend[3] ? CAUSE_INT_MSI : CAUSE_INT_MTI);

  assign priv_o = priv_q;
  assign tw_o   = tw_q;
  assign mepc_o = mepc_q;

  logic is_hpm;
  assign is_hpm = (addr_i >= 12'hB03 && addr_i <= 12'hB1F) ||
                  (addr_i >= 12'h323 && addr_i <= 12'h33F) ||
                  (addr_i >= 12'hC03 && addr_i <= 12'hC1F);

  logic user_cnt_ok;
  always_comb begin
    user_cnt_ok = 1'b1;
    if (priv_q == PRIV_U) begin
      unique case (addr_i)
        CSR_CYCLE:   user_cnt_ok = mcounteren_q[0];
        CSR_TIME:    user_cnt_ok = mcounteren_q[1];
        CSR_INSTRET: user_cnt_ok = mcounteren_q[2];
        default:     user_cnt_ok = (addr_i inside {[12'hC03:12'hC1F]}) ? 1'b0 : 1'b1;
      endcase
    end
  end

  always_comb begin
    exists_o = 1'b1;
    rdata_o  = 64'h0;
    unique case (addr_i)
      CSR_MSTATUS:    rdata_o = mstatus_v;
      CSR_MISA:       rdata_o = MISA_VALUE;
      CSR_MIE:        rdata_o = {52'b0, mie_csr_q};
      CSR_MTVEC:      rdata_o = mtvec_q;
      CSR_MCOUNTEREN: rdata_o = {61'b0, mcounteren_q};
      CSR_MCOUNTINH:  rdata_o = {61'b0, mcountinh_q};
      CSR_MSCRATCH:   rdata_o = mscratch_q;
      CSR_MEPC:       rdata_o = mepc_q;
      CSR_MCAUSE:     rdata_o = mcause_q;
      CSR_MTVAL:      rdata_o = mtval_q;
      CSR_MIP:        rdata_o = mip_v;
      CSR_MCYCLE:     rdata_o = mcycle_q;
      CSR_MINSTRET:   rdata_o = minstret_q;
      CSR_CYCLE:      begin rdata_o = mcycle_q;   exists_o = user_cnt_ok; end
      CSR_TIME:       begin rdata_o = time_i;     exists_o = user_cnt_ok; end
      CSR_INSTRET:    begin rdata_o = minstret_q; exists_o = user_cnt_ok; end
      CSR_MVENDORID:  rdata_o = 64'h0;
      CSR_MARCHID:    rdata_o = 64'h5;  /* matches Spike's marchid */
      CSR_MIMPID:     rdata_o = 64'h0;
      CSR_MHARTID:    rdata_o = HARTID;
      default: begin
        if (is_hpm) exists_o = user_cnt_ok;
        else        exists_o = 1'b0;
      end
    endcase
  end

  logic [63:0] vec_off;
  assign vec_off   = {56'b0, trap_cause_i[5:0], 2'b00};
  assign trap_pc_o = (mtvec_q[0] && trap_cause_i[63]) ? ({mtvec_q[63:2], 2'b00} + vec_off)
                                                      : {mtvec_q[63:2], 2'b00};

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      priv_q       <= PRIV_M;
      mie_q        <= 1'b0;
      mpie_q       <= 1'b0;
      mpp_q        <= PRIV_M;
      tw_q         <= 1'b0;
      mtvec_q      <= 64'h0;
      mscratch_q   <= 64'h0;
      mepc_q       <= 64'h0;
      mcause_q     <= 64'h0;
      mtval_q      <= 64'h0;
      mie_csr_q    <= 12'h0;
      mcounteren_q <= 3'h0;
      mcountinh_q  <= 3'h0;
      mcycle_q     <= 64'h0;
      minstret_q   <= 64'h0;
    end else begin
      if (!mcountinh_q[0]) mcycle_q <= mcycle_q + 64'd1;
      if (instret_inc_i != 2'b00 && !mcountinh_q[2]) minstret_q <= minstret_q + 64'(instret_inc_i);

      if (wr_en_i) begin
        unique case (addr_i)
          CSR_MSTATUS: begin
            mie_q  <= wr_data_i[3];
            mpie_q <= wr_data_i[7];
            mpp_q  <= (wr_data_i[12:11] == 2'b11) ? PRIV_M : PRIV_U;
            tw_q   <= wr_data_i[21];
          end
          CSR_MIE:        mie_csr_q    <= {wr_data_i[11], 3'b0, wr_data_i[7], 3'b0, wr_data_i[3], 3'b0};
          CSR_MTVEC:      mtvec_q      <= {wr_data_i[63:2], 1'b0, wr_data_i[0]};
          CSR_MCOUNTEREN: mcounteren_q <= wr_data_i[2:0];
          CSR_MCOUNTINH:  mcountinh_q  <= wr_data_i[2:0];
          CSR_MSCRATCH:   mscratch_q   <= wr_data_i;
          CSR_MEPC:       mepc_q       <= {wr_data_i[63:1], 1'b0};
          CSR_MCAUSE:     mcause_q     <= wr_data_i;
          CSR_MTVAL:      mtval_q      <= wr_data_i;
          CSR_MCYCLE:     mcycle_q     <= wr_data_i;
          CSR_MINSTRET:   minstret_q   <= wr_data_i;
          default: ;
        endcase
      end

      if (trap_i) begin
        mepc_q   <= {trap_epc_i[63:1], 1'b0};
        mcause_q <= trap_cause_i;
        mtval_q  <= trap_tval_i;
        mpie_q   <= mie_q;
        mie_q    <= 1'b0;
        mpp_q    <= priv_q;
        priv_q   <= PRIV_M;
      end else if (mret_i) begin
        mie_q  <= mpie_q;
        mpie_q <= 1'b1;
        priv_q <= mpp_q;
        mpp_q  <= PRIV_U;
      end
    end
  end

endmodule
