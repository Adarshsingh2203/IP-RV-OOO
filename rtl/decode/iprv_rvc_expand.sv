/* MODULE NAME : iprv_rvc_expand.sv                                     */
/* PRODUCT(S)  : IP-RV-OOO                                              */
/*                                                                      */
/* MODULE DESCRIPTION :                                                 */
/*      RV64C compressed-instruction expander producing the equivalent  */
/*      32-bit RV64I/M encoding.                                        */
/*                                                                      */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                            */
/*      iprv_rvc_expand (module)                                        */
/*      i_type (function)                                               */
/*      s_type (function)                                               */
/*      r_type (function)                                               */
/*                                                                      */

/********************************************************************\
 * @locroutine IPRVOOO | iprv_rvc_expand | RV64C to 32-bit expander
 *
 * @desc
 *  Combinationally expands a 16-bit compressed instruction into the
 *  equivalent 32-bit RV64I/M instruction and flags reserved or
 *  unsupported encodings as illegal.
 *
 * @parm logic [15:0]/in | c_i       | Compressed instruction
 * @parm logic [31:0]/out| insn_o    | Expanded 32-bit instruction
 * @parm logic/out       | illegal_o | Illegal compressed encoding
 *
 * @rdesc insn_o is the expansion; illegal_o is set for illegal encodings.
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote No F/D support: C.FLD/C.FSD/C.FLDSP/C.FSDSP are illegal.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
module iprv_rvc_expand (
  input  logic [15:0] c_i,
  output logic [31:0] insn_o,
  output logic        illegal_o
);

  logic [4:0] rdp, rs1p, rs2p, rd_full, rs2_full;
  logic [5:0] shamt;
  logic [11:0] imm6;
  logic [9:0]  nz4spn;
  logic [9:0]  nz16sp;
  logic [20:0] jimm;
  logic [8:0]  bimm;
  logic [12:0] bimm_ext;

  assign rdp      = {2'b01, c_i[4:2]};
  assign rs2p     = {2'b01, c_i[4:2]};
  assign rs1p     = {2'b01, c_i[9:7]};
  assign rd_full  = c_i[11:7];
  assign rs2_full = c_i[6:2];
  assign shamt    = {c_i[12], c_i[6:2]};
  assign imm6     = {{6{c_i[12]}}, c_i[12], c_i[6:2]};
  assign nz4spn   = {c_i[10:7], c_i[12:11], c_i[5], c_i[6], 2'b00};
  assign nz16sp   = {c_i[12], c_i[4:3], c_i[5], c_i[2], c_i[6], 4'b0000};
  assign jimm     = {{9{c_i[12]}}, c_i[12], c_i[8], c_i[10:9], c_i[6], c_i[7], c_i[2], c_i[11], c_i[5:3], 1'b0};
  assign bimm     = {c_i[12], c_i[6:5], c_i[2], c_i[11:10], c_i[4:3], 1'b0};
  assign bimm_ext = {{4{bimm[8]}}, bimm};

/********************************************************************\
 * @locroutine IPRVOOO | i_type | Build I-type instruction word
 *
 * @desc
 *  Packs the given fields into a 32-bit I-type encoding.
 *
 * @parm logic [11:0]/in | imm | 12-bit immediate
 *       logic [4:0]/in  | rs1 | Source register
 *       logic [2:0]/in  | f3  | funct3
 *       logic [4:0]/in  | rd  | Destination register
 *       logic [6:0]/in  | op  | Opcode
 *
 * @rdesc 32-bit I-type instruction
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
  function automatic logic [31:0] i_type(input logic [11:0] imm, input logic [4:0] rs1,
                                         input logic [2:0] f3, input logic [4:0] rd,
                                         input logic [6:0] op);
    return {imm, rs1, f3, rd, op};
  endfunction

/********************************************************************\
 * @locroutine IPRVOOO | s_type | Build S-type instruction word
 *
 * @desc
 *  Packs the given fields into a 32-bit store (S-type) encoding.
 *
 * @parm logic [11:0]/in | imm | 12-bit store offset
 *       logic [4:0]/in  | rs2 | Store data register
 *       logic [4:0]/in  | rs1 | Base address register
 *       logic [2:0]/in  | f3  | funct3 (access size)
 *
 * @rdesc 32-bit S-type instruction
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
  function automatic logic [31:0] s_type(input logic [11:0] imm, input logic [4:0] rs2,
                                         input logic [4:0] rs1, input logic [2:0] f3);
    return {imm[11:5], rs2, rs1, f3, imm[4:0], 7'b0100011};
  endfunction

/********************************************************************\
 * @locroutine IPRVOOO | r_type | Build R-type instruction word
 *
 * @desc
 *  Packs the given fields into a 32-bit R-type encoding.
 *
 * @parm logic [6:0]/in | f7  | funct7
 *       logic [4:0]/in | rs2 | Second source register
 *       logic [4:0]/in | rs1 | First source register
 *       logic [2:0]/in | f3  | funct3
 *       logic [4:0]/in | rd  | Destination register
 *       logic [6:0]/in | op  | Opcode
 *
 * @rdesc 32-bit R-type instruction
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
  function automatic logic [31:0] r_type(input logic [6:0] f7, input logic [4:0] rs2,
                                         input logic [4:0] rs1, input logic [2:0] f3,
                                         input logic [4:0] rd, input logic [6:0] op);
    return {f7, rs2, rs1, f3, rd, op};
  endfunction

  always_comb begin
    insn_o    = 32'h0;
    illegal_o = 1'b0;
    unique case (c_i[1:0])
      2'b00: begin
        unique case (c_i[15:13])
          3'b000: begin  /* C.ADDI4SPN */
            insn_o    = i_type({2'b00, nz4spn}, 5'd2, 3'b000, rdp, 7'b0010011);
            illegal_o = (nz4spn == 10'd0);
          end
          3'b010: insn_o = i_type({5'b0, c_i[5], c_i[12:10], c_i[6], 2'b00}, rs1p, 3'b010, rdp, 7'b0000011);  /* C.LW */
          3'b011: insn_o = i_type({4'b0, c_i[6:5], c_i[12:10], 3'b000}, rs1p, 3'b011, rdp, 7'b0000011);       /* C.LD */
          3'b110: insn_o = s_type({5'b0, c_i[5], c_i[12:10], c_i[6], 2'b00}, rs2p, rs1p, 3'b010);             /* C.SW */
          3'b111: insn_o = s_type({4'b0, c_i[6:5], c_i[12:10], 3'b000}, rs2p, rs1p, 3'b011);                  /* C.SD */
          default: illegal_o = 1'b1;
        endcase
      end
      2'b01: begin
        unique case (c_i[15:13])
          3'b000: insn_o = i_type(imm6, rd_full, 3'b000, rd_full, 7'b0010011);  /* C.ADDI / C.NOP */
          3'b001: begin  /* C.ADDIW */
            insn_o    = i_type(imm6, rd_full, 3'b000, rd_full, 7'b0011011);
            illegal_o = (rd_full == 5'd0);
          end
          3'b010: insn_o = i_type(imm6, 5'd0, 3'b000, rd_full, 7'b0010011);  /* C.LI */
          3'b011: begin
            if (rd_full == 5'd2) begin  /* C.ADDI16SP */
              insn_o    = i_type({{2{nz16sp[9]}}, nz16sp}, 5'd2, 3'b000, 5'd2, 7'b0010011);
              illegal_o = (nz16sp == 10'd0);
            end else begin  /* C.LUI */
              insn_o    = {{14{c_i[12]}}, c_i[12], c_i[6:2], rd_full, 7'b0110111};
              illegal_o = ({c_i[12], c_i[6:2]} == 6'd0);
            end
          end
          3'b100: begin
            unique case (c_i[11:10])
              2'b00: insn_o = i_type({6'b000000, shamt}, rs1p, 3'b101, rs1p, 7'b0010011);  /* C.SRLI */
              2'b01: insn_o = i_type({6'b010000, shamt}, rs1p, 3'b101, rs1p, 7'b0010011);  /* C.SRAI */
              2'b10: insn_o = i_type(imm6, rs1p, 3'b111, rs1p, 7'b0010011);                /* C.ANDI */
              2'b11: begin
                if (!c_i[12]) begin
                  unique case (c_i[6:5])
                    2'b00: insn_o = r_type(7'b0100000, rs2p, rs1p, 3'b000, rs1p, 7'b0110011);  /* C.SUB */
                    2'b01: insn_o = r_type(7'b0000000, rs2p, rs1p, 3'b100, rs1p, 7'b0110011);  /* C.XOR */
                    2'b10: insn_o = r_type(7'b0000000, rs2p, rs1p, 3'b110, rs1p, 7'b0110011);  /* C.OR */
                    2'b11: insn_o = r_type(7'b0000000, rs2p, rs1p, 3'b111, rs1p, 7'b0110011);  /* C.AND */
                  endcase
                end else begin
                  unique case (c_i[6:5])
                    2'b00: insn_o = r_type(7'b0100000, rs2p, rs1p, 3'b000, rs1p, 7'b0111011);  /* C.SUBW */
                    2'b01: insn_o = r_type(7'b0000000, rs2p, rs1p, 3'b000, rs1p, 7'b0111011);  /* C.ADDW */
                    default: illegal_o = 1'b1;
                  endcase
                end
              end
            endcase
          end
          3'b101: insn_o = {jimm[20], jimm[10:1], jimm[11], jimm[19:12], 5'd0, 7'b1101111};  /* C.J */
          3'b110, 3'b111: begin  /* C.BEQZ / C.BNEZ */
            insn_o = {bimm_ext[12], bimm_ext[10:5], 5'd0, rs1p, 2'b00, c_i[13], bimm_ext[4:1], bimm_ext[11], 7'b1100011};
          end
        endcase
      end
      2'b10: begin
        unique case (c_i[15:13])
          3'b000: insn_o = i_type({6'b000000, shamt}, rd_full, 3'b001, rd_full, 7'b0010011);  /* C.SLLI */
          3'b010: begin  /* C.LWSP */
            insn_o    = i_type({4'b0, c_i[3:2], c_i[12], c_i[6:4], 2'b00}, 5'd2, 3'b010, rd_full, 7'b0000011);
            illegal_o = (rd_full == 5'd0);
          end
          3'b011: begin  /* C.LDSP */
            insn_o    = i_type({3'b0, c_i[4:2], c_i[12], c_i[6:5], 3'b000}, 5'd2, 3'b011, rd_full, 7'b0000011);
            illegal_o = (rd_full == 5'd0);
          end
          3'b100: begin
            if (!c_i[12]) begin
              if (rs2_full == 5'd0) begin  /* C.JR */
                insn_o    = i_type(12'd0, rd_full, 3'b000, 5'd0, 7'b1100111);
                illegal_o = (rd_full == 5'd0);
              end else begin  /* C.MV */
                insn_o = r_type(7'b0000000, rs2_full, 5'd0, 3'b000, rd_full, 7'b0110011);
              end
            end else begin
              if (rs2_full == 5'd0) begin
                if (rd_full == 5'd0) insn_o = 32'h0010_0073;  /* C.EBREAK */
                else insn_o = i_type(12'd0, rd_full, 3'b000, 5'd1, 7'b1100111);  /* C.JALR */
              end else begin  /* C.ADD */
                insn_o = r_type(7'b0000000, rs2_full, rd_full, 3'b000, rd_full, 7'b0110011);
              end
            end
          end
          3'b110: insn_o = s_type({4'b0, c_i[8:7], c_i[12:9], 2'b00}, rs2_full, 5'd2, 3'b010);  /* C.SWSP */
          3'b111: insn_o = s_type({3'b0, c_i[9:7], c_i[12:10], 3'b000}, rs2_full, 5'd2, 3'b011);  /* C.SDSP */
          default: illegal_o = 1'b1;
        endcase
      end
      default: illegal_o = 1'b1;
    endcase
  end

endmodule
