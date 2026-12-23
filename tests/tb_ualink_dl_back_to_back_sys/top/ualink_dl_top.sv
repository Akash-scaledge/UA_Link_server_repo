`ifndef UALINK_DL_TOP_SV
`define UALINK_DL_TOP_SV

`include "uvm_macros.svh"

// Release 1 is TLM only: no clock, no pins.
module ualink_dl_top;

  import uvm_pkg::*;
  import ualink_dl_tb_pkg::*;

  initial run_test();

endmodule: ualink_dl_top

`endif // UALINK_DL_TOP_SV
