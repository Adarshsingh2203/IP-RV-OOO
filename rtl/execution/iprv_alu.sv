/* MODULE NAME : iprv_alu.sv                                            */
/* PRODUCT(S)  : IP-RV-OOO                                              */
/*                                                                      */
/* MODULE DESCRIPTION :                                                 */
/*      Combinational 64-bit integer ALU with 32-bit (W) variants.      */
/*                                                                      */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                            */
/*      iprv_alu (module)                                               */
/*                                                                      */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_alu | 64-bit integer ALU
 *
 * @desc
 *  Performs add, sub, shifts, set-less-than and logic operations on
 *  64-bit operands. When w_i is set the operation is done on the low
 *  32 bits and the result is sign-extended to 64 bits. Shift amounts
 *  come from b_i[5:0] (b_i[4:0] for W ops).
 *
 * @parm alu_op_e/in      | op_i | ALU operation
 * @parm logic/in         | w_i  | 32-bit word operation
 * @parm logic [63:0]/in  | a_i  | Operand A
 * @parm logic [63:0]/in  | b_i  | Operand B (or shift amount)
 * @parm logic [63:0]/out | y_o  | Result
 *
 * @rdesc y_o holds the (sign-extended for W ops) result; zero for
 *        unrecognised operations.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote SLT/SLTU have no W variant; w_i is applied only to the 32-bit
 *          result path.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module iprv_alu
  import iprv_pkg::*;
(
  input  alu_op_e     op_i,
  input  logic        w_i,
  input  logic [63:0] a_i,
  input  logic [63:0] b_i,
  output logic [63:0] y_o
);

  logic [63:0] r64;
  logic [31:0] r32;
  logic [5:0]  sh64;
  logic [4:0]  sh32;
  logic signed [63:0] a_s;
  logic signed [31:0] a32_s;

  assign sh64  = b_i[5:0];
  assign sh32  = b_i[4:0];
  assign a_s   = $signed(a_i);
  assign a32_s = $signed(a_i[31:0]);

  always_comb begin
    r64 = 64'h0;
    r32 = 32'h0;
    unique case (op_i)
      ALU_ADD:  begin r64 = a_i + b_i;                  r32 = a_i[31:0] + b_i[31:0]; end
      ALU_SUB:  begin r64 = a_i - b_i;                  r32 = a_i[31:0] - b_i[31:0]; end
      ALU_SLL:  begin r64 = a_i << sh64;                r32 = a_i[31:0] << sh32; end
      ALU_SLT:  begin r64 = {63'b0, a_s < $signed(b_i)}; end
      ALU_SLTU: begin r64 = {63'b0, a_i < b_i}; end
      ALU_XOR:  begin r64 = a_i ^ b_i; end
      ALU_SRL:  begin r64 = a_i >> sh64;                r32 = a_i[31:0] >> sh32; end
      ALU_SRA:  begin r64 = 64'(a_s >>> sh64);          r32 = 32'(a32_s >>> sh32); end
      ALU_OR:   begin r64 = a_i | b_i; end
      ALU_AND:  begin r64 = a_i & b_i; end
      default:  begin end
    endcase
  end

  assign y_o = w_i ? {{32{r32[31]}}, r32} : r64;

endmodule
