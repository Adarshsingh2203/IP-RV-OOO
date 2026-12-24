/* MODULE NAME : tb_ref_core.cpp                                        */
/* PRODUCT(S)  : IP-RV-OOO                                              */
/*                                                                      */
/* MODULE DESCRIPTION :                                                 */
/*      Verilator testbench for iprv_ref_core. Plusargs: +bin=<raw      */
/*      image @0x80000000> +tohost=<hex addr> +trace=<file> +maxcyc=<n> */
/*      +lat=<max extra latency cycles> +seed=<n> +membytes=<n>         */
/*      +irqrand=<period>                                               */
/*                                                                      */
/* GLOBAL FUNCTIONS DEFINED IN THIS MODULE :                            */
/*      Mem::in_ram                                                     */
/*      Mem::in_clint                                                   */
/*      Mem::read                                                       */
/*      Mem::write                                                      */
/*      arg_str                                                         */
/*      main                                                            */
/*                                                                      */
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>
#include <vector>

#include "Viprv_ref_core.h"
#include "verilated.h"

static const uint64_t RAM_BASE   = 0x80000000ULL;
static const uint64_t CLINT_BASE = 0x02000000ULL;
static const uint64_t CLINT_SIZE = 0x00010000ULL;

struct Mem {
  std::vector<uint8_t> ram;
  uint64_t msip = 0, mtimecmp = ~0ULL, mtime = 0;

