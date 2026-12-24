/* MODULE NAME : iprv_ref_core.sv                                     */
/* PRODUCT(S)  : IP-RV-OOO                                            */
/*                                                                    */
/* MODULE DESCRIPTION :                                               */
/*      Single-issue, in-order, multi-cycle RV64IMAC (M/U) reference  */
/*      core used as an architectural golden model and as a test      */
/*      vehicle for the shared decode/ALU/MULDIV/CSR blocks.          */
/*                                                                    */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                          */
/*      iprv_ref_core                                                 */
/*      misaligned (function)                                         */
/*      raise (task)                                                  */
/*                                                                    */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_ref_core | Multi-cycle in-order RV64IMAC reference core
 *
 * @desc
 *  Executes one instruction at a time through a state machine:
 *  IRQ check, fetch, execute, memory access, multiply/divide, WFI,
 *  retire and trap. Compressed instructions are expanded before
 *  decode. Loads, stores and AMOs use a request/valid handshake on the
 *  data port; LR/SC is tracked with a single reservation. Traps are
 *  raised through the CSR unit. A retire/trap trace is produced for
 *  observation. The core is not pipelined.
 *
 * @parm parameter | RESET_PC | Program counter after reset
 *       parameter | HARTID   | Hart ID reported by the CSR unit
 *       input     | clk_i            | Clock
 *       input     | rst_ni           | Active-low synchronous reset
 *       output    | imem_req_o       | Instruction fetch request, held until imem_rvalid_i
 *       output    | imem_addr_o [63:0] | Fetch address (halfword aligned)
 *       input     | imem_rvalid_i    | Instruction response valid
 *       input     | imem_err_i       | Instruction access error
 *       input     | imem_rdata_i [31:0] | Instruction data at imem_addr_o
 *       output    | dmem_req_o       | Data request, held until dmem_rvalid_i
 *       output    | dmem_we_o        | Data write enable
 *       output    | dmem_addr_o [63:0] | Data address
 *       output    | dmem_size_o [1:0] | Access size 0=B 1=H 2=W 3=D
 *       output    | dmem_wdata_o [63:0] | Write data at bit 0
 *       input     | dmem_rvalid_i    | Data response valid
 *       input     | dmem_err_i       | Data access error
 *       input     | dmem_rdata_i [63:0] | Read data at bit 0
 *       input     | irq_msip_i, irq_mtip_i, irq_meip_i | Machine software/timer/external interrupts
 *       input     | time_i [63:0]    | Time counter value
 *       output    | wfi_sleeping_o   | Core is waiting in WFI
 *       output    | trace_valid_o    | Instruction retires this cycle
 *       output    | trace_pc_o [63:0], trace_insn_o [31:0] | Retiring PC and raw instruction
 *       output    | trace_rd_o [4:0], trace_rdval_o [63:0] | Destination register (0 if none) and value
 *       output    | trace_st_o, trace_st_addr_o [63:0], trace_st_data_o [63:0], trace_st_size_o [1:0] | Retiring store and its address, data, size
 *       output    | trace_trap_o, trace_cause_o [63:0], trace_tval_o [63:0] | Trap taken, cause and trap value
 *
 * @rdesc Memory request ports, WFI status and retire/trap trace.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote Not pipelined and not a PPA reference. Reset enters the IRQ
 *          check state.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module iprv_ref_core
  import iprv_pkg::*;
