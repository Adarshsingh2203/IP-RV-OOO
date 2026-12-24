/* MODULE NAME : iprv_exec_int.sv                                       */
/* PRODUCT(S)  : IP-RV-OOO                                              */
/*                                                                      */
/* MODULE DESCRIPTION :                                                 */
/*      Combinational integer execution slice: ALU, result mux and      */
/*      branch/jump resolution.                                         */
/*                                                                      */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                            */
/*      iprv_exec_int (module)                                          */
/*                                                                      */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_exec_int | Integer execution slice
 *
 * @desc
 *  Computes the result for ALU, LUI, AUIPC, JAL and JALR operations
 *  and resolves branches (BEQ/BNE/BLT/BGE/BLTU/BGEU by funct3). Also
 *  produces the next PC and whether the instruction is a taken
 *  control transfer. Fall-through PC advances by 2 for compressed
 *  and 4 for normal instructions.
 *
 * @parm fu_e/in          | fu_i      | Functional unit / instruction class
 * @parm alu_op_e/in      | op_i      | ALU operation
 * @parm logic/in         | w_i       | 32-bit word operation
 * @parm logic/in         | use_imm_i | ALU operand B is imm_i
 * @parm logic [63:0]/in  | imm_i     | Decoded immediate
 * @parm logic [63:0]/in  | pc_i      | PC of the instruction
 * @parm logic/in         | is_c_i    | Instruction is compressed (2 bytes)
 * @parm logic [2:0]/in   | f3_i      | funct3 (branch condition select)
 * @parm logic [63:0]/in  | a_i       | Source operand 1
 * @parm logic [63:0]/in  | b_i       | Source operand 2
 * @parm logic [63:0]/out | res_o     | Result written to rd (link address
 *                                      for JAL/JALR)
 * @parm logic/out        | is_ctl_o  | Instruction is a branch or jump
 * @parm logic/out        | taken_o   | Control transfer is taken
 * @parm logic [63:0]/out | next_pc_o | Next PC
 *
 * @rdesc res_o, is_ctl_o, taken_o and next_pc_o describe the outcome.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote JALR target has bit 0 cleared.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module iprv_exec_int
  import iprv_pkg::*;
(
  input  fu_e         fu_i,
  input  alu_op_e     op_i,
  input  logic        w_i,
  input  logic        use_imm_i,
  input  logic [63:0] imm_i,
  input  logic [63:0] pc_i,
  input  logic        is_c_i,
  input  logic [2:0]  f3_i,
  input  logic [63:0] a_i,
  input  logic [63:0] b_i,
  output logic [63:0] res_o,
  output logic        is_ctl_o,
  output logic        taken_o,
  output logic [63:0] next_pc_o
);

  logic [63:0] alu_y, pc_plus;
  iprv_alu u_alu (.op_i, .w_i, .a_i, .b_i(use_imm_i ? imm_i : b_i), .y_o(alu_y));

  assign pc_plus = pc_i + (is_c_i ? 64'd2 : 64'd4);

  logic br_taken;
  always_comb begin
    unique case (f3_i)
      3'b000:  br_taken = (a_i == b_i);
      3'b001:  br_taken = (a_i != b_i);
      3'b100:  br_taken = ($signed(a_i) < $signed(b_i));
      3'b101:  br_taken = ($signed(a_i) >= $signed(b_i));
      3'b110:  br_taken = (a_i < b_i);
      3'b111:  br_taken = (a_i >= b_i);
      default: br_taken = 1'b0;
    endcase
  end

  always_comb begin
    res_o     = 64'd0;
    next_pc_o = pc_plus;
    is_ctl_o  = 1'b0;
    taken_o   = 1'b0;
    unique case (fu_i)
      FU_ALU:    res_o = alu_y;
      FU_LUI:    res_o = imm_i;
      FU_AUIPC:  res_o = pc_i + imm_i;
      FU_JAL:    begin res_o = pc_plus; next_pc_o = pc_i + imm_i; is_ctl_o = 1'b1; taken_o = 1'b1; end
      FU_JALR:   begin res_o = pc_plus; next_pc_o = (a_i + imm_i) & ~64'd1; is_ctl_o = 1'b1; taken_o = 1'b1; end
      FU_BRANCH: begin next_pc_o = br_taken ? (pc_i + imm_i) : pc_plus; is_ctl_o = 1'b1; taken_o = br_taken; end
      default:   ;
    endcase
  end

endmodule
