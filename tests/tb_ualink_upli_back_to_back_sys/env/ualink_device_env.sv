`ifndef UALINK_DEVICE_ENV_SV
`define UALINK_DEVICE_ENV_SV

// ----------------------------------------------------------------------------
// ualink_device_env : one accelerator (later also one switch), a set of stations
// ----------------------------------------------------------------------------
class ualink_device_env extends uvm_env;

  `uvm_component_utils(ualink_device_env)

  // Set by ualink_upli_basic_env
  ualink_device_config cfg;
  bit                  tl_passthrough;
  string               file_label;         // see ualink_station_env

  ualink_station_env   stn[];

  function new(string name = "ualink_device_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    stn = new[cfg.station_cfg.size()];
    foreach (stn[s]) begin
      stn[s]                = ualink_station_env::type_id::create($sformatf("stn_%0d", s), this);
      stn[s].cfg            = cfg.station_cfg[s];
      stn[s].tl_passthrough = tl_passthrough;
      stn[s].label          = cfg.label();
      stn[s].file_label     = file_label;
    end
  endfunction

endclass: ualink_device_env

`endif // UALINK_DEVICE_ENV_SV
