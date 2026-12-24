/* MODULE NAME : iprv_muldiv.sv                                         */
/* PRODUCT(S)  : IP-RV-OOO                                              */
/*                                                                      */
/* MODULE DESCRIPTION :                                                 */
/*      RV64M multiplier/divider unit.                                  */
/*                                                                      */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                            */
/*      iprv_muldiv (module)                                            */
/*                                                                      */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_muldiv | RV64M multiplier/divider
 *
 * @desc
 *  start_i pulses with the operands; done_o pulses when result_o is
 *  valid. MUL/MULH/MULHSU/MULHU complete one cycle after start. DIV,
 *  DIVU, REM and REMU use a radix-2 restoring divider taking 66
 *  cycles. Division by zero returns all ones (quotient) or the
 *  dividend (remainder). W variants operate on the low 32 bits and
 *  sign-extend the result.
 *
 * @parm logic/in         | clk_i    | Clock
 * @parm logic/in         | rst_ni   | Synchronous active-low reset
 * @parm logic/in         | start_i  | Start pulse; operands are sampled
 * @parm logic [2:0]/in   | funct3_i | M-extension funct3 operation select
 * @parm logic/in         | is_w_i   | 32-bit word operation
 * @parm logic [63:0]/in  | a_i      | Operand A (rs1)
 * @parm logic [63:0]/in  | b_i      | Operand B (rs2)
 * @parm logic/out        | done_o   | Result valid pulse
 * @parm logic [63:0]/out | result_o | Result (held until next operation)
 *
 * @rdesc done_o pulses when result_o is valid.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote Only one operation may be in flight; start_i must not be
 *          issued while a divide is busy. Signed overflow
 *          (most-negative / -1) follows from the two's-complement flow.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module iprv_muldiv (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        start_i,
  input  logic [2:0]  funct3_i,
  input  logic        is_w_i,
  input  logic [63:0] a_i,
  input  logic [63:0] b_i,
  output logic        done_o,
  output logic [63:0] result_o
);

  /* Multiply */
  logic signed [64:0]  ma, mb;
  logic signed [129:0] prod;
  logic [63:0]         mul_res;
  assign ma      = $signed({(funct3_i != 3'd3) & a_i[63], a_i});
  assign mb      = $signed({(funct3_i == 3'd1) & b_i[63], b_i});
  assign prod    = ma * mb;
  assign mul_res = (funct3_i == 3'd0) ? prod[63:0] : prod[127:64];

  /* Divide */
  logic        is_signed;
  logic [63:0] da, db;
  assign is_signed = (funct3_i == 3'd4) || (funct3_i == 3'd6);
  assign da = is_w_i ? (is_signed ? {{32{a_i[31]}}, a_i[31:0]} : {32'b0, a_i[31:0]}) : a_i;
  assign db = is_w_i ? (is_signed ? {{32{b_i[31]}}, b_i[31:0]} : {32'b0, b_i[31:0]}) : b_i;

  logic        busy_q, done_q;
  logic [6:0]  cnt_q;
  logic [63:0] quo_q, rem_q, dvs_q, res_q;
  logic        neg_q_q, neg_r_q, want_rem_q, w_q;
  logic [64:0] rem_sh;
  logic        ge;

  assign rem_sh = {rem_q, quo_q[63]};
  assign ge     = (rem_sh >= {1'b0, dvs_q});

  logic [63:0] q_fin, r_fin, div_out;
  assign q_fin   = neg_q_q ? (~quo_q + 64'd1) : quo_q;
  assign r_fin   = neg_r_q ? (~rem_q + 64'd1) : rem_q;
  assign div_out = want_rem_q ? r_fin : q_fin;

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      busy_q <= 1'b0;
      done_q <= 1'b0;
    end else begin
      done_q <= 1'b0;
      if (start_i) begin
        if (funct3_i[2] == 1'b0) begin
          res_q  <= is_w_i ? {{32{mul_res[31]}}, mul_res[31:0]} : mul_res;
          done_q <= 1'b1;
        end else if (db == 64'd0) begin
          res_q  <= funct3_i[1] ? (is_w_i ? {{32{da[31]}}, da[31:0]} : da) : 64'hFFFF_FFFF_FFFF_FFFF;
          done_q <= 1'b1;
        end else begin
          busy_q     <= 1'b1;
          cnt_q      <= 7'd64;
          rem_q      <= 64'd0;
          quo_q      <= (is_signed && da[63]) ? (~da + 64'd1) : da;
          dvs_q      <= (is_signed && db[63]) ? (~db + 64'd1) : db;
          neg_q_q    <= is_signed && (da[63] ^ db[63]);
          neg_r_q    <= is_signed && da[63];
          want_rem_q <= funct3_i[1];
          w_q        <= is_w_i;
        end
      end else if (busy_q) begin
        if (cnt_q != 7'd0) begin
          cnt_q <= cnt_q - 7'd1;
          quo_q <= {quo_q[62:0], ge};
          rem_q <= ge ? 64'(rem_sh - {1'b0, dvs_q}) : rem_sh[63:0];
        end else begin
          busy_q <= 1'b0;
          res_q  <= w_q ? {{32{div_out[31]}}, div_out[31:0]} : div_out;
          done_q <= 1'b1;
        end
      end
    end
  end

  assign done_o   = done_q;
  assign result_o = res_q;

endmodule
