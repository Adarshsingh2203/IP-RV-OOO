/* MODULE NAME : iprv_pkg.sv                                            */
/* PRODUCT(S)  : IP-RV-OOO                                              */
/*                                                                      */
/* MODULE DESCRIPTION :                                                 */
/*      Core package: functional-unit, ALU-op and privilege enums,      */
/*      exception cause codes, CSR addresses and the misa value.        */
/*                                                                      */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                            */
/*      iprv_pkg (package, no functions)                                */
/*                                                                      */
package iprv_pkg;

  localparam int unsigned XLEN = 64;

  typedef enum logic [4:0] {
    FU_ALU,
    FU_LUI,
    FU_AUIPC,
    FU_JAL,
    FU_JALR,
    FU_BRANCH,
    FU_LOAD,
    FU_STORE,
    FU_AMO,
    FU_MUL,
    FU_DIV,
    FU_CSR,
    FU_ECALL,
    FU_EBREAK,
    FU_MRET,
    FU_WFI,
    FU_FENCE,
    FU_ILL
  } fu_e;

  typedef enum logic [3:0] {
    ALU_ADD,
    ALU_SUB,
    ALU_SLL,
    ALU_SLT,
    ALU_SLTU,
    ALU_XOR,
    ALU_SRL,
    ALU_SRA,
    ALU_OR,
    ALU_AND
  } alu_op_e;

  typedef enum logic [1:0] {
    PRIV_U = 2'b00,
    PRIV_M = 2'b11
  } priv_e;

  /* Exception cause codes */
  localparam logic [63:0] CAUSE_INSN_ACCESS = 64'd1;
  localparam logic [63:0] CAUSE_ILLEGAL     = 64'd2;
  localparam logic [63:0] CAUSE_BREAKPOINT  = 64'd3;
  localparam logic [63:0] CAUSE_LD_MISALIGN = 64'd4;
  localparam logic [63:0] CAUSE_LD_ACCESS   = 64'd5;
  localparam logic [63:0] CAUSE_ST_MISALIGN = 64'd6;
  localparam logic [63:0] CAUSE_ST_ACCESS   = 64'd7;
  localparam logic [63:0] CAUSE_ECALL_U     = 64'd8;
  localparam logic [63:0] CAUSE_ECALL_M     = 64'd11;
  localparam logic [63:0] CAUSE_INT_MSI     = {1'b1, 63'd3};
  localparam logic [63:0] CAUSE_INT_MTI     = {1'b1, 63'd7};
  localparam logic [63:0] CAUSE_INT_MEI     = {1'b1, 63'd11};

  /* CSR addresses */
  localparam logic [11:0] CSR_MSTATUS    = 12'h300;
  localparam logic [11:0] CSR_MISA       = 12'h301;
  localparam logic [11:0] CSR_MIE        = 12'h304;
  localparam logic [11:0] CSR_MTVEC      = 12'h305;
  localparam logic [11:0] CSR_MCOUNTEREN = 12'h306;
  localparam logic [11:0] CSR_MCOUNTINH  = 12'h320;
  localparam logic [11:0] CSR_MSCRATCH   = 12'h340;
  localparam logic [11:0] CSR_MEPC       = 12'h341;
  localparam logic [11:0] CSR_MCAUSE     = 12'h342;
  localparam logic [11:0] CSR_MTVAL      = 12'h343;
  localparam logic [11:0] CSR_MIP        = 12'h344;
  localparam logic [11:0] CSR_MCYCLE     = 12'hB00;
  localparam logic [11:0] CSR_MINSTRET   = 12'hB02;
  localparam logic [11:0] CSR_CYCLE      = 12'hC00;
  localparam logic [11:0] CSR_TIME       = 12'hC01;
  localparam logic [11:0] CSR_INSTRET    = 12'hC02;
  localparam logic [11:0] CSR_MVENDORID  = 12'hF11;
  localparam logic [11:0] CSR_MARCHID    = 12'hF12;
  localparam logic [11:0] CSR_MIMPID     = 12'hF13;
  localparam logic [11:0] CSR_MHARTID    = 12'hF14;

  /* RV64IMAC, Zicsr, Zifencei: MXL=2, A, C, I, M, U */
  localparam logic [63:0] MISA_VALUE = 64'h8000_0000_0010_1105;

endpackage
