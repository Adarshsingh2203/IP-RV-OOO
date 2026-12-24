#!/usr/bin/env python3
# Generates mutated copies of rtl/rename/iprv_rename.sv under formal/mutants/ (original is never touched).
import os, sys
src = open('rtl/rename/iprv_rename.sv').read()
M = {
 'm1_flush_keeps_head': ("        head_q <= cpt_q + (FW+1)'(c_dst[0]) + (FW+1)'(c_dst[1]);\n", ""),
 'm2_rest_keeps_head': ("        head_q <= ck_head_q[ck_rest_id_i];\n", ""),
 'm3_commit_ring_slot0': ("ring_q[cpt_q[FW-1:0]]  <= cmt_stale_i[0];", "ring_q[cpt_q[FW-1:0] ^ FW'(1)] <= cmt_stale_i[0];"),
 'm4_commit1_slot_offset': ("(FW)'(cpt_q[FW-1:0] + FW'(1)) : cpt_q", "(FW)'(cpt_q[FW-1:0] + FW'(2)) : cpt_q"),
 'm5_rest_skips_reg': ("for (int i = 0; i < 32; i++) spec_q[i] <= ck_rat_q[ck_rest_id_i][i];", "for (int i = 0; i < 31; i++) spec_q[i] <= ck_rat_q[ck_rest_id_i][i];"),
 'm6_flush_ignores_commit': ("        if (c_dst[0]) spec_q[cmt_rd_i[0]] <= cmt_pdst_i[0];\n        if (c_dst[1]) spec_q[cmt_rd_i[1]] <= cmt_pdst_i[1];\n", ""),
 'm7_np1_no_a0_offset': ("assign np1 = a0 ? ring_q[(FW)'(head_q[FW-1:0] + FW'(1))] : ring_q[head_q[FW-1:0]];", "assign np1 = ring_q[head_q[FW-1:0]];"),
 'm8_arat_wrong_rd': ("arat_q[cmt_rd_i[1]] <= cmt_pdst_i[1];", "arat_q[cmt_rd_i[0]] <= cmt_pdst_i[1];"),
 'm9_no_waw_bypass_stale': ("stale_o[1] = (a0 && rd_i[1] == rd_i[0]) ? np0 : spec_q[rd_i[1]];", "stale_o[1] = spec_q[rd_i[1]];"),
 'm10_ck_saves_pregroup_rat': ("ck_rat_q[ck_save_id_i][i] <= nxt_q[i];", "ck_rat_q[ck_save_id_i][i] <= spec_q[i];"),
 'm11_ck_saves_pregroup_head': ("ck_head_q[ck_save_id_i] <= head_q + (FW+1)'(a0) + (FW+1)'(a1);", "ck_head_q[ck_save_id_i] <= head_q;"),
 'm12_cpt_advance_one': ("cpt_q <= cpt_q + (FW+1)'(c_dst[0]) + (FW+1)'(c_dst[1]);", "cpt_q <= cpt_q + (FW+1)'(c_dst[0]);"),
}
os.makedirs('formal/mutants', exist_ok=True)
for n, (a, b) in M.items():
    if src.count(a) != 1:
        sys.exit('mutation %s: pattern count %d' % (n, src.count(a)))
    open('formal/mutants/%s.sv' % n, 'w').write(src.replace(a, b))
print(' '.join(M))