  /********************************************************************\
   * @locroutine IPRVTB | Mem::in_ram | Check access lies inside RAM
   *
   * @desc
   *  Returns true when the n-byte access at address a is entirely
   *  inside the RAM window starting at RAM_BASE.
   *
   * @parm uint64_t | a | Byte address
   *       unsigned | n | Access size in bytes
   *
   * @rdesc true if the whole access is within RAM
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
  bool in_ram(uint64_t a, unsigned n) const { return a >= RAM_BASE && (a - RAM_BASE) + n <= ram.size(); }

  /********************************************************************\
   * @locroutine IPRVTB | Mem::in_clint | Check access lies inside CLINT
   *
   * @desc
   *  Returns true when the n-byte access at address a is entirely
   *  inside the CLINT register window.
   *
   * @parm uint64_t | a | Byte address
   *       unsigned | n | Access size in bytes
   *
   * @rdesc true if the whole access is within the CLINT window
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
  bool in_clint(uint64_t a, unsigned n) const { return a >= CLINT_BASE && a + n <= CLINT_BASE + CLINT_SIZE; }

  /********************************************************************\
   * @locroutine IPRVTB | Mem::read | Read from RAM or CLINT
   *
   * @desc
   *  Little-endian read of n bytes from RAM, or from the CLINT
   *  registers msip (4 bytes), mtimecmp and mtime (8 bytes).
   *
   * @parm uint64_t | a | Byte address
   *       unsigned | n | Access size in bytes
   *       uint64_t&| v | Receives the read data (0 on failure)
   *
   * @rdesc true on a mapped, legal access; false otherwise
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
  bool read(uint64_t a, unsigned n, uint64_t &v) {
    v = 0;
    if (in_ram(a, n)) {
      for (unsigned i = 0; i < n; i++) v |= (uint64_t)ram[a - RAM_BASE + i] << (8 * i);
      return true;
    }
    if (in_clint(a, n)) {
      uint64_t off = a - CLINT_BASE;
      if (off == 0x0000 && n == 4) { v = msip; return true; }
      if (off == 0x4000 && n == 8) { v = mtimecmp; return true; }
      if (off == 0xBFF8 && n == 8) { v = mtime; return true; }
      return false;
    }
    return false;
  }

  /********************************************************************\
   * @locroutine IPRVTB | Mem::write | Write to RAM or CLINT
   *
   * @desc
   *  Little-endian write of n bytes to RAM, or to the CLINT registers
   *  msip (4 bytes, bit 0 only), mtimecmp and mtime (8 bytes).
   *
   * @parm uint64_t | a | Byte address
   *       unsigned | n | Access size in bytes
   *       uint64_t | v | Data to write
   *
   * @rdesc true on a mapped, legal access; false otherwise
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
  bool write(uint64_t a, unsigned n, uint64_t v) {
    if (in_ram(a, n)) {
      for (unsigned i = 0; i < n; i++) ram[a - RAM_BASE + i] = (v >> (8 * i)) & 0xff;
      return true;
    }
    if (in_clint(a, n)) {
      uint64_t off = a - CLINT_BASE;
      if (off == 0x0000 && n == 4) { msip = v & 1; return true; }
      if (off == 0x4000 && n == 8) { mtimecmp = v; return true; }
      if (off == 0xBFF8 && n == 8) { mtime = v; return true; }
      return false;
    }
    return false;
  }
};

/********************************************************************\
 * @locroutine IPRVTB | arg_str | Get a plusarg value
 *
 * @desc
 *  Scans the command line for the first argument starting with the
 *  given key and returns the text following the key.
 *
 * @parm int     | argc | Argument count
 *       char**  | argv | Argument vector
 *       const char* | key | Plusarg prefix to match (e.g. "+bin=")
 *       const char* | def | Value returned when the key is absent
 *
 * @rdesc Value following the key, or def if not found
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
static std::string arg_str(int argc, char **argv, const char *key, const char *def = "") {
  size_t kl = strlen(key);
  for (int i = 1; i < argc; i++)
    if (strncmp(argv[i], key, kl) == 0) return std::string(argv[i] + kl);
  return def;
}

/********************************************************************\
 * @locroutine IPRVTB | main | Verilator testbench for iprv_ref_core
 *
 * @desc
 *  Loads the raw image into RAM at 0x80000000, resets the core and
 *  clocks it while serving instruction fetches (32 bits, zero-filling
 *  an unmapped upper half) and data accesses with optional random
 *  latency (+lat/+seed) against RAM and a CLINT (msip, mtimecmp,
 *  mtime). Writes the retirement trace (R/S/T records) to the trace
 *  file and counts retired instructions and traps. A write to the
 *  tohost address ends the run after a short drain; value 1 means
 *  PASS.
 *
 * @parm int    | argc | Argument count
 *       char** | argv | Plusargs: +bin= +tohost=<hex> +trace= +maxcyc=
 *                       +lat= +seed= +membytes=
 *
 * @rdesc 0 = PASS, 1 = FAIL (bad tohost value), 2 = setup error
 *        (missing/unopenable file), 3 = timeout
 *
 * @auth Adarsh Singh
 *
 * @created 24th Dec 2026
 *
 * @devnote Timebase is one mtime tick per 4 core cycles. Reset is held
 *          for the first 4 cycles. +irqrand is not consumed here.
 *
 * @changelog   WHO          |          WHEN          |          WHAT
 *               Adarsh Singh |       24th Dec 2026    | Initial version
 *********************************************************************/
int main(int argc, char **argv) {
  Verilated::commandArgs(argc, argv);
  std::string bin = arg_str(argc, argv, "+bin=");
  std::string trace_path = arg_str(argc, argv, "+trace=", "trace.log");
  uint64_t tohost = strtoull(arg_str(argc, argv, "+tohost=", "0").c_str(), nullptr, 16);
  uint64_t maxcyc = strtoull(arg_str(argc, argv, "+maxcyc=", "20000000").c_str(), nullptr, 10);
  unsigned lat = (unsigned)strtoul(arg_str(argc, argv, "+lat=", "0").c_str(), nullptr, 10);
  unsigned seed = (unsigned)strtoul(arg_str(argc, argv, "+seed=", "1").c_str(), nullptr, 10);
  uint64_t membytes = strtoull(arg_str(argc, argv, "+membytes=", "4194304").c_str(), nullptr, 10);

  if (bin.empty()) { fprintf(stderr, "TB: +bin= required\n"); return 2; }
  Mem mem;
  mem.ram.assign(membytes, 0);
  FILE *f = fopen(bin.c_str(), "rb");
  if (!f) { fprintf(stderr, "TB: cannot open %s\n", bin.c_str()); return 2; }
  size_t n = fread(mem.ram.data(), 1, mem.ram.size(), f);
  fclose(f);
  (void)n;

  FILE *tr = fopen(trace_path.c_str(), "w");
  if (!tr) { fprintf(stderr, "TB: cannot open trace\n"); return 2; }

  std::mt19937 rng(seed);
  auto rlat = [&]() -> int { return lat ? (int)(rng() % (lat + 1)) : 0; };

  Viprv_ref_core *top = new Viprv_ref_core;
  top->clk_i = 0;
  top->rst_ni = 0;
  top->imem_rvalid_i = 0;
  top->dmem_rvalid_i = 0;
  top->imem_err_i = 0;
  top->dmem_err_i = 0;
  top->imem_rdata_i = 0;
  top->dmem_rdata_i = 0;
  top->irq_meip_i = 0;

  bool ipend = false, dpend = false;
  int icnt = 0, dcnt = 0;
  uint64_t retired = 0, traps = 0, cyc = 0;
  bool done = false;
  int drain = 0;
  uint64_t tohost_val = 0;
  int exit_code = 3;

  while (!Verilated::gotFinish() && cyc < maxcyc) {
    top->rst_ni = (cyc >= 4);
    top->imem_rvalid_i = 0;
    top->dmem_rvalid_i = 0;
    top->imem_err_i = 0;
    top->dmem_err_i = 0;

    top->irq_msip_i = mem.msip & 1;
    top->irq_mtip_i = (mem.mtime >= mem.mtimecmp);
    top->time_i = mem.mtime;
    top->eval();

    if (top->rst_ni) {
      /* instruction port */
      if (top->imem_req_o) {
        if (!ipend) { ipend = true; icnt = rlat(); }
        if (icnt == 0) {
          uint64_t v;
          uint64_t a = top->imem_addr_o;
          /* Fetch 32 bits; if the upper half is unmapped but the lower is mapped, zero-fill it. */
          bool ok = mem.in_ram(a, 4) ? mem.read(a, 4, v) : (mem.in_ram(a, 2) ? mem.read(a, 2, v) : false);
          top->imem_rvalid_i = 1;
          top->imem_err_i = !ok;
          top->imem_rdata_i = ok ? (uint32_t)v : 0;
          ipend = false;
        } else {
          icnt--;
        }
      } else {
        ipend = false;
      }
      /* data port */
      if (top->dmem_req_o) {
        if (!dpend) { dpend = true; dcnt = rlat(); }
        if (dcnt == 0) {
          uint64_t a = top->dmem_addr_o;
          unsigned sz = 1u << top->dmem_size_o;
          uint64_t v = 0;
          bool ok;
          if (top->dmem_we_o) {
            ok = mem.write(a, sz, top->dmem_wdata_o);
            if (ok && tohost && a == tohost && !done) {
              tohost_val = top->dmem_wdata_o;
              done = true;
              drain = 8;
            }
          } else {
            ok = mem.read(a, sz, v);
          }
          top->dmem_rvalid_i = 1;
          top->dmem_err_i = !ok;
          top->dmem_rdata_i = v;
          dpend = false;
        } else {
          dcnt--;
        }
      } else {
        dpend = false;
      }
      top->eval();
    }

    /* trace (state-only outputs, sampled before the clock edge) */
    if (top->rst_ni) {
      if (top->trace_valid_o) {
        uint32_t insn = top->trace_insn_o;
        if ((insn & 3) != 3) insn &= 0xffff;
        fprintf(tr, "R %llx %x %u %llx\n", (unsigned long long)top->trace_pc_o, insn,
                (unsigned)top->trace_rd_o, (unsigned long long)top->trace_rdval_o);
        if (top->trace_st_o)
          fprintf(tr, "S %llx %llx %u\n", (unsigned long long)top->trace_st_addr_o,
                  (unsigned long long)top->trace_st_data_o, (unsigned)(1u << top->trace_st_size_o));
        retired++;
      }
      if (top->trace_trap_o) {
        fprintf(tr, "T %llx %llx\n", (unsigned long long)top->trace_cause_o,
                (unsigned long long)top->trace_tval_o);
        traps++;
      }
    }

    top->clk_i = 1;
    top->eval();
    top->clk_i = 0;
    top->eval();
    mem.mtime = cyc / 4;  /* timebase: 1 tick per 4 core cycles */
    cyc++;

    if (done && --drain <= 0) break;
  }

  fclose(tr);
  if (done) {
    exit_code = (tohost_val == 1) ? 0 : 1;
    printf("TB: tohost=0x%llx %s retired=%llu traps=%llu cycles=%llu\n", (unsigned long long)tohost_val,
           exit_code == 0 ? "PASS" : "FAIL", (unsigned long long)retired, (unsigned long long)traps,
           (unsigned long long)cyc);
  } else {
    printf("TB: TIMEOUT retired=%llu traps=%llu cycles=%llu\n", (unsigned long long)retired,
           (unsigned long long)traps, (unsigned long long)cyc);
  }
  top->final();
  delete top;
  return exit_code;
}