#(
  parameter logic [63:0] RESET_PC = 64'h0000_0000_8000_0000,
  parameter logic [63:0] HARTID   = 64'd0
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  /* Instruction memory */
  output logic        imem_req_o,
  output logic [63:0] imem_addr_o,
  input  logic        imem_rvalid_i,
  input  logic        imem_err_i,
  input  logic [31:0] imem_rdata_i,

  /* Data memory: size 0=B 1=H 2=W 3=D; wdata/rdata at bit 0 */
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

  output logic        trace_valid_o,
  output logic [63:0] trace_pc_o,
  output logic [31:0] trace_insn_o,
  output logic [4:0]  trace_rd_o,
  output logic [63:0] trace_rdval_o,
  output logic        trace_st_o,
  output logic [63:0] trace_st_addr_o,
  output logic [63:0] trace_st_data_o,
  output logic [1:0]  trace_st_size_o,
  output logic        trace_trap_o,
  output logic [63:0] trace_cause_o,
  output logic [63:0] trace_tval_o
);

  typedef enum logic [2:0] {ST_IRQ, ST_FETCH, ST_EXEC, ST_MEM, ST_MD, ST_WFI, ST_RET, ST_TRAP} state_e;

  state_e      state_q;
  logic [63:0] pc_q, npc_q, res_q;
  logic [31:0] raw_q;
  logic        is_c_q;
  logic [63:0] x_q [1:31];

  /* Instruction after RVC expansion */
  logic [31:0] insn_x;
  logic        c_illegal;
  iprv_rvc_expand u_rvc (.c_i(raw_q[15:0]), .insn_o(insn_x), .illegal_o(c_illegal));

  logic [31:0] insn;
  assign insn = is_c_q ? insn_x : raw_q;

  fu_e         fu;
  alu_op_e     alu_op;
  logic        alu_w, use_imm, wr_rd_dec;
  logic [63:0] imm;
  iprv_decode u_dec (.insn_i(insn), .fu_o(fu), .alu_op_o(alu_op), .alu_w_o(alu_w),
                     .use_imm_o(use_imm), .wr_rd_o(wr_rd_dec), .imm_o(imm));

  logic [4:0]  rd, rs1, rs2;
  logic [2:0]  f3;
  assign rd  = insn[11:7];
  assign rs1 = insn[19:15];
  assign rs2 = insn[24:20];
  assign f3  = insn[14:12];

  logic [63:0] rs1v, rs2v;
  assign rs1v = (rs1 == 5'd0) ? 64'd0 : x_q[rs1];
  assign rs2v = (rs2 == 5'd0) ? 64'd0 : x_q[rs2];

  logic [63:0] alu_y;
  iprv_alu u_alu (.op_i(alu_op), .w_i(alu_w), .a_i(rs1v), .b_i(use_imm ? imm : rs2v), .y_o(alu_y));

  logic [63:0] pc_plus, br_target, jalr_target, ea;
  assign pc_plus     = pc_q + (is_c_q ? 64'd2 : 64'd4);
  assign br_target   = pc_q + imm;
  assign jalr_target = (rs1v + imm) & ~64'd1;
  assign ea          = (fu == FU_AMO) ? rs1v : (rs1v + imm);

  logic br_taken;
  always_comb begin
    unique case (f3)
      3'b000:  br_taken = (rs1v == rs2v);
      3'b001:  br_taken = (rs1v != rs2v);
      3'b100:  br_taken = ($signed(rs1v) < $signed(rs2v));
      3'b101:  br_taken = ($signed(rs1v) >= $signed(rs2v));
      3'b110:  br_taken = (rs1v < rs2v);
      3'b111:  br_taken = (rs1v >= rs2v);
      default: br_taken = 1'b0;
    endcase
  end

  logic [63:0] csr_rdata, csr_trap_pc, csr_mepc, csr_irq_cause;
  logic        csr_exists, csr_irq_take, csr_irq_wake;
  priv_e       priv;
  logic        csr_tw;
  logic        csr_wr_en, csr_trap, csr_mret, instret_inc;
  logic [63:0] trap_cause_q, trap_tval_q, trap_epc_q;
  logic [63:0] csr_src, csr_new;
  logic        csr_do_write, csr_priv_ok, csr_ro_violation;
  logic [63:0] csr_wdata_q;
  logic        csr_we_q;

  iprv_csr #(.HARTID(HARTID)) u_csr (
    .clk_i, .rst_ni,
    .addr_i(insn[31:20]), .rdata_o(csr_rdata), .exists_o(csr_exists),
    .wr_en_i(csr_wr_en), .wr_data_i(csr_wdata_q),
    .trap_i(csr_trap), .trap_cause_i(trap_cause_q), .trap_epc_i(trap_epc_q),
    .trap_tval_i(trap_tval_q), .trap_pc_o(csr_trap_pc),
    .mret_i(csr_mret), .mepc_o(csr_mepc),
    .instret_inc_i({1'b0, instret_inc}),
    .irq_msip_i, .irq_mtip_i, .irq_meip_i, .time_i,
    .irq_take_o(csr_irq_take), .irq_cause_o(csr_irq_cause), .irq_wake_o(csr_irq_wake),
    .priv_o(priv),
    .tw_o(csr_tw)
  );

  assign csr_src          = f3[2] ? imm : rs1v;
  assign csr_do_write     = (f3[1:0] == 2'b01) || (rs1 != 5'd0);
  assign csr_priv_ok      = (priv == PRIV_M) || (insn[9:8] == 2'b00);
  assign csr_ro_violation = csr_do_write && (insn[31:30] == 2'b11);
  always_comb begin
    unique case (f3[1:0])
      2'b01:   csr_new = csr_src;
      2'b10:   csr_new = csr_rdata | csr_src;
      default: csr_new = csr_rdata & ~csr_src;
    endcase
  end

  /* Memory op state */
  logic [63:0] mem_addr_q, mem_wdata_q;
  logic [1:0]  mem_size_q;
  logic        mem_we_q, amo_phase_q, wr_q, mret_q, st_commit_q;
  logic        resv_valid_q;
  logic [63:0] resv_addr_q;
  logic [4:0]  amo_f5;
  assign amo_f5 = insn[31:27];

  /* AMO ALU */
  logic [63:0] ld_ext;
  logic [63:0] amo_old, amo_rhs, amo_new;
  logic        amo_w;
  assign amo_w   = (f3 == 3'b010);
  assign amo_old = ld_ext;
  assign amo_rhs = amo_w ? {{32{rs2v[31]}}, rs2v[31:0]} : rs2v;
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

  /* Load data extension */
  always_comb begin
    unique case (mem_size_q)
      2'd0:    ld_ext = f3[2] ? {56'b0, dmem_rdata_i[7:0]}  : {{56{dmem_rdata_i[7]}},  dmem_rdata_i[7:0]};
      2'd1:    ld_ext = f3[2] ? {48'b0, dmem_rdata_i[15:0]} : {{48{dmem_rdata_i[15]}}, dmem_rdata_i[15:0]};
      2'd2:    ld_ext = f3[2] ? {32'b0, dmem_rdata_i[31:0]} : {{32{dmem_rdata_i[31]}}, dmem_rdata_i[31:0]};
      default: ld_ext = dmem_rdata_i;
    endcase
  end

  /* MUL/DIV */
  logic        md_start, md_done;
  logic [63:0] md_result;
  iprv_muldiv u_md (.clk_i, .rst_ni, .start_i(md_start), .funct3_i(f3), .is_w_i(insn[3]),
                    .a_i(rs1v), .b_i(rs2v), .done_o(md_done), .result_o(md_result));
  assign md_start = (state_q == ST_EXEC) && (fu == FU_MUL || fu == FU_DIV) && !(c_illegal && is_c_q);

  logic [63:0] raw_tval;
  assign raw_tval = is_c_q ? {48'b0, raw_q[15:0]} : {32'b0, raw_q};

  /* Combinational outputs */
  assign imem_req_o   = (state_q == ST_FETCH);
  assign imem_addr_o  = pc_q;
  assign dmem_req_o   = (state_q == ST_MEM);
  assign dmem_we_o    = mem_we_q;
  assign dmem_addr_o  = mem_addr_q;
  assign dmem_size_o  = mem_size_q;
  assign dmem_wdata_o = mem_wdata_q;
  assign wfi_sleeping_o = (state_q == ST_WFI);

  assign csr_trap    = (state_q == ST_TRAP);
  assign csr_wr_en   = (state_q == ST_RET) && csr_we_q;
  assign csr_mret    = (state_q == ST_RET) && mret_q;
  assign instret_inc = (state_q == ST_RET);

  assign trace_valid_o   = (state_q == ST_RET);
  assign trace_pc_o      = pc_q;
  assign trace_insn_o    = raw_q;
  assign trace_rd_o      = (wr_q) ? rd : 5'd0;
  assign trace_rdval_o   = res_q;
  assign trace_st_o      = (state_q == ST_RET) && st_commit_q;
  assign trace_st_addr_o = mem_addr_q;
  assign trace_st_data_o = mem_wdata_q;
  assign trace_st_size_o = mem_size_q;
  assign trace_trap_o    = (state_q == ST_TRAP);
  assign trace_cause_o   = trap_cause_q;
  assign trace_tval_o    = trap_tval_q;

/********************************************************************\
 * @locroutine IPRVOOO | misaligned | Check access alignment for a size
 *
 * @desc
 *  Returns 1 when the address is not naturally aligned for the access
 *  size (byte, halfword, word, doubleword).
 *
 * @parm input logic [63:0] | a  | Access address
 *       input logic [1:0]  | sz | Access size 0=B 1=H 2=W 3=D
 *
 * @rdesc 1'b1 if the access is misaligned, otherwise 1'b0.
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

  logic [1:0] sz_dec;
  assign sz_dec = (fu == FU_AMO) ? ((f3 == 3'b010) ? 2'd2 : 2'd3) : f3[1:0];

/********************************************************************\
 * @locroutine IPRVOOO | raise | Latch trap information and enter the trap state
 *
 * @desc
 *  Records the trap cause, trap value and exception PC and moves the
 *  state machine to the trap state (nonblocking assignments).
 *
 * @parm input logic [63:0] | cause | Trap cause code
 *       input logic [63:0] | tval  | Trap value
 *       input logic [63:0] | epc   | PC saved as the exception PC
 *
 * @rdesc None
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote Must be called from the clocked state machine.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
  task automatic raise(input logic [63:0] cause, input logic [63:0] tval, input logic [63:0] epc);
    trap_cause_q <= cause;
    trap_tval_q  <= tval;
    trap_epc_q   <= epc;
    state_q      <= ST_TRAP;
  endtask

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      state_q      <= ST_IRQ;
      pc_q         <= RESET_PC;
      resv_valid_q <= 1'b0;
      wr_q         <= 1'b0;
      mret_q       <= 1'b0;
      csr_we_q     <= 1'b0;
      st_commit_q  <= 1'b0;
      mem_we_q     <= 1'b0;
      amo_phase_q  <= 1'b0;
    end else begin
      unique case (state_q)
        ST_IRQ: begin
          if (csr_irq_take) raise(csr_irq_cause, 64'd0, pc_q);
          else state_q <= ST_FETCH;
        end

        ST_FETCH: begin
          if (imem_rvalid_i) begin
            raw_q  <= imem_rdata_i;
            is_c_q <= (imem_rdata_i[1:0] != 2'b11);
            if (imem_err_i) raise(CAUSE_INSN_ACCESS, pc_q, pc_q);
            else state_q <= ST_EXEC;
          end
        end

        ST_EXEC: begin
          wr_q        <= wr_rd_dec;
          mret_q      <= 1'b0;
          csr_we_q    <= 1'b0;
          st_commit_q <= 1'b0;
          npc_q       <= pc_plus;
          amo_phase_q <= 1'b0;
          state_q     <= ST_RET;
          if (fu == FU_ILL || (is_c_q && c_illegal)) begin
            raise(CAUSE_ILLEGAL, raw_tval, pc_q);
          end else begin
            unique case (fu)
              FU_ALU:   res_q <= alu_y;
              FU_LUI:   res_q <= imm;
              FU_AUIPC: res_q <= pc_q + imm;
              FU_JAL:   begin res_q <= pc_plus; npc_q <= br_target; end
              FU_JALR:  begin res_q <= pc_plus; npc_q <= jalr_target; end
              FU_BRANCH: if (br_taken) npc_q <= br_target;
              FU_LOAD, FU_STORE: begin
                mem_addr_q  <= ea;
                mem_size_q  <= sz_dec;
                mem_we_q    <= (fu == FU_STORE);
                mem_wdata_q <= rs2v;
                if (misaligned(ea, sz_dec)) raise((fu == FU_STORE) ? CAUSE_ST_MISALIGN : CAUSE_LD_MISALIGN, ea, pc_q);
                else state_q <= ST_MEM;
              end
              FU_AMO: begin
                mem_addr_q  <= ea;
                mem_size_q  <= sz_dec;
                mem_wdata_q <= rs2v;
                if (amo_f5 == 5'b00010) begin
                  mem_we_q <= 1'b0;
                  if (misaligned(ea, sz_dec)) raise(CAUSE_LD_MISALIGN, ea, pc_q);
                  else state_q <= ST_MEM;
                end else if (misaligned(ea, sz_dec)) begin
                  raise(CAUSE_ST_MISALIGN, ea, pc_q);
                end else if (amo_f5 == 5'b00011) begin  /* SC */
                  if (resv_valid_q && resv_addr_q == ea) begin
                    mem_we_q    <= 1'b1;
                    amo_phase_q <= 1'b1;
                    res_q       <= 64'd0;
                    state_q     <= ST_MEM;
                  end else begin
                    res_q <= 64'd1;
                  end
                  resv_valid_q <= 1'b0;
                end else begin
                  mem_we_q <= 1'b0;
                  state_q  <= ST_MEM;
                end
              end
              FU_MUL, FU_DIV: state_q <= ST_MD;
              FU_CSR: begin
                if (!csr_exists || !csr_priv_ok || csr_ro_violation) begin
                  raise(CAUSE_ILLEGAL, raw_tval, pc_q);
                end else begin
                  res_q       <= csr_rdata;
                  csr_we_q    <= csr_do_write;
                  csr_wdata_q <= csr_new;
                end
              end
              FU_ECALL:  raise((priv == PRIV_U) ? CAUSE_ECALL_U : CAUSE_ECALL_M, 64'd0, pc_q);
              FU_EBREAK: raise(CAUSE_BREAKPOINT, pc_q, pc_q);
              FU_MRET: begin
                if (priv != PRIV_M) begin
                  raise(CAUSE_ILLEGAL, raw_tval, pc_q);
                end else begin
                  npc_q  <= csr_mepc;
                  mret_q <= 1'b1;
                end
              end
              FU_WFI: begin
                if (priv == PRIV_U && csr_tw) raise(CAUSE_ILLEGAL, raw_tval, pc_q);
                else state_q <= ST_WFI;
              end
              default: ;
            endcase
          end
        end

        ST_MEM: begin
          if (dmem_rvalid_i) begin
            if (dmem_err_i) begin
              raise(mem_we_q ? CAUSE_ST_ACCESS : ((fu == FU_AMO && amo_f5 != 5'b00010) ? CAUSE_ST_ACCESS : CAUSE_LD_ACCESS),
                    mem_addr_q, pc_q);
            end else if (fu == FU_LOAD) begin
              res_q   <= ld_ext;
              state_q <= ST_RET;
            end else if (fu == FU_STORE) begin
              st_commit_q <= 1'b1;
              state_q     <= ST_RET;
            end else if (amo_f5 == 5'b00010) begin  /* LR */
              res_q        <= ld_ext;
              resv_valid_q <= 1'b1;
              resv_addr_q  <= mem_addr_q;
              state_q      <= ST_RET;
            end else if (amo_f5 == 5'b00011) begin  /* SC store done */
              st_commit_q <= 1'b1;
              state_q     <= ST_RET;
            end else if (!amo_phase_q) begin  /* AMO load done -> store */
              res_q       <= ld_ext;
              mem_wdata_q <= amo_new;
              amo_phase_q <= 1'b1;
              mem_we_q    <= 1'b1;
            end else begin  /* AMO store done */
              st_commit_q <= 1'b1;
              state_q     <= ST_RET;
            end
          end
        end

        ST_MD: if (md_done) begin
          res_q   <= md_result;
          state_q <= ST_RET;
        end

        ST_WFI: if (csr_irq_wake) state_q <= ST_RET;

        ST_RET: begin
          if (wr_q && rd != 5'd0) x_q[rd] <= res_q;
          pc_q    <= npc_q;
          state_q <= ST_IRQ;
        end

        ST_TRAP: begin
          pc_q         <= csr_trap_pc;
          state_q      <= ST_IRQ;
          resv_valid_q <= 1'b0;
        end

        default: state_q <= ST_IRQ;
      endcase
    end
  end

endmodule
