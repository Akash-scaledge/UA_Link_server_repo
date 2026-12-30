`ifndef UALINK_UPLI_TOP_SV
`define UALINK_UPLI_TOP_SV

// ----------------------------------------------------------------------------
// Compile entry point for the server flow (Makefile compiles only this file).
// Everything else is pulled in through the Makefile +incdir+ paths:
//   ualink_upli_env_pkg.sv -> ualink_upli_pkg.sv (defines, interfaces, enums,
//                             UPLI agents/env) + ualink_tl_pkg.sv (TL env)
//                             + test-bench env/test classes
//   ualink_upli_hdl_wrapper.sv -> originator <-> completer connections
// ----------------------------------------------------------------------------
`include "uvm_macros.svh"
`include "ualink_upli_env_pkg.sv"
`include "ualink_upli_hdl_wrapper.sv"

module ualink_upli_top;

  import uvm_pkg::*;
  import ualink_upli_env_pkg::*;

  // --------------------------------------------------------------------------
  // Clock / Reset
  // --------------------------------------------------------------------------
  logic upli_clk;
  logic upli_resetn;

  // --------------------------------------------------------------------------
  // Clock Timing Variables
  // --------------------------------------------------------------------------
  time upli_clk_period;
  time upli_clk_half_period;

  // --------------------------------------------------------------------------
  // Reset Timing Variable
  // --------------------------------------------------------------------------
  time upli_reset_deassert_delay;

  // --------------------------------------------------------------------------
  // Clock Generation
  // --------------------------------------------------------------------------
  initial begin
    upli_clk_period      = 10ns;   // 100 MHz
    upli_clk_half_period = upli_clk_period / 2;

    upli_clk = 1'b0;
    forever #upli_clk_half_period upli_clk = ~upli_clk;
  end

  // --------------------------------------------------------------------------
  // Reset Generation (active-low)
  // --------------------------------------------------------------------------
  initial begin
    // Reset asserted immediately at time 0
    upli_resetn = 1'b0;

    // Configure deassert delay here
    upli_reset_deassert_delay = 100ns;

    // Hold reset low, then deassert
    #upli_reset_deassert_delay;
    // [orig-data] sync reset: de-assert on a UPLIClk edge (spec 4.1)
    @(posedge upli_clk);
    upli_resetn <= 1'b1;
  end

  // --------------------------------------------------------------------------
  // UPLI Interface
  // --------------------------------------------------------------------------
  ualink_upli_interface upli_if (
    .upli_clk    (upli_clk),
    .upli_resetn (upli_resetn)
  );

  // --------------------------------------------------------------------------
  // HDL Wrapper
  // --------------------------------------------------------------------------
  upli_hdl_wrapper u_upli_hdl_wrapper (
    .upli_if     (upli_if)
  );

  // [p2p] Accelerator B: its own UPLI interface (2 link pairs) and wrapper
  ualink_upli_interface upli_if_b (
    .upli_clk    (upli_clk),
    .upli_resetn (upli_resetn)
  );

  upli_hdl_wrapper u_upli_hdl_wrapper_b (
    .upli_if     (upli_if_b)
  );

  // [sys-cfg] Stations 1 and up of accelerators A and B. The interfaces of station 0 are
  // upli_if and upli_if_b above. The number is a compile time limit, UALINK_MAX_STN; the
  // config says how many of them a run uses.
  genvar s;
  generate
    for (s = 1; s < `UALINK_MAX_STN; s++) begin : gen_stn
      ualink_upli_interface upli_if_a (.upli_clk(upli_clk), .upli_resetn(upli_resetn));
      upli_hdl_wrapper      u_wrapper_a (.upli_if(upli_if_a));
      ualink_upli_interface upli_if_b (.upli_clk(upli_clk), .upli_resetn(upli_resetn));
      upli_hdl_wrapper      u_wrapper_b (.upli_if(upli_if_b));
      initial begin
        uvm_config_db#(virtual ualink_upli_interface)::set(null, "*", $sformatf("upli_vif_s%0d", s), upli_if_a);
        uvm_config_db#(virtual ualink_upli_interface)::set(null, "*", $sformatf("upli_vif_b_s%0d", s), upli_if_b);
      end
    end
  endgenerate

  // --------------------------------------------------------------------------
  // UVM Config DB
  // --------------------------------------------------------------------------
  initial begin
    uvm_config_db#(virtual ualink_upli_interface)::set(
      null,
      "*",
      "upli_vif",
      upli_if
    );
    uvm_config_db#(virtual ualink_upli_interface)::set(null, "*", "upli_vif_b", upli_if_b);  // [p2p]
    
    
  end

  // --------------------------------------------------------------------------
  // Waveform Dump Control
  // --------------------------------------------------------------------------
  initial begin

    `ifdef DUMP_VCD
    $dumpfile("upli.vcd");
    $dumpvars(0, ualink_upli_top);
    `endif

    `ifdef DUMP_FSDB
    $fsdbDumpfile("upli.fsdb");
    $fsdbDumpvars(0, ualink_upli_top);
    $fsdbDumpMDA();
    $fsdbDumpSVA();
    `endif

    `ifdef DUMP_VPD
    $vcdplusfile("upli.vpd");
    $vcdpluson(0, ualink_upli_top);
    `endif

  end

  // --------------------------------------------------------------------------
  // run_test
  // --------------------------------------------------------------------------
  initial begin
    run_test("ualink_upli_base_test");
  end

endmodule

`endif // UALINK_UPLI_TOP_SV
