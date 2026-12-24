# IP-RV-OOO – Interface Specification

All signals are synchronous to `clk_i` (single domain), active-high unless `_n`. Naming: `_i` input, `_o` output. Widths in parentheses use package parameters.

## 1. Core top-level `iprv_core`
| Group | Signal | Dir | Width | Description |
|---|---|---|---|---|
| Clock/reset | `clk_i` | in | 1 | core clock |
| | `rst_n_i` | in | 1 | active-low reset, **deasserted synchronously** to `clk_i` (see doc 06) |
| Config | `reset_vector_i` | in | PADDR_W | PC after reset (2-byte aligned) |
| | `hartid_i` | in | 64 | read by `mhartid` |
| Interrupts | `irq_msip_i`, `irq_mtip_i`, `irq_meip_i` | in | 1 each | level-sensitive; synchronised outside the core |
| | `time_i` | in | 64 | memory-mapped `mtime` mirror for `time` CSR |
| Instruction mem | see §2 | | | |
| Data mem | see §3 | | | |
| Power | `wfi_sleeping_o` | out | 1 | pipeline idle in WFI → SoC may gate `clk_i` (core wakes on interrupt via ungated `irq_*` → clock-gate enable is outside) |
| Trace | `rvfi_*` (COMMIT_W channels) | out | – | §6 |
| Perf | `perf_evt_o` | out | 16 | one-cycle pulses (doc 03 §11) |

## 2. Instruction-side interface (`imem`) – fetch-block, pipelined, in-order
| Signal | Dir | Width | Description |
|---|---|---|---|
| `imem_req_valid_o` | out | 1 | request valid |
| `imem_req_ready_i` | in | 1 | slave accepts (req handshake = valid&ready) |
| `imem_req_addr_o` | out | PADDR_W | FETCH_BYTES-aligned address |
| `imem_rsp_valid_i` | in | 1 | response valid (in request order) |
| `imem_rsp_data_i` | in | 8·FETCH_BYTES | fetch block |
| `imem_rsp_err_i` | in | 1 | access fault for this block |
| `imem_flush_o` | out | 1 | pulse: outstanding responses younger than the redirect must be dropped by the master side (core also tags and drops using a 2-bit epoch, so the interface works even if the cache ignores the flush) |
| `imem_fencei_o` | out | 1 | FENCE.I: invalidate L1I |
Rules: up to `IMEM_OUTSTANDING` (default 2) requests in flight; responses are in order; a response may arrive in the same cycle as acceptance only if the slave is combinational-hit (not required).

## 3. Data-side interface (`dmem`) – tagged, non-blocking, out-of-order responses
Request channel (core→cache):
| Signal | Width | Description |
|---|---|---|
| `dmem_req_valid_o` / `dmem_req_ready_i` | 1/1 | handshake |
| `dmem_req_tag_o` | TAGW (=5) | LQ index for loads, SQ index+MSB for stores |
| `dmem_req_op_o` | 3 | LOAD, STORE, LR, SC, AMO, FENCE-DRAIN |
| `dmem_req_amo_o` | 5 | AMO function (funct5) |
| `dmem_req_addr_o` | PADDR_W | byte address (naturally aligned) |
| `dmem_req_size_o` | 2 | 0:B 1:H 2:W 3:D |
| `dmem_req_wdata_o` / `dmem_req_wstrb_o` | 64 / 8 | store data (replicated), byte strobes |
| `dmem_req_cacheable_o` | 1 | from PMA region table |
| `dmem_req_kill_o` | 1 + tag | **cancel** an in-flight speculative load (tag) – optional hint; the core always ignores late responses for killed tags using a per-LQ-entry generation bit |
Response channel (cache→core):
| `dmem_rsp_valid_i` | 1 | |
| `dmem_rsp_tag_i` | TAGW | |
| `dmem_rsp_rdata_i` | 64 | load data (aligned to bit 0 at the doubleword, core extracts/extends) |
| `dmem_rsp_err_i` | 1 | access fault (→ cause 5/7) |
| `dmem_rsp_retry_i` | 1 | request was **NACKed** (bank/MSHR conflict); the core re-issues the same tag later (loads) or re-presents the head store |
| `dmem_rsp_is_store_i` | 1 | store/AMO completion ack |
Rules: unlimited outstanding up to the LQ+SQ size; responses may return **out of order**; a store request is only issued after commit; a load may be replayed (re-requested) any number of times; the cache must not reorder a younger store ahead of an older store (in-order store acceptance).

## 4. Cache ↔ L2 / memory interface – AXI4 master (subset)
Data width 64, ID width 4, INCR bursts (line fill = 4 beats of 8 B for 32 B lines), `AxSIZE`=3, `AxCACHE` as per region, no exclusive accesses (AMO/LR/SC are implemented in the cache/core boundary, atomics to non-cacheable memory require the fabric to support AMO – otherwise access fault), `AxPROT`=0b010. I-cache read channel and D-cache read/write channel are separate masters (`axi_i_*`, `axi_d_*`) so an SoC can combine them.

## 5. Interface timing and protocol assertions (to be written as SVA in M7)
* req_valid must stay asserted and stable until req_ready (no valid-drop) – for imem/dmem/AXI.
* Responses only for outstanding tags; no response without request.
* `dmem_req_op==STORE` never issued for an uncommitted store (formal property tying SQ `committed`).
* imem addresses aligned; dmem addresses naturally aligned (misaligned never leaves the core).

## 6. Retire trace port (RVFI-compatible subset)
Per commit channel *c* (`c`=0..COMMIT_W−1):
`rvfi_valid[c]`, `rvfi_order[c]` (64 b), `rvfi_insn[c]` (32 b, expanded; `rvfi_insn16` flag for RVC with original 16 b in low half), `rvfi_pc_rdata[c]`, `rvfi_pc_wdata[c]`, `rvfi_rd_addr[c]`, `rvfi_rd_wdata[c]`, `rvfi_mem_addr[c]`, `rvfi_mem_rmask/wmask[c]` (8 b), `rvfi_mem_rdata/wdata[c]`, `rvfi_trap[c]`, `rvfi_intr[c]`, `rvfi_mode[c]` (2 b), `rvfi_csr_*` (optional: `mstatus,mepc,mcause,mtval` shadow for Spike compare). Within one cycle channel 0 is older. The port is `synthesis translate_off`-style removable via parameter `RVFI_EN`; **it is excluded from all PPA measurements** (reported with RVFI_EN=0).

## 7. Reference testbench memory map (mirrors Spike)
| Region | Base | Size | Attr |
|---|---|---|---|
| Boot ROM (Spike) | 0x0000_1000 | 4 KB | executable, not modeled in RTL tb – tb starts at `reset_vector_i`=0x8000_0000 |
| CLINT (msip/mtimecmp/mtime) | 0x0200_0000 | 64 KB | I/O, non-speculative |
| RAM | 0x8000_0000 | 64 MB (tb param) | cacheable |
| HTIF tohost/fromhost | symbol in ELF | | tb monitors writes |
