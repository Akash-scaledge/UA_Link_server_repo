`ifndef UALINK_DL_PKG_SV
`define UALINK_DL_PKG_SV

// ----------------------------------------------------------------------------
// UALink Data Link layer VIP: Release 1, and Release 2 up to milestone M4.
// Compile after ualink_upli_pkg.sv and ualink_tl_pkg.sv.
// Files are found through the +incdir+ paths of the Makefile.
// ----------------------------------------------------------------------------
package ualink_dl_pkg;

  `include "uvm_macros.svh"
  import uvm_pkg::*;

  import ualink_tl_pkg::*;
  import ualink_upli_pkg::ualink_err_trigger;     // common to all injectors

  // src/
  `include "ualink_dl_types.sv"
  `include "ualink_dl_config.sv"
  `include "ualink_dl_tl_flit.sv"
  `include "ualink_dl_flit.sv"
  `include "ualink_dl_worker.sv"
  `include "ualink_dl_link_items.sv"
  `include "ualink_dl_callback.sv"
  `include "ualink_dl_err_injector.sv"

  // ualink_dl_env/
  `include "ualink_dl_coverage.sv"
  `include "ualink_dl_llr_coverage.sv"
  `include "ualink_dl_tx_checker.sv"
  `include "ualink_dl_llr_checker.sv"
  `include "ualink_dl_link_state.sv"

  // ualink_dl_tx_agent/
  `include "ualink_dl_tl_adapter.sv"
  `include "ualink_dl_packer.sv"
  `include "ualink_dl_replay_buffer.sv"
  `include "ualink_dl_tx_ctrl.sv"
  `include "ualink_dl_tx_agent.sv"

  // ualink_dl_rx_agent/
  `include "ualink_dl_rx_gate.sv"
  `include "ualink_dl_unpacker.sv"
  `include "ualink_dl_rx_queue.sv"
  `include "ualink_dl_rx_ctrl.sv"
  `include "ualink_dl_rx_replay_buffer.sv"
  `include "ualink_dl_rx_agent.sv"

  `include "ualink_dl_slot_engine.sv"
  `include "ualink_dl_env.sv"
  `include "ualink_dl_flit_logger.sv"   // [dl-log]

endpackage: ualink_dl_pkg

`endif // UALINK_DL_PKG_SV
