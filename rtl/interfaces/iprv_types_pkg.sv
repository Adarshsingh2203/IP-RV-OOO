/* MODULE NAME : iprv_types_pkg.sv                                      */
/* PRODUCT(S)  : IP-RV-OOO                                              */
/*                                                                      */
/* MODULE DESCRIPTION :                                                 */
/*      Types and sizes shared by the out-of-order core: build-time     */
/*      configuration macros, derived sizes and ROB/issue-queue/decode- */
/*      queue entry structures.                                         */
/*                                                                      */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                            */
/*      iprv_types_pkg (package, no functions)                          */
/*                                                                      */
package iprv_types_pkg;
  import iprv_pkg::*;

  /* Build-time configuration: override with -DCFG_<name>=<value>.
     Constraints: ROB_N and (NPHYS-32) are powers of two; NCK <= 7. */
`ifndef CFG_NPHYS
 `define CFG_NPHYS 96
`endif
`ifndef CFG_ROB_N
 `define CFG_ROB_N 64
`endif
`ifndef CFG_IQI_N
 `define CFG_IQI_N 16
`endif
`ifndef CFG_IQM_N
 `define CFG_IQM_N 4
`endif
`ifndef CFG_IQA_N
 `define CFG_IQA_N 8
`endif
`ifndef CFG_NCK
 `define CFG_NCK 4
`endif
  /* Verification-only logic: CFG_CHECKS=0 removes the invariant monitor, CFG_TRACE=0 ties off the retire-trace
     ports (and with them the two extra PRF read ports). Synthesis/PPA runs use 0/0; simulation defaults are 1/1. */
`ifndef CFG_CHECKS
 `define CFG_CHECKS 1
`endif
`ifndef CFG_TRACE
 `define CFG_TRACE 1
`endif
  localparam bit CHECKS_EN = (`CFG_CHECKS != 0);
  localparam bit TRACE_EN  = (`CFG_TRACE != 0);
  /* Timing optimisations, individually switchable (default on):
     CFG_UPD_REG=0 trains the predictor straight from commit; CFG_PAR_SEL=0 uses the serial oldest-first select. */
`ifndef CFG_UPD_REG
 `define CFG_UPD_REG 1
`endif
`ifndef CFG_PAR_SEL
 `define CFG_PAR_SEL 1
`endif
  localparam bit UPD_REG = (`CFG_UPD_REG != 0);
  localparam bit PAR_SEL = (`CFG_PAR_SEL != 0);
  localparam int NPHYS = `CFG_NPHYS;   /* physical registers (x0 -> p0 is hard-wired zero) */
  localparam int PW    = $clog2(NPHYS);
  localparam int FLN   = NPHYS - 32;   /* free-list ring entries */
  localparam int FW    = $clog2(FLN);
  localparam int ROB_N = `CFG_ROB_N;
  localparam int RW    = $clog2(ROB_N);
  localparam int IQI_N = `CFG_IQI_N;
  localparam int IQM_N = `CFG_IQM_N;
  localparam int IQA_N = `CFG_IQA_N;   /* address-generation (load/store) issue queue */
  localparam int NCK   = `CFG_NCK;     /* rename checkpoints (one per in-flight conditional branch / JALR) */
  localparam int CKW   = (NCK <= 2) ? 1 : $clog2(NCK);   /* checkpoint index bits (pointers carry one more) */
  localparam int CKN   = 1 << CKW;                        /* checkpoint storage slots (>= NCK) */
  localparam int GH    = 16;   /* global-history bits */
  typedef logic [RW-1:0] rob_idx_t;

  typedef enum logic [2:0] {
    K_PLAIN  = 3'd0,   /* executes in an issue-queue functional unit */
    K_SERIAL = 3'd1,   /* executes at the ROB head (CSR, system, AMO) */
    K_EXC    = 3'd2,   /* exception known at decode/fetch; no execution */
    K_LOAD   = 3'd3,   /* executes through AGU + LSU (out of order) */
    K_STORE  = 3'd4    /* address/data through AGU + LSU; memory written at the ROB head */
  } rob_kind_e;

  typedef struct packed {
    logic [63:0]   pc;
    logic [31:0]   raw;
    logic [31:0]   insn;      /* after RVC expansion */
    logic          is_c;
    logic [4:0]    rd;
    logic          has_dst;
    logic [PW-1:0] pdst;
    logic [PW-1:0] stale;
    logic [PW-1:0] ps1;
    logic [PW-1:0] ps2;
    rob_kind_e     kind;
    logic          has_ck;    /* conditional branch / JALR: owns a rename checkpoint */
    logic          exc_v;
    logic [3:0]    exc_cause;
    logic [63:0]   exc_tval;
  } rob_ent_t;

  typedef struct packed {
    logic [RW-1:0] rob_idx;
    logic [PW-1:0] pdst;      /* 0 = no destination */
    logic [PW-1:0] ps1;
    logic [PW-1:0] ps2;
    logic          rdy1;
    logic          rdy2;
    fu_e           fu;
    alu_op_e       alu_op;
    logic          alu_w;     /* W-form (for MUL/DIV: insn[3]) */
    logic          use_imm;
    logic [63:0]   imm;
    logic [63:0]   pc;
    logic          is_c;
    logic [2:0]    f3;
    logic [CKW-1:0] ck_id;
    logic [2:0]    lsq_id;    /* LQ/SQ slot for memory uops */
  } iq_ent_t;

  typedef struct packed {
    logic [63:0] pc;
    logic [31:0] raw;
    logic [31:0] insn;
    logic        is_c;
    logic        cill;
    logic        fault;
    logic [63:0] ftval;
    logic        pred_taken;
    logic [63:0] pred_npc;    /* predicted next pc (fall-through if not taken) */
    logic [GH-1:0] hist;      /* global history before this instruction */
    logic [2:0]  ras;         /* RAS pointer after this instruction */
  } dq_ent_t;

endpackage
