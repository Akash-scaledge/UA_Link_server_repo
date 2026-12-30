
`ifndef UALINK_UPLI_ENV_PKG_SV
`define UALINK_UPLI_ENV_PKG_SV

`include "ualink_upli_pkg.sv"
`include "ualink_tl_pkg.sv" 
`include "ualink_dl_pkg.sv"         // [dl] after ualink_tl_pkg

package ualink_upli_env_pkg;

  import ualink_upli_pkg::*;
  import ualink_upli_enum_pkg::*;
  import ualink_tl_pkg::*;
  import ualink_dl_pkg::*;

  `include "uvm_macros.svh"
  import uvm_pkg::*;

  `include "ualink_system_config.incl"  // [sys-cfg] config of the whole setup, from src/
  `include "ualink_upli_cust_config.sv"
  `include "ualink_p2p_fwd_seqs.sv"   // [p2p] before the env that uses them
  `include "ualink_dl_tb_link.sv"     // [dl] links in place of the PL, from Data_Link_Layer/tb/env
  `include "ualink_dl_tb_cw_link.sv"
  `include "ualink_station_env.sv"      // [sys-cfg] parts of the env, one per config object
  `include "ualink_device_env.sv"
  `include "ualink_port_link.sv"
  `include "ualink_upli_basic_env.sv"

  `include "ualink_upli_base_test.sv"
  `include "upli_wr_seq.sv"
  `include "upli_wr_test.sv"
  `include "upli_hndshk_seq.sv"
  `include "upli_hndshk_test.sv"
  `include "upli_p2p_test.sv"         // [p2p] after all sequences
  `include "upli_credit_return_test.sv"   // [credit-ret] after upli_p2p_test
  `include "upli_mem_seqs.sv"             // [mem-model] write/read at a chosen address
  `include "upli_mem_wr_rd_test.sv"       // [mem-model] after upli_p2p_test and upli_mem_seqs
  `include "upli_sb_seqs.sv"              // [upli-sb] random overlapping writes/reads
  `include "upli_sb_rand_test.sv"         // [upli-sb] after upli_p2p_test, upli_mem_seqs, upli_sb_seqs
  `include "upli_credit_init_test.sv"     // [credit-init] after upli_sb_rand_test

  `include "upli_rd_wr_test.sv"   // after all sequences
  `include "upli_parity_test.sv"          // [parity] after upli_sb_rand_test
  `include "upli_spec_rules_test.sv"      // [spec-fix] after upli_credit_init_test
  `include "upli_b2a_test.sv"             // [b2a] after upli_credit_init_test: upli_b2a_test, upli_bidir_test
  `include "ualink_tl_unit_tests.sv"        // [tl-flit] TL blocks without UPLI agents
  `include "ualink_tl_flit_tests.sv"        // [tl-flit] after upli_p2p_test, upli_mem_seqs, upli_sb_seqs
  `include "upli_credit_stall_test.sv"    // [credit-stall] after upli_credit_init_test, upli_spec_rules_test
  `include "ualink_sys_config_test.sv"    // [sys-cfg] after upli_sb_rand_test
  `include "ualink_multi_port_test.sv"    // [ports] after upli_sb_seqs
  `include "ualink_multi_port_test.sv"    // [ports] after upli_sb_seqs
  `include "ualink_err_inj_tests.sv"      // [callback] after upli_sb_rand_test, upli_parity_test

endpackage: ualink_upli_env_pkg

`endif // UALINK_UPLI_PKG_SV
