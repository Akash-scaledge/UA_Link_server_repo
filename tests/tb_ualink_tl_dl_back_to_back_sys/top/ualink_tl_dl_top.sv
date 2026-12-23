`ifndef UALINK_TL_DL_TOP_SV
`define UALINK_TL_DL_TOP_SV

`include "uvm_macros.svh"

// ----------------------------------------------------------------------------
// Reuses ualink_upli_top (clock, reset, interfaces, run_test) and puts the DL between
// the two TLs of its environment.
// ----------------------------------------------------------------------------
module ualink_tl_dl_top;

  import uvm_pkg::*;
  import ualink_upli_env_pkg::*;
  import ualink_tl_dl_tb_pkg::*;

  ualink_upli_top u_upli_top();

  // In time for the build phase: UVM passes several #0 delays before it starts.
  initial ualink_upli_basic_env::type_id::set_type_override(ualink_tl_dl_env::get_type());

endmodule: ualink_tl_dl_top

`endif // UALINK_TL_DL_TOP_SV
