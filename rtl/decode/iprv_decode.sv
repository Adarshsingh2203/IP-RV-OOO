/* MODULE NAME : iprv_decode.sv                                         */
/* PRODUCT(S)  : IP-RV-OOO                                              */
/*                                                                      */
/* MODULE DESCRIPTION :                                                 */
/*      Combinational RV64 instruction decoder (32-bit encodings).      */
/*                                                                      */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                            */
/*      iprv_decode (module)                                            */
/*                                                                      */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_decode | RV64 instruction decoder
 *
 * @desc
 *  Decodes a 32-bit instruction into a functional-unit class, ALU
 *  operation, word-op flag, immediate-operand select, destination
 *  write flag and the sign-extended immediate for the instruction
 *  format. Illegal or unsupported encodings yield FU_ILL.
 *
 * @parm logic [31:0]/in  | insn_i    | Instruction word
 * @parm fu_e/out         | fu_o      | Functional unit / instruction class
 * @parm alu_op_e/out     | alu_op_o  | ALU operation (for FU_ALU)
 * @parm logic/out        | alu_w_o   | 32-bit (W) operation
 * @parm logic/out        | use_imm_o | Second ALU operand is the immediate
 * @parm logic/out        | wr_rd_o   | Instruction writes rd
 * @parm logic [63:0]/out | imm_o     | Decoded immediate (I/S/B/U/J/CSR)
 *
 * @rdesc fu_o, alu_op_o, alu_w_o, use_imm_o, wr_rd_o and imm_o describe
 *        the decoded operation.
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
module iprv_decode
  import iprv_pkg::*;
