`ifndef UALINK_SYSTEM_COVERAGE_SV
`define UALINK_SYSTEM_COVERAGE_SV

// ----------------------------------------------------------------------------
// ualink_system_coverage : which setups were run, and which accelerators had Requests
// waiting at the same time. The coverage of the links is in ualink_upli_coverage.
// ----------------------------------------------------------------------------
class ualink_system_coverage extends uvm_component;

  `uvm_component_utils(ualink_system_coverage)

  // Set by ualink_upli_basic_env
  ualink_system_config sys_cfg;
  ualink_device_env    acc[];

  covergroup cg_setup with function sample(int stations, int ports, ualink_lane_rate_e rate);
    cp_stations: coverpoint stations { bins stations[] = {1, 2}; }
    cp_ports:    coverpoint ports    { bins ports[]    = {1, 2, 4}; }
    x_setup:     cross cp_stations, cp_ports;
    cp_rate:     coverpoint rate { bins rate_200G = {UALINK_LANE_200G};  bins rate_100G = {UALINK_LANE_100G}; }
  endgroup

  // {B has Requests waiting, A has Requests waiting}
  covergroup cg_traffic with function sample(bit [1:0] waiting);
    cp_dir: coverpoint waiting { bins a_to_b_only = {1};  bins b_to_a_only = {2};  bins both = {3}; }
  endgroup

  function new(string name = "ualink_system_coverage", uvm_component parent = null);
    super.new(name, parent);
    cg_setup   = new();
    cg_traffic = new();
  endfunction

  virtual task run_phase(uvm_phase phase);
    virtual ualink_upli_interface vif = sys_cfg.acc_cfg[0].station_cfg[0].app_cfg.upli_vif;
    cg_setup.sample(sys_cfg.num_stations, sys_cfg.num_ports(), sys_cfg.lane_rate);
    forever begin
      bit [1:0] waiting;
      @(posedge vif.upli_clk);
      waiting = 0;
      for (int a = 0; a < 2; a++)
        foreach (acc[a].stn[s]) if (acc[a].stn[s].cov_app.num_outstanding() != 0) waiting[a] = 1;
      if (waiting != 0) cg_traffic.sample(waiting);
    end
  endtask

endclass: ualink_system_coverage

`endif // UALINK_SYSTEM_COVERAGE_SV
