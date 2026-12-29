`ifndef UALINK_DL_TB_PKG_SV
`define UALINK_DL_TB_PKG_SV

// Back-to-back test bench of the DL VIP. Compile after ualink_dl_pkg.sv.
package ualink_dl_tb_pkg;

  `include "uvm_macros.svh"
  import uvm_pkg::*;

  import ualink_tl_pkg::*;
  import ualink_dl_pkg::*;

  // env/
  `include "ualink_dl_tb_adapters.sv"
  `include "ualink_dl_dummy_tl_src.sv"
  `include "ualink_dl_tb_link.sv"
  `include "ualink_dl_tb_recorder.sv"
  `include "ualink_dl_tb_scoreboard.sv"
  `include "ualink_dl_tb_catcher.sv"
  `include "ualink_dl_back_to_back_env.sv"
  `include "ualink_dl_tb_cw_link.sv"
  `include "ualink_dl_tb_ack_watch.sv"
  `include "ualink_dl_llr_env.sv"
  `include "ualink_dl_tb_partner.sv"

  // test/
  `include "ualink_dl_base_test.sv"
  `include "ualink_dl_packing_tests.sv"
  `include "ualink_dl_random_test.sv"
  `include "ualink_dl_error_tests.sv"
  `include "ualink_dl_rx_error_tests.sv"
  `include "ualink_dl_llr_base_test.sv"
  `include "ualink_dl_link_tests.sv"
  `include "ualink_dl_llr_nop_tests.sv"
  `include "ualink_dl_llr_ack_tests.sv"
  `include "ualink_dl_llr_buffer_tests.sv"
  `include "ualink_dl_llr_replay_tests.sv"
  `include "ualink_dl_llr_recovery_tests.sv"
  `include "ualink_dl_tl_port_tests.sv"

endpackage: ualink_dl_tb_pkg

`endif // UALINK_DL_TB_PKG_SV