(
  input  logic [31:0] insn_i,
  output fu_e         fu_o,
  output alu_op_e     alu_op_o,
  output logic        alu_w_o,
  output logic        use_imm_o,
  output logic        wr_rd_o,
  output logic [63:0] imm_o
);

  logic [6:0] opcode;
  logic [2:0] f3;
  logic [6:0] f7;

  assign opcode = insn_i[6:0];
  assign f3     = insn_i[14:12];
  assign f7     = insn_i[31:25];

  logic [63:0] imm_i, imm_s, imm_b, imm_u, imm_j, imm_z;
  assign imm_i = {{52{insn_i[31]}}, insn_i[31:20]};
  assign imm_s = {{52{insn_i[31]}}, insn_i[31:25], insn_i[11:7]};
  assign imm_b = {{51{insn_i[31]}}, insn_i[31], insn_i[7], insn_i[30:25], insn_i[11:8], 1'b0};
  assign imm_u = {{32{insn_i[31]}}, insn_i[31:12], 12'b0};
  assign imm_j = {{43{insn_i[31]}}, insn_i[31], insn_i[19:12], insn_i[20], insn_i[30:21], 1'b0};
  assign imm_z = {59'b0, insn_i[19:15]};

  always_comb begin
    fu_o      = FU_ILL;
    alu_op_o  = ALU_ADD;
    alu_w_o   = 1'b0;
    use_imm_o = 1'b0;
    wr_rd_o   = 1'b0;
    imm_o     = imm_i;

    unique case (opcode)
      7'b0110111: begin fu_o = FU_LUI;   imm_o = imm_u; wr_rd_o = 1'b1; end
      7'b0010111: begin fu_o = FU_AUIPC; imm_o = imm_u; wr_rd_o = 1'b1; end
      7'b1101111: begin fu_o = FU_JAL;   imm_o = imm_j; wr_rd_o = 1'b1; end
      7'b1100111: if (f3 == 3'b000) begin fu_o = FU_JALR; wr_rd_o = 1'b1; end
      7'b1100011: begin
        imm_o = imm_b;
        if (f3 != 3'b010 && f3 != 3'b011) fu_o = FU_BRANCH;
      end
      7'b0000011: begin
        if (f3 != 3'b111) begin fu_o = FU_LOAD; wr_rd_o = 1'b1; end
      end
      7'b0100011: begin
        imm_o = imm_s;
        if (f3[2] == 1'b0) fu_o = FU_STORE;
      end
      7'b0010011, 7'b0011011: begin
        fu_o      = FU_ALU;
        use_imm_o = 1'b1;
        wr_rd_o   = 1'b1;
        alu_w_o   = opcode[3];
        unique case (f3)
          3'b000: alu_op_o = ALU_ADD;
          3'b010: if (opcode[3]) fu_o = FU_ILL; else alu_op_o = ALU_SLT;
          3'b011: if (opcode[3]) fu_o = FU_ILL; else alu_op_o = ALU_SLTU;
          3'b100: if (opcode[3]) fu_o = FU_ILL; else alu_op_o = ALU_XOR;
          3'b110: if (opcode[3]) fu_o = FU_ILL; else alu_op_o = ALU_OR;
          3'b111: if (opcode[3]) fu_o = FU_ILL; else alu_op_o = ALU_AND;
          3'b001: begin
            alu_op_o = ALU_SLL;
            if (opcode[3] ? (f7 != 7'b0000000) : (insn_i[31:26] != 6'b000000)) fu_o = FU_ILL;
          end
          3'b101: begin
            if (opcode[3]) begin
              if (f7 == 7'b0000000) alu_op_o = ALU_SRL;
              else if (f7 == 7'b0100000) alu_op_o = ALU_SRA;
              else fu_o = FU_ILL;
            end else begin
              if (insn_i[31:26] == 6'b000000) alu_op_o = ALU_SRL;
              else if (insn_i[31:26] == 6'b010000) alu_op_o = ALU_SRA;
              else fu_o = FU_ILL;
            end
          end
          default: fu_o = FU_ILL;
        endcase
      end
      7'b0110011, 7'b0111011: begin
        wr_rd_o = 1'b1;
        alu_w_o = opcode[3];
        if (f7 == 7'b0000001) begin
          if (opcode[3] && (f3 == 3'b001 || f3 == 3'b010 || f3 == 3'b011)) fu_o = FU_ILL;
          else fu_o = f3[2] ? FU_DIV : FU_MUL;
        end else if (f7 == 7'b0000000 || f7 == 7'b0100000) begin
          fu_o = FU_ALU;
          unique case (f3)
            3'b000: alu_op_o = (f7[5]) ? ALU_SUB : ALU_ADD;
            3'b001: begin alu_op_o = ALU_SLL; if (f7[5]) fu_o = FU_ILL; end
            3'b010: begin alu_op_o = ALU_SLT; if (f7[5] || opcode[3]) fu_o = FU_ILL; end
            3'b011: begin alu_op_o = ALU_SLTU; if (f7[5] || opcode[3]) fu_o = FU_ILL; end
            3'b100: begin alu_op_o = ALU_XOR; if (f7[5] || opcode[3]) fu_o = FU_ILL; end
            3'b101: alu_op_o = f7[5] ? ALU_SRA : ALU_SRL;
            3'b110: begin alu_op_o = ALU_OR; if (f7[5] || opcode[3]) fu_o = FU_ILL; end
            3'b111: begin alu_op_o = ALU_AND; if (f7[5] || opcode[3]) fu_o = FU_ILL; end
          endcase
        end
      end
      7'b0101111: begin
        if (f3 == 3'b010 || f3 == 3'b011) begin
          unique case (insn_i[31:27])
            5'b00010: if (insn_i[24:20] == 5'd0) begin fu_o = FU_AMO; wr_rd_o = 1'b1; end
            5'b00011, 5'b00001, 5'b00000, 5'b00100, 5'b01100,
            5'b01000, 5'b10000, 5'b10100, 5'b11000, 5'b11100: begin fu_o = FU_AMO; wr_rd_o = 1'b1; end
            default: ;
          endcase
        end
      end
      7'b0001111: if (f3 == 3'b000 || f3 == 3'b001) fu_o = FU_FENCE;
      7'b1110011: begin
        imm_o = imm_z;
        if (f3 == 3'b000) begin
          unique case (insn_i)
            32'h0000_0073: fu_o = FU_ECALL;
            32'h0010_0073: fu_o = FU_EBREAK;
            32'h3020_0073: fu_o = FU_MRET;
            32'h1050_0073: fu_o = FU_WFI;
            default: ;
          endcase
        end else if (f3 != 3'b100) begin
          fu_o    = FU_CSR;
          wr_rd_o = 1'b1;
        end
      end
      default: ;
    endcase
  end

endmodule
